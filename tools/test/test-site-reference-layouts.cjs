// tools/test/test-site-reference-layouts.cjs

/**
 * ==============================================================================
 * MODULE: Site Reference Layouts From A .keylayout
 * DESCRIPTION:
 * The AZERTY home row of the site was drawn from eight letters typed in the
 * page, since no AZERTY .keylayout of ours existed. The repository now
 * generates one from the layout editor's reference table, and the drawing
 * reads it. Runs the site's own reading on the real file.
 *
 * FEATURES & RATIONALE:
 * 1. The committed file is what its generator writes, and keyviz reads back
 *    from it every text and every dead key of the reference table.
 * 2. The home row shows the letters of the file: a changed letter reaches the
 *    drawing, so nothing echoes a typed list.
 * 3. No key, an unknown key and a key without a text throw.
 * 4. No page gives the illustration a letter: it names the layout and keys.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadComposer } = require('../lib/layout-composer.cjs');
const {
	CONVENTION,
	DRAWN,
	buildSource,
	outputOf
} = require('../codegen/codegen-reference-keylayouts.cjs');

const HOME_KEYS = ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon'];
// The reference table's columns, by keyviz layer.
const TABLE_LAYERS = ['base', 'shift', 'option', 'shift_option'];
const MIN_CELLS = 100;

/** The composed characters a dead key gives, from every key of a model. */
function composedBy(model, state) {
	const outputs = new Set();
	for (const cells of Object.values(model.deadKeys[state].keys))
		for (const cell of Object.values(cells)) if (cell.kind === 'text') outputs.add(cell.text);
	return outputs;
}

/** Every cell of the reference table is read back from the generated file. */
function checkAgainstTable(id, model, reference) {
	let compared = 0;
	for (const [code, row] of Object.entries(reference.rows))
		TABLE_LAYERS.forEach((layer, column) => {
			const expected = row[column];
			const cell = model.keys[code]?.[layer];
			const where = `${id} ${code} ${layer}`;
			if (expected === null) assert.notEqual(cell?.kind, 'text', `${where} types nothing`);
			else if (typeof expected === 'string') assert.equal(cell?.text, expected, where);
			else {
				const dead = reference.dead[expected.dead];
				assert.equal(cell?.kind, 'dead', `${where} is a dead key`);
				assert.equal(cell.terminator, dead.terminator, where);
				const composed = composedBy(model, cell.state);
				for (const made of Object.values(dead.compose))
					assert.ok(composed.has(made) || made === dead.terminator, `${where} makes ${made}`);
			}
			compared += 1;
		});
	assert.ok(compared >= MIN_CELLS, `only ${compared} cells of ${id} were compared`);
}

/** The Svelte files of the site that mount the illustration. */
function illustrationUses(folder) {
	const uses = [];
	for (const entry of fs.readdirSync(folder, { withFileTypes: true, recursive: true })) {
		if (!entry.isFile() || !entry.name.endsWith('.svelte')) continue;
		const text = fs.readFileSync(path.join(entry.parentPath, entry.name), 'utf8');
		for (const [tag] of text.matchAll(/<KeyvizIllustration\b[\s\S]*?\/>/g))
			uses.push({ file: entry.name, tag });
	}
	return uses;
}

async function main() {
	const site = await import(
		pathToFileURL(repoPaths.abs('site.lib', 'keyboard', 'referenceLayouts.js')).href
	);
	const { DEFAULT_LABELS, buildViewModel, parseKeylayout } = await import('@ergopti/keyviz');
	const { REFERENCE } = loadComposer();
	assert.equal(site.REFERENCE_CONVENTION, CONVENTION, 'one key code convention');

	for (const id of DRAWN) {
		const file = repoPaths.abs('layouts.reference', site.referenceFile(id));
		assert.equal(file, outputOf(id), 'the site reads the file the generator writes');
		const text = fs.readFileSync(file, 'utf8');
		assert.equal(text, buildSource(id), `${file} is stale: npm run codegen:reference-keylayouts`);
		checkAgainstTable(id, parseKeylayout(text, { convention: CONVENTION }), REFERENCE[id]);
	}

	const azerty = fs.readFileSync(outputOf('azerty'), 'utf8');
	const draw = (text, only) => {
		const { model, geometry, options } = site.illustrationOptions({
			name: 'AZERTY',
			model: parseKeylayout(text, { convention: CONVENTION }),
			only,
			labels: DEFAULT_LABELS
		});
		return buildViewModel(model, geometry, options).keys.map((key) =>
			key.legends.map((entry) => entry.value).join('')
		);
	};
	assert.equal(draw(azerty, HOME_KEYS).join(' '), 'Q S D F J K L M');
	const swapped = azerty
		.replaceAll('output="q"', 'output="x"')
		.replaceAll('output="Q"', 'output="X"');
	assert.notEqual(swapped, azerty);
	assert.equal(draw(swapped, HOME_KEYS)[0], 'X', 'a changed letter reaches the drawing');
	assert.throws(() => draw(azerty, []), /has no key/);
	assert.throws(() => draw(azerty, ['KeyNone']), /unknown key KeyNone/);
	assert.throws(() => draw(azerty, ['BracketLeft']), /types no text on BracketLeft/);

	const uses = illustrationUses(repoPaths.abs('site.routes'));
	assert.ok(uses.length > 0, 'no page shows an illustration');
	for (const { file, tag } of uses) {
		assert.match(tag, /\slayout="\w+"/, `${file}: the illustration names its layout`);
		assert.doesNotMatch(tag, /\skeys=/, `${file}: the letters come from the layout file`);
	}
	console.log(`[OK] ${DRAWN.length} reference layout(s) generated, read and drawn by the site.`);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
