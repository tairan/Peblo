#!/usr/bin/env python3
"""Verify the checked-in source and generated macOS app icon assets."""
import binascii
import hashlib
import json
import struct
from pathlib import Path

SOURCE_SHA256 = '68f698e857dacbae259ea8daeb98f7657b28d615d53d3b5b610f0413eaf90cbe'
SOURCE_SIZE = (1254, 1254)
ICON_SIZES = (16, 32, 128, 256, 512)
PNG_SIGNATURE = b'\x89PNG\r\n\x1a\n'
KNOWN_CRITICAL_CHUNKS = {b'IHDR', b'PLTE', b'IDAT', b'IEND'}
INFO = {'author': 'xcode', 'version': 1}


def expected_images():
    return [
        {
            'filename': f'icon_{size}x{size}' + ('@2x' if scale == 2 else '') + '.png',
            'idiom': 'mac',
            'size': f'{size}x{size}',
            'scale': f'{scale}x',
        }
        for size in ICON_SIZES
        for scale in (1, 2)
    ]


def parse_png(path):
    data = path.read_bytes()
    if len(data) < len(PNG_SIGNATURE) or data[:8] != PNG_SIGNATURE:
        raise ValueError(f'{path} is not a PNG')

    offset = len(PNG_SIGNATURE)
    ihdr = None
    saw_idat = False
    saw_iend = False
    while offset < len(data):
        if len(data) - offset < 12:
            raise ValueError(f'{path} has a truncated PNG chunk header')
        length = struct.unpack_from('>I', data, offset)[0]
        chunk_type = data[offset + 4:offset + 8]
        if not all(byte in b'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz' for byte in chunk_type):
            raise ValueError(f'{path} has an invalid PNG chunk type')
        if chunk_type[2] & 0x20:
            raise ValueError(f'{path} has a PNG chunk with a set reserved bit')
        if not chunk_type[0] & 0x20 and chunk_type not in KNOWN_CRITICAL_CHUNKS:
            raise ValueError(f'{path} has an unknown critical PNG chunk {chunk_type.decode("ascii")}')
        chunk_end = offset + 12 + length
        if chunk_end > len(data):
            raise ValueError(f'{path} has a truncated PNG chunk')
        chunk_data_end = offset + 8 + length
        chunk_data = data[offset + 8:chunk_data_end]
        expected_crc = struct.unpack_from('>I', data, chunk_data_end)[0]
        actual_crc = binascii.crc32(chunk_type + chunk_data) & 0xffffffff
        if actual_crc != expected_crc:
            raise ValueError(f'{path} has an invalid {chunk_type.decode("ascii")} CRC')

        if offset == len(PNG_SIGNATURE) and chunk_type != b'IHDR':
            raise ValueError(f'{path} does not start with an IHDR chunk')
        if chunk_type == b'IHDR':
            if ihdr is not None or length != 13:
                raise ValueError(f'{path} has an invalid IHDR length')
            ihdr = struct.unpack('>IIBBBBB', chunk_data)
        elif chunk_type == b'IDAT':
            saw_idat = True
        elif chunk_type == b'IEND':
            if length != 0:
                raise ValueError(f'{path} has a non-empty IEND chunk')
            offset = chunk_end
            if offset != len(data):
                raise ValueError(f'{path} has data after IEND')
            saw_iend = True
            break
        offset = chunk_end
    else:
        raise ValueError(f'{path} has no IEND chunk')

    if ihdr is None:
        raise ValueError(f'{path} has no IHDR chunk')
    if not saw_idat:
        raise ValueError(f'{path} has no IDAT chunk')
    if not saw_iend:
        raise ValueError(f'{path} has no IEND chunk')
    return ihdr


def verify_source(source):
    if not source.is_file():
        raise ValueError(f'Missing icon source: {source}')
    digest = hashlib.sha256(source.read_bytes()).hexdigest()
    if digest != SOURCE_SHA256:
        raise ValueError(f'{source} SHA-256 is {digest}, expected {SOURCE_SHA256}')
    width, height, bit_depth, color_type, compression, filter_method, interlace = parse_png(source)
    if (width, height) != SOURCE_SIZE:
        raise ValueError(f'{source} is {width}x{height}, expected {SOURCE_SIZE[0]}x{SOURCE_SIZE[1]}')
    if (bit_depth, color_type) != (8, 6):
        raise ValueError(f'{source} must be 8-bit RGBA (color type 6)')
    if (compression, filter_method, interlace) != (0, 0, 0):
        raise ValueError(f'{source} has unsupported PNG encoding')


def verify_icon_set(icons):
    images = expected_images()
    contents_path = icons / 'Contents.json'
    try:
        contents = json.loads(contents_path.read_text())
    except (FileNotFoundError, json.JSONDecodeError) as error:
        raise ValueError(f'Invalid icon catalog {contents_path}: {error}') from error
    if contents != {'images': images, 'info': INFO}:
        raise ValueError(f'{contents_path} does not contain the required 10 icon slots')

    expected_files = {'Contents.json', *(image['filename'] for image in images)}
    actual_files = {entry.name for entry in icons.iterdir()} if icons.is_dir() else set()
    if actual_files != expected_files:
        missing = sorted(expected_files - actual_files)
        unexpected = sorted(actual_files - expected_files)
        raise ValueError(f'Icon file set mismatch, missing={missing}, unexpected={unexpected}')

    for image in images:
        path = icons / image['filename']
        width, height, bit_depth, color_type, *_ = parse_png(path)
        size = int(image['size'].split('x', 1)[0]) * (2 if image['scale'] == '2x' else 1)
        if (width, height) != (size, size):
            raise ValueError(f'{path} is {width}x{height}, expected {size}x{size}')
        if (bit_depth, color_type) != (8, 6):
            raise ValueError(f'{path} must be 8-bit RGBA (color type 6)')


def verify_catalog(catalog):
    contents_path = catalog / 'Contents.json'
    try:
        contents = json.loads(contents_path.read_text())
    except (FileNotFoundError, json.JSONDecodeError) as error:
        raise ValueError(f'Invalid asset catalog {contents_path}: {error}') from error
    if contents != {'info': INFO}:
        raise ValueError(f'{contents_path} does not contain the required asset catalog metadata')
    verify_icon_set(catalog / 'AppIcon.appiconset')


def verify(source, catalog):
    verify_source(source)
    verify_catalog(catalog)


def main():
    root = Path(__file__).resolve().parents[1]
    source = root / 'scripts/app-icon-source.png'
    catalog = root / 'macOS/Peblo/Resources/Assets.xcassets'
    verify(source, catalog)
    print('App icon source and 10 derived assets are valid')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError) as error:
        raise SystemExit(f'App icon verification failed: {error}')
