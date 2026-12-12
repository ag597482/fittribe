# Exercise catalog and artwork

The MVP bundles 45 generated illustrations across nine groups: chest, back, shoulders, biceps, triceps, core, legs, glutes and calves. Each group has five exercises. They include written movement cues, difficulty, equipment tags and one of three tracking types: repetitions with load, repetitions only, or duration.

The owner's generated PNG files were supplied from `agtribe/assets/fittribe/exercises/images`. Source images were decoded and visually reviewed in three contact sheets. They are illustrative artwork, not photographs or independently certified technique instruction. No new image generation was needed for this release. The original source folder is unchanged.

`backend/internal/catalog/exercises.json` is the versioned catalog source. `frontend/assets/exercises/manifest.json` records original PNG hashes, optimized WebP hashes and dimensions. The 45 WebP illustrations total less than 1 MB, at a maximum dimension of 768 pixels. The app bundles them so images work without expiring signed URLs or writable API storage.

## Reproduce the asset import

Use a Python environment with Pillow installed:

```sh
python3 scripts/import-exercise-assets.py /absolute/path/to/exercises
python3 scripts/check-catalog.py
make backend-up
make seed-catalog
make web-build
```

The source must contain `images/<key>.png` for every entry. Importing images does not regenerate or modify the original files. Always review replacement artwork before importing. The manifest checker uses Python's standard library and runs in CI.

## Database behavior

Migration 003 adds a unique `illustration_key`. `seed-catalog` validates all entries before opening its write transaction, inserts missing keys as published exercises, and leaves existing rows unchanged. Running the import twice adds zero duplicates. Names, instructions, archives, versions, workouts and user progress survive repeated imports. To revise an existing exercise's text, use the protected administrator editor. To ship a new catalog item, add its metadata and approved illustration, rebuild, then rerun the importer.

Exercise load is tracked consistently as the weight of one dumbbell for dumbbell exercises; the UI explains this convention. Unilateral exercise instructions explain whether repetitions/time are per side or alternate repetitions. Charts show individual completed workouts, spaced by their completion time when available; they do not fabricate zeroes for days with no data.

Movement cues are original concise descriptions matched to the supplied exercise names and artwork. The [ACE exercise library](https://www.acefitness.org/resources/everyone/exercise-library/) and [ACE push-up guidance](https://www.acefitness.org/resources/everyone/exercise-library/41/push-up/) were consulted for general terminology and movement context; no ACE photographs or instructional text were copied or bundled, and no endorsement is implied.
