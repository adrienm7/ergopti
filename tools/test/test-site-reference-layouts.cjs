// tools/test/test-site-reference-layouts.cjs

/**
 * ==============================================================================
 * MODULE: Site Reference Layouts From A .keylayout
 * DESCRIPTION:
 * The AZERTY letters of the site were eight letters typed in a page, since no
 * AZERTY .keylayout of ours existed. The repository now generates one from the
 * layout editor's reference table, and the pages read it.
 *
 * FEATURES & RATIONALE:
 * 1. The committed file is what its generator writes, and keyviz reads back
 *    from it every text and every dead key of the reference table.
 * 2. The home row shows the letters of the file: a changed letter reaches the
 *    drawing, so nothing echoes a typed list.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadComposer } = require('../lib/layouts/layout-composer.cjs');
const {
	CONVENTION,
	DRAWN,
	buildSource,
	outputOf
} = require('../codegen/layouts/codegen-reference-keylayouts.cjs');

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

async function main() {
	const site = await import(
		pathToFileURL(repoPaths.abs('site.lib', 'keyboard', 'referenceLayouts.js')).href
	);
	const { buildViewModel, getGeometry, parseKeylayout, platformGeometry } = await import(
		'@ergopti/keyviz'
	);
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
	const geometry = getGeometry(platformGeometry('macos'));
	const draw = (text) => {
		const model = parseKeylayout(text, { convention: CONVENTION });
		const { keys } = buildViewModel(model, geometry, { single: 'base', only: HOME_KEYS });
		return keys.map((key) => key.legends.map((entry) => entry.value).join(''));
	};
	assert.equal(draw(azerty).join(' '), 'q s d f j k l m');
	const swapped = azerty.replaceAll('output="q"', 'output="x"');
	assert.notEqual(swapped, azerty);
	assert.equal(draw(swapped)[0], 'x', 'a changed letter reaches the drawing');
	console.log(`[OK] ${DRAWN.length} reference layout(s) generated, read and drawn by the site.`);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
