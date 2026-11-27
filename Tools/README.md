# Rebuilding the JPEG film-style approximations

Run from the repository root with Node.js 24 (no npm packages):

```sh
node Tools/build-fuji-luts.cjs
node Tools/build-fuji-luts.cjs --check
```

The generator uses the unmodified `js/data.js` and `js/engine.js` subset from
[sadziu/Fuji-Recipe-Converter](https://github.com/sadziu/Fuji-Recipe-Converter),
pinned to commit `a6691ea0e880ddd5fd19d7ca2d48a502fb0e7e07`. The Git blob hashes
are checked before evaluation. Copyright and MIT permission are preserved in
`Vendor/FujiRecipeConverter/LICENSE` and the App's resource bundle.

The upstream project's simulation parameters are independently hand-tuned
approximations relative to PROVIA/Standard, not measured Fujifilm camera colour
profiles. We generate its colour transforms for already-developed sRGB JPEG
input. No absolute white balance, WB shift, extra DR curve, grain, clarity,
sharpening or noise reduction is added. These are starting looks for the ZV-E10
default JPEG workflow, without paired-camera calibration.

Selected stronger looks are blended towards the input during baking to avoid
stacking their full contrast/saturation onto an already-rendered JPEG:

| Inspiration | Baked strength |
| --- | --- |
| Classic Chrome | 90% |
| Classic Neg. | 85% |
| Nostalgic Neg. | 90% |
| ASTIA | 100% |
| PRO Neg. Std | 100% |
| Velvia | 80% |
| ETERNA | 100% |
| ACROS | 100% (monochrome) |

The App's existing strength control acts on the resulting LUT, so selecting a
look at 100% applies this JPEG adaptation. These percentages are aesthetic
choices, not camera-matching measurements.

`--check` writes nothing. It checks all generated cube bytes, source hashes,
catalog entries, neutral recipes, MIT notice, and reference colours. The native
Core Image tests compare those reference colours with App rendering, then test
all presets for preview/export consistency, full-resolution output, and frozen
capture recipes. This validates implementation; actual Sony/Fujifilm colour
matching still requires controlled photographs from both cameras.

Only the original MIT source subset is included. The upstream browser app's
OCR, HEIC libraries, icons, screenshots and third-party recipes are not used.
