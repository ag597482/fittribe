#!/usr/bin/env python3
"""Fail if the embedded database catalog and bundled exercise images disagree."""
import hashlib,json,re
from pathlib import Path
root=Path(__file__).resolve().parents[1]
entries=json.loads((root/'backend/internal/catalog/exercises.json').read_text())
assets=root/'frontend/assets/exercises'
manifest=json.loads((assets/'manifest.json').read_text())
keys={e['key'] for e in entries}
assert len(keys)==len(entries)>0,'Missing or duplicated catalog keys'
assert keys=={m['key'] for m in manifest},'Catalog and image manifest differ'
assert keys=={f.stem for f in assets.glob('*.webp')},'Unexpected or missing image files'
for entry in entries:
    assert re.fullmatch('[a-z0-9]+(-[a-z0-9]+)*',entry['key'])
    assert entry['name'] and entry['instructions'] and entry['muscle_codes'] and entry['equipment_codes']
    assert entry['tracking_type'] in ['reps_load','reps_only','duration']
for row in manifest:
    content=(assets/row['file']).read_bytes()
    assert content[:4]==b'RIFF' and content[8:12]==b'WEBP','Not a WebP image'
    assert hashlib.sha256(content).hexdigest()==row['sha256'],'Image checksum mismatch'
    assert 0<row['width']<=768 and 0<row['height']<=768
print(f'Catalog verified: {len(entries)} exercises with matching optimized images.')
