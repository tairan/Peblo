// @vitest-environment node
import { expect, it } from 'vitest';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { permits } from '../../scripts/audit-licenses.mjs';
import { fontNotices } from '../../scripts/font-notices.mjs';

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
  expect(sourcePng.subarray(0, 8).toString('hex')).toBe('89504e470d0a1a0a');
  expect([sourcePng.readUInt32BE(16), sourcePng.readUInt32BE(20)]).toEqual([1254, 1254]);
  expect([sourcePng[24], sourcePng[25]]).toEqual([8, 6]);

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
    expect(png.subarray(0, 8).toString('hex')).toBe('89504e470d0a1a0a');
    expect([png.readUInt32BE(16), png.readUInt32BE(20)]).toEqual([pixels, pixels]);
    expect([png[24], png[25]]).toEqual([8, 6]);
  }
});
