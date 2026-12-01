# Sadan 3D character pipeline

This directory contains the first reproducible character recipe for Sadan. It is a build input, **not a finished 3D model**.

## Recipe

- `sadan.params.json` is based on the public `HumanParams` schema from Ara 3D Gen.
- Adult character settings: age 25, tall/slim proportions, long dark hair, black clothing with muted purple accents.
- High detail, full rig, face bones, facial blend shapes, speech visemes and animation export are enabled.
- The current recipe is a neutral starting point. It does not yet reproduce the exact face from the previously selected reference image, and the purple hair bow still needs a dedicated accessory/mesh.

## Build the GLB

Ara 3D Gen is an open-source generator using MakeHuman CC0 character data. Its code is MIT-licensed and the character source data is CC0. The Sadan project does not vendor that third-party code or its asset pack.

On a computer with Node.js 20+ and Git:

```bash
git clone --depth 1 https://github.com/olatunde85/3d-gen.git
cd 3d-gen
npm install
npm run setup-assets
```

Copy `3d/sadan.params.json` from the Sadan repository into the generator directory, then run:

```bash
npm run export -- --params sadan.params.json --formats glb --out out
```

The expected output is `out/Sadan.glb` (the generator may normalize the filename). Keep the recipe JSON alongside the exported asset so the model can be regenerated.

## Required validation before iOS integration

1. Confirm the GLB is a valid glTF 2.0 binary and all referenced buffers/images are embedded.
2. Inspect mesh count, triangle count, materials, skeleton and skin weights.
3. Confirm facial blend shapes include blink, expression and speech visemes.
4. Confirm animation clips load and play without missing joint references.
5. Render a neutral pose and close-up face preview; inspect hair, eyes, mouth, hands and clothing for clipping.
6. Test the exported GLB in the target iOS renderer before integrating it into the app.

Do not treat a successful export or structural check as proof of visual quality or iPhone runtime compatibility. The final face sculpt, purple bow, hair motion and in-app rendering still require visual review.
