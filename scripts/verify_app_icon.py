#!/usr/bin/env python3
"""Verify the checked-in source and generated macOS app icon assets."""
import hashlib
import json
import struct
from pathlib import Path

SOURCE_SHA256 = '68f698e857dacbae259ea8daeb98f7657b28d615d53d3b5b610f0413eaf90cbe'
SOURCE_SIZE = (1254, 1254)
ICON_SIZES = (16, 32, 128, 256, 512)
PNG_SIGNATURE = b'\x89PNG\r\n\x1a\n'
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


def png_info(path):
    data = path.read_bytes()
    if data[:8] != PNG_SIGNATURE:
        raise ValueError(f'{path} is not a PNG')
    if len(data) < 29 or data[12:16] != b'IHDR':
        raise ValueError(f'{path} has no PNG IHDR chunk')
    return struct.unpack('>IIBBBBB', data[16:29])


def verify_source(source):
    if not source.is_file():
        raise ValueError(f'Missing icon source: {source}')
    digest = hashlib.sha256(source.read_bytes()).hexdigest()
    if digest != SOURCE_SHA256:
        raise ValueError(f'{source} SHA-256 is {digest}, expected {SOURCE_SHA256}')
    width, height, bit_depth, color_type, compression, filter_method, interlace = png_info(source)
    if (width, height) != SOURCE_SIZE:
        raise ValueError(f'{source} is {width}x{height}, expected {SOURCE_SIZE[0]}x{SOURCE_SIZE[1]}')
    if (bit_depth, color_type) != (8, 6):
        raise ValueError(f'{source} must be 8-bit RGBA (color type 6)')
    if (compression, filter_method, interlace) != (0, 0, 0):
        raise ValueError(f'{source} has unsupported PNG encoding')


def verify_catalog(icons):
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
        width, height, bit_depth, color_type, *_ = png_info(path)
        size = int(image['size'].split('x', 1)[0]) * (2 if image['scale'] == '2x' else 1)
        if (width, height) != (size, size):
            raise ValueError(f'{path} is {width}x{height}, expected {size}x{size}')
        if (bit_depth, color_type) != (8, 6):
            raise ValueError(f'{path} must be 8-bit RGBA (color type 6)')


def verify(source, icons):
    verify_source(source)
    verify_catalog(icons)


def main():
    root = Path(__file__).resolve().parents[1]
    source = root / 'scripts/app-icon-source.png'
    icons = root / 'macOS/Peblo/Resources/Assets.xcassets/AppIcon.appiconset'
    verify(source, icons)
    print('App icon source and 10 derived assets are valid')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError) as error:
        raise SystemExit(f'App icon verification failed: {error}')
