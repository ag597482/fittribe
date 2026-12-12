#!/usr/bin/env python3
"""Import an approved set of exercise illustrations; requires Pillow. Originals stay untouched."""
import argparse, hashlib, json
from pathlib import Path
from PIL import Image
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('source',type=Path,help='Folder containing images/<catalog-key>.png')
args=parser.parse_args()
root=Path(__file__).resolve().parents[1]
entries=json.loads((root/'backend/internal/catalog/exercises.json').read_text())
target=root/'frontend/assets/exercises'
# Validate every input before writing anything to the app.
for entry in entries:
    source=args.source/'images'/f"{entry['key']}.png"
    with Image.open(source) as image:
        image.verify()
target.mkdir(parents=True,exist_ok=True)
manifest=[]
for entry in entries:
    key=entry['key'];source=args.source/'images'/f'{key}.png';destination=target/f'{key}.webp'
    with Image.open(source) as image:
        image=image.convert('RGB');image.thumbnail((768,768))
        image.save(destination,'WEBP',quality=82,method=6)
        manifest.append({'key':key,'file':destination.name,'width':image.width,'height':image.height,'source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),'sha256':hashlib.sha256(destination.read_bytes()).hexdigest()})
(target/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
print(f'Imported {len(manifest)} optimized illustrations; original assets preserved.')
