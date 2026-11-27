// Reproducible sRGB JPEG approximations. Run with --check in CI to avoid writes.
// The two upstream MIT files are kept unmodified and pinned by Git blob hashes.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const crypto = require('node:crypto');
const assert = require('node:assert/strict');

const root = path.resolve(__dirname, '..');
const vendor = path.join(__dirname, 'Vendor/FujiRecipeConverter');
const folder = path.join(root, 'Resources/PhotoLooks.bundle');
const provenance = JSON.parse(fs.readFileSync(path.join(vendor, 'PROVENANCE.json'), 'utf8'));
const checkOnly = process.argv.includes('--check');
const context = vm.createContext({ window: {} });
for (const name of ['js/data.js', 'js/engine.js']) {
    const bytes = fs.readFileSync(path.join(vendor, name));
    const hash = crypto.createHash('sha1').update(Buffer.from(`blob ${bytes.length}\0`)).update(bytes).digest('hex');
    assert.equal(hash, provenance.files[name], `Pinned source changed: ${name}`);
    new vm.Script(bytes.toString('utf8'), { filename: name }).runInContext(context, { timeout: 1000 });
}
const FR = context.window.FR;
const specs = [
    { preset: 'fujiChrome', sim: 'classic-chrome', title: '经典正片', english: 'Classic Chrome', strength: 0.9 },
    { preset: 'fujiNegative', sim: 'classic-neg', title: '经典负片', english: 'Classic Neg.', strength: 0.85 },
    { preset: 'fujiNostalgic', sim: 'nostalgic-neg', title: '怀旧负片', english: 'Nostalgic Neg.', strength: 0.9 },
    { preset: 'fujiAstia', sim: 'astia', title: '柔和人像', english: 'ASTIA', strength: 1 },
    { preset: 'fujiProNeg', sim: 'pro-neg-std', title: '标准负片', english: 'PRO Neg. Std', strength: 1 },
    { preset: 'fujiVelvia', sim: 'velvia', title: '鲜艳风景', english: 'Velvia', strength: 0.8 },
    { preset: 'fujiEterna', sim: 'eterna', title: '电影柔调', english: 'ETERNA', strength: 1 },
    { preset: 'fujiAcros', sim: 'acros', title: '质感黑白', english: 'ACROS', strength: 1 },
];
const catalogPath = path.join(folder, 'Catalog.json');
const catalog = JSON.parse(fs.readFileSync(catalogPath, 'utf8'));
const looks = [], recipes = [], references = [];
const dimension = 33;
const samples = [
    [0, 0, 0], [1, 1, 1], [0.5, 0.5, 0.5],
    [0.6875, 0.46875, 0.34375], [0.15625, 0.34375, 0.65625],
    [0.25, 0.5625, 0.1875], [0.8125, 0.1875, 0.125],
    [0.625, 0.375, 0.75], [0.9375, 0.8125, 0.625],
];
function persist(filename, bytes) {
    const target = path.join(folder, filename);
    if (checkOnly) assert.deepEqual(fs.readFileSync(target), bytes, `Regenerate ${filename}`);
    else fs.writeFileSync(target, bytes);
}
function json(value) { return Buffer.from(JSON.stringify(value, null, 2) + '\n'); }
for (const spec of specs) {
    assert.equal(FR.simById(spec.sim).id, spec.sim, 'Unknown film simulation');
    // Sony has already applied WB and a tone curve to its normal JPEG. Keep all
    // recipe adjustments neutral: no absolute WB, additional DR, grain or clarity.
    // Attenuate the strongest colour/contrast looks instead of stacking full tone.
    const recipe = FR.normalize({ filmSim: spec.sim, name: `ZVE10 JPEG - ${spec.english} inspired (approx)` });
    const look = FR.derive(recipe, { drInCurve: true });
    assert.equal(recipe.wbShiftRed, 0); assert.equal(recipe.wbShiftBlue, 0);
    assert.equal(recipe.dynamicRange, 'dr100');
    assert.equal(look.grain.amount, 0); assert.equal(look.clarity, 0);
    const data = FR.buildLut(look, dimension);
    const filename = `fuji-${spec.sim}-jpeg.cube`;
    const lines = [
        '# ZV-E10 normal sRGB JPEG; independent film-style approximation',
        `# Based on sadziu/Fuji-Recipe-Converter ${provenance.commit}; MIT`,
        `# Neutral WB/DR100 recipe; baked colour strength ${spec.strength}; no spatial effects`,
        `TITLE "${recipe.name}"`, 'LUT_3D_SIZE 33', 'DOMAIN_MIN 0 0 0', 'DOMAIN_MAX 1 1 1', '',
    ];
    for (let b = 0; b < dimension; b++) for (let g = 0; g < dimension; g++) for (let r = 0; r < dimension; r++) {
        const i = (b * dimension * dimension + g * dimension + r) * 3;
        const input = [r / 32, g / 32, b / 32];
        const output = input.map((value, c) => value + (data[i + c] - value) * spec.strength);
        assert(output.every(v => Number.isFinite(v) && v >= -1e-7 && v <= 1.0000001));
        lines.push(output.map(v => v.toFixed(6)).join(' '));
    }
    const bytes = Buffer.from(lines.join('\n') + '\n');
    persist(filename, bytes);
    looks.push({ preset: spec.preset, title: spec.title, filename,
        sha256: crypto.createHash('sha256').update(bytes).digest('hex'),
        sourceID: 'fujiRecipeConverter', sourceURL: provenance.repository,
        sourceCommit: provenance.commit, license: 'MIT', approximation: true,
        adaptation: { input: 'normal sRGB JPEG', filmSimulation: spec.sim, bakedStrength: spec.strength } });
    recipes.push({ preset: spec.preset, bakedStrength: spec.strength, recipe });
    const transform = FR.makeTransform(look);
    for (const input of samples) {
        const out = [0, 0, 0];
        transform(...input, out);
        references.push({ preset: spec.preset, input,
            output: out.map((v, c) => input[c] + (v - input[c]) * spec.strength) });
    }
}
const oldLooks = catalog.looks.filter(l => l.sourceID !== 'fujiRecipeConverter');
const updated = { ...catalog, looks: [...oldLooks, ...looks] };
if (checkOnly) assert.deepEqual(catalog, updated, 'Generated catalog differs');
else fs.writeFileSync(catalogPath, json(updated));
persist('FujiRecipes.json', json(recipes));
persist('FujiReferencePixels.json', json(references));
persist('FUJI-RECIPE-CONVERTER-LICENSE.txt', fs.readFileSync(path.join(vendor, 'LICENSE')));
console.log(`PASS: ${specs.length} reproducible JPEG film-style LUTs, pinned MIT source, neutral WB recipes and reference colours${checkOnly ? ' (check only)' : ''}`);
