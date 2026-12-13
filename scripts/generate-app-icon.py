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
    if CATALOG.exists():
        shutil.copytree(CATALOG, scratch_catalog)
    else:
        scratch_catalog.mkdir(parents=True)
    scratch_icons = scratch_catalog / 'AppIcon.appiconset'
    if scratch_icons.exists():
        shutil.rmtree(scratch_icons)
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
    verify_catalog(scratch_catalog)
    return scratch_catalog, scratch_icons


def compare_catalog(expected_catalog):
    verify_catalog(CATALOG)
    expected_icons = expected_catalog / 'AppIcon.appiconset'
    for image in expected_images():
        current = ICONS / image['filename']
        expected = expected_icons / image['filename']
        current_hash = hashlib.sha256(current.read_bytes()).hexdigest()
        expected_hash = hashlib.sha256(expected.read_bytes()).hexdigest()
        if current_hash != expected_hash:
            raise ValueError(f'{current} does not match the generated icon source')


def check():
    verify_source(SOURCE)
    with tempfile.TemporaryDirectory(prefix='.app-icon-check.') as scratch:
        scratch_catalog, _ = build_catalog(Path(scratch))
        compare_catalog(scratch_catalog)


def reserve_backup_path():
    file_descriptor, path = tempfile.mkstemp(prefix='.Assets.xcassets.backup.', dir=CATALOG.parent)
    os.close(file_descriptor)
    os.unlink(path)
    return Path(path)


def replace_icons(_scratch_icons, scratch_catalog):
    verify_catalog(scratch_catalog)
    CATALOG.parent.mkdir(parents=True, exist_ok=True)
    backup = None
    if CATALOG.exists():
        backup = reserve_backup_path()
        os.replace(CATALOG, backup)
    try:
        os.replace(scratch_catalog, CATALOG)
    except BaseException as replacement_error:
        if backup is not None:
            try:
                os.replace(backup, CATALOG)
            except BaseException as restore_error:
                raise RuntimeError(
                    f'Could not install generated icon catalog or restore backup {backup}: {restore_error}'
                ) from replacement_error
        raise
    if backup is not None:
        try:
            shutil.rmtree(backup)
        except BaseException as cleanup_error:
            raise RuntimeError(
                f'Generated icon catalog is active, but old catalog backup was retained at {backup}: {cleanup_error}'
            ) from cleanup_error


def generate():
    verify_source(SOURCE)
    CATALOG.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.app-icon-generation.') as scratch:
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
