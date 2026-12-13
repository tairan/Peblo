#!/usr/bin/env python3
"""Generate the macOS app icon assets from the checked-in source image."""
import json
import shutil
import subprocess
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


def generate():
    verify_source(SOURCE)
    with tempfile.TemporaryDirectory() as scratch:
        scratch_root = Path(scratch)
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

        CATALOG.mkdir(parents=True, exist_ok=True)
        (CATALOG / 'Contents.json').write_bytes((scratch_catalog / 'Contents.json').read_bytes())
        if ICONS.exists():
            shutil.rmtree(ICONS)
        shutil.copytree(scratch_icons, ICONS)


def main():
    generate()
    print('Generated and verified 10 macOS app icon assets')


if __name__ == '__main__':
    try:
        main()
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        raise SystemExit(f'App icon generation failed: {error}')
