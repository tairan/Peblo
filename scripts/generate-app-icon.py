#!/usr/bin/env python3
"""Generate the macOS app icon assets from the checked-in source image."""
import json
import shutil
import subprocess
import tempfile
from pathlib import Path

catalog = Path(__file__).resolve().parents[1] / 'macOS/iViewer/Resources/Assets.xcassets'
icons = catalog / 'AppIcon.appiconset'
icons.mkdir(parents=True, exist_ok=True)
info = {'author': 'xcode', 'version': 1}
(catalog / 'Contents.json').write_text(json.dumps({'info': info}, indent=2) + '\n')
source = Path(__file__).resolve().with_name('app-icon-source.png')
if not source.exists():
    raise SystemExit(f'Missing icon source: {source}')
images = []
with tempfile.TemporaryDirectory() as scratch:
    master = Path(scratch) / 'master.png'
    shutil.copyfile(source, master)
    for size in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            name = f'icon_{size}x{size}' + ('@2x' if scale == 2 else '') + '.png'
            subprocess.run(['sips', '-z', str(size*scale), str(size*scale), str(master), '--out', str(icons/name)], check=True, stdout=subprocess.DEVNULL)
            images.append({'filename': name, 'idiom': 'mac', 'size': f'{size}x{size}', 'scale': f'{scale}x'})
(icons / 'Contents.json').write_text(json.dumps({'images': images, 'info': info}, indent=2) + '\n')
