// @vitest-environment node
import { expect, it } from 'vitest';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { permits } from '../../scripts/audit-licenses.mjs';
import { fontNotices } from '../../scripts/font-notices.mjs';

const PNG_SIGNATURE = Buffer.from('89504e470d0a1a0a', 'hex');

function crc32(buffer) {
  let crc = 0xffffffff;
  for (const byte of buffer) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit += 1) {
      crc = (crc >>> 1) ^ ((crc & 1) * 0xedb88320);
    }
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function pngChunk(type, data = Buffer.alloc(0)) {
  const typeBytes = Buffer.from(type, 'ascii');
  const header = Buffer.alloc(4);
  header.writeUInt32BE(data.length, 0);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([typeBytes, data])), 0);
  return Buffer.concat([header, typeBytes, data, crc]);
}

function parsePng(png) {
  if (png.length < PNG_SIGNATURE.length || !png.subarray(0, 8).equals(PNG_SIGNATURE)) {
    throw new Error('invalid PNG signature');
  }
  let offset = PNG_SIGNATURE.length;
  let ihdr;
  let sawIdat = false;
  let sawIend = false;
  while (offset < png.length) {
    if (png.length - offset < 12) throw new Error('truncated PNG chunk header');
    const length = png.readUInt32BE(offset);
    const typeBytes = png.subarray(offset + 4, offset + 8);
    const type = typeBytes.toString('ascii');
    if (!/^[A-Za-z]{4}$/.test(type)) throw new Error('invalid PNG chunk type');
    if (type.charCodeAt(2) >= 97) throw new Error('PNG chunk has a set reserved bit');
    if (type.charCodeAt(0) < 97 && !['IHDR', 'PLTE', 'IDAT', 'IEND'].includes(type)) {
      throw new Error(`unknown critical PNG chunk ${type}`);
    }
    const end = offset + 12 + length;
    if (end > png.length) throw new Error('truncated PNG chunk');
    const chunkData = png.subarray(offset + 8, offset + 8 + length);
    const expectedCrc = png.readUInt32BE(offset + 8 + length);
    const actualCrc = crc32(Buffer.concat([typeBytes, chunkData]));
    if (actualCrc !== expectedCrc) throw new Error(`invalid ${type} CRC`);
    if (offset === PNG_SIGNATURE.length && type !== 'IHDR') throw new Error('PNG does not start with IHDR');
    if (type === 'IHDR') {
      if (ihdr || length !== 13) throw new Error('invalid IHDR length');
      ihdr = [
        png.readUInt32BE(offset + 8), png.readUInt32BE(offset + 12), png[offset + 16],
        png[offset + 17], png[offset + 18], png[offset + 19], png[offset + 20],
      ];
    } else if (type === 'IDAT') {
      sawIdat = true;
    } else if (type === 'IEND') {
      if (length !== 0) throw new Error('non-empty IEND');
      if (end !== png.length) throw new Error('data after IEND');
      sawIend = true;
      offset = end;
      break;
    }
    offset = end;
  }
  if (!ihdr) throw new Error('PNG has no IHDR');
  if (!sawIdat) throw new Error('PNG has no IDAT');
  if (!sawIend) throw new Error('PNG has no IEND');
  if (offset !== png.length) throw new Error('PNG has trailing data');
  return ihdr;
}

it('accepts OFL for known font assets and rejects unrecognized output fonts', () => {
  expect(permits('OFL-1.1')).toBe(false);
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'pb-fonts-'));
  try {
    fs.symlinkSync(path.resolve('node_modules'), path.join(root, 'node_modules'), 'dir');
    const dist = path.join(root, 'dist');
    fs.mkdirSync(dist);
    expect(fontNotices(root)).toContain('KaTeX_Size3-Regular');
    const unknown = path.join(dist, 'unknown.otf');
    fs.writeFileSync(unknown, 'unrecognized font');
    expect(() => fontNotices(root)).toThrow(/Unknown font/);
    fs.unlinkSync(unknown);
    fs.writeFileSync(path.join(dist, 'preview.css'), 'src:url(data:font/woff2;base64,VGVzdA==)');
    expect(() => fontNotices(root)).toThrow(/Unknown font/);
  } finally { fs.rmSync(root, { recursive: true, force: true }); }
});

it('provides the checked-in RGBA source and every required macOS icon asset', () => {
  const source = '../scripts/app-icon-source.png';
  const catalog = '../macOS/Peblo/Resources/Assets.xcassets/AppIcon.appiconset';
  const sourcePng = fs.readFileSync(source);
  expect(crypto.createHash('sha256').update(sourcePng).digest('hex')).toBe(
    '68f698e857dacbae259ea8daeb98f7657b28d615d53d3b5b610f0413eaf90cbe',
  );
  expect(parsePng(sourcePng)).toEqual([1254, 1254, 8, 6, 0, 0, 0]);

  const rootCatalog = '../macOS/Peblo/Resources/Assets.xcassets';
  expect(JSON.parse(fs.readFileSync(path.join(rootCatalog, 'Contents.json'), 'utf8'))).toEqual({
    info: { author: 'xcode', version: 1 },
  });
  const { images } = JSON.parse(fs.readFileSync(path.join(catalog, 'Contents.json'), 'utf8'));
  const expected = [];
  for (const size of [16, 32, 128, 256, 512]) for (const scale of [1, 2]) {
    expected.push({
      filename: `icon_${size}x${size}${scale === 2 ? '@2x' : ''}.png`,
      idiom: 'mac', size: `${size}x${size}`, scale: `${scale}x`,
    });
  }
  expect(images).toEqual(expected);
  expect(new Set(fs.readdirSync(catalog))).toEqual(
    new Set(['Contents.json', ...expected.map(image => image.filename)]),
  );
  for (const image of expected) {
    const png = fs.readFileSync(path.join(catalog, image.filename));
    const pixels = Number(image.size.split('x')[0]) * (image.scale === '2x' ? 2 : 1);
    expect(parsePng(png).slice(0, 4)).toEqual([pixels, pixels, 8, 6]);
  }
});

it('rejects truncated and corrupt PNG chunks', () => {
  const source = fs.readFileSync('../scripts/app-icon-source.png');
  expect(() => parsePng(source.subarray(0, source.length - 12))).toThrow(/IEND|truncated/);
  const corrupt = Buffer.from(source);
  corrupt[29] ^= 1;
  expect(() => parsePng(corrupt)).toThrow(/CRC/);
});

it('rejects reserved-bit and unknown critical PNG chunks', () => {
  const source = fs.readFileSync('../scripts/app-icon-source.png');
  const firstChunkEnd = 8 + 12 + source.readUInt32BE(8);
  const reservedBit = Buffer.concat([source.subarray(0, firstChunkEnd), pngChunk('ABcD'), source.subarray(firstChunkEnd)]);
  expect(() => parsePng(reservedBit)).toThrow(/reserved bit/);
  const unknownCritical = Buffer.concat([source.subarray(0, firstChunkEnd), pngChunk('ABCD'), source.subarray(firstChunkEnd)]);
  expect(() => parsePng(unknownCritical)).toThrow(/unknown critical/);
});
