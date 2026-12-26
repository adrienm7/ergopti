// tools/codegen/layouts/codegen-reference-keylayouts.cjs

/**
 * ==============================================================================
 * MODULE: Reference Keylayouts Codegen
 * DESCRIPTION:
 * Writes the usual layouts the site draws beside Ergopti as .keylayout files
 * of our own: French AZERTY, from the composer's reference table
 * (reference_layouts.js), so a drawing reads its letters from a layout file
 * and the repository vendors no third-party one.
 *
 * FEATURES & RATIONALE:
 * 1. One source: the table the layout editor already starts from, compiled by
 *    the composer the editor uses, dead keys included.
 * 2. Outside the registry: the drivers offer no such layout to install, and
 *    the registry may not use a reference id (build-layouts-index.cjs).
 * 3. Fail fast: a layout the composer refuses stops the generation with its
 *    problems.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { loadComposer } = require('../../lib/layouts/layout-composer.cjs');

/** The reference layouts the site draws, by their id in reference_layouts.js. */
const DRAWN = Object.freeze(['azerty']);
const COMPOSED_LAYERS = Object.freeze(['base', 'shift', 'altgr', 'shift_altgr']);
const CONVENTION = 'iso';

/** Where the file of a reference layout is written. */
const outputOf = (id) => repoPaths.abs('layouts.reference', `${id}.keylayout`);

/**
 * Compiles one reference layout.
 * @param {string} id - One of DRAWN.
 * @returns {string} The .keylayout text.
 * @throws {Error} When the composer refuses the layout.
 */
function buildSource(id) {
	const { Composer, REFERENCE, TABLE, SOURCES } = loadComposer();
	const declaration = {
		schema_version: Composer.SCHEMA_VERSION,
		name: REFERENCE[id].name,
		keycode_convention: CONVENTION,
		layers: Object.fromEntries(COMPOSED_LAYERS.map((layer) => [layer, { source: id }]))
	};
	const built = Composer.build(declaration, SOURCES, TABLE);
	if (!built.ok)
		throw new Error(`the reference layout ${id} is refused: ${JSON.stringify(built.problems)}`);
	return Composer.serialize(built.layout, TABLE);
}

/** Writes every generated file. */
function main() {
	for (const id of DRAWN) {
		const file = outputOf(id);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, buildSource(id), 'utf8');
		console.log(`codegen:reference-keylayouts — wrote ${file}`);
	}
}

if (require.main === module) main();

module.exports = { CONVENTION, DRAWN, buildSource, outputOf };
