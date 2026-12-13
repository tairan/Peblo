#!/usr/bin/env python3
"""Generate the macOS app icon assets from the checked-in source image."""
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from verify_app_icon import INFO, expected_images, verify_catalog, verify_source

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / 'macOS/Peblo/Resources/Assets.xcassets'
ICONS = CATALOG / 'AppIcon.appiconset'
SOURCE = Path(__file__).resolve().with_name('app-icon-source.png')


def write_catalog(catalog, icons):
    catalog.mkdir(parents=True, exist_ok=True)
    icons.mkdir(parents=True, exist_ok=True)
    (catalog / 'Contents.json').write_text(json.dumps({'info': INFO}, indent=2) + '\n')
    (icons / 'Contents.json').write_text(json.dumps({'images': expected_images(), 'info': INFO}, indent=2) + '\n')


def build_catalog(scratch_root):
    scratch_catalog = scratch_root / 'Assets.xcassets'
    scratch_icons = scratch_catalog / 'AppIcon.appiconset'
    write_catalog(scratch_catalog, scratch_icons)
    master = scratch_root / 'master.png'
    shutil.copyfile(SOURCE, master)
    for image in expected_images():
        size = int(image['size'].split('x', 1)[0]) * (2 if image['scale'] == '2x' else 1)
        subprocess.run(
            ['sips', '-z', str(size), str(size), str(master), '--out', str(scratch_icons / image['filename'])],
            check=True,
            stdout=subprocess.DEVNULL,
        )
    verify_catalog(scratch_icons)
    return scratch_catalog, scratch_icons


def compare_catalog(expected_icons):
    verify_catalog(ICONS)
    for image in expected_images():
        current = ICONS / image['filename']
        expected = expected_icons / image['filename']
        current_hash = hashlib.sha256(current.read_bytes()).hexdigest()
        expected_hash = hashlib.sha256(expected.read_bytes()).hexdigest()
        if current_hash != expected_hash:
            raise ValueError(f'{current} does not match the generated icon source')


def check():
    verify_source(SOURCE)
    with tempfile.TemporaryDirectory(prefix='.app-icon-check.', dir=CATALOG.parent) as scratch:
        _, scratch_icons = build_catalog(Path(scratch))
        compare_catalog(scratch_icons)


def replace_icons(scratch_icons, scratch_catalog):
    CATALOG.mkdir(parents=True, exist_ok=True)
    os.replace(scratch_catalog / 'Contents.json', CATALOG / 'Contents.json')
    backup = None
    try:
        if ICONS.exists():
            backup = Path(tempfile.mkdtemp(prefix='.AppIcon.backup.', dir=CATALOG))
            backup.rmdir()
            ICONS.rename(backup)
        scratch_icons.rename(ICONS)
    except BaseException:
        if backup is not None and backup.exists() and not ICONS.exists():
            backup.rename(ICONS)
        raise
    if backup is not None:
        shutil.rmtree(backup)


def generate():
    verify_source(SOURCE)
    CATALOG.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.app-icon-generation.', dir=CATALOG.parent) as scratch:
        scratch_catalog, scratch_icons = build_catalog(Path(scratch))
        replace_icons(scratch_icons, scratch_catalog)


def main():
    if len(sys.argv) == 2 and sys.argv[1] == '--check':
        check()
        print('App icon source and 10 derived assets are valid')
        return
    if len(sys.argv) != 1:
        raise SystemExit('Usage: generate-app-icon.py [--check]')
    generate()
    print('Generated and verified 10 macOS app icon assets')


if __name__ == '__main__':
    try:
        main()
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        raise SystemExit(f'App icon generation failed: {error}')
