// tools/test/analyzer-formats/layout_phone.keylayout.test.cjs

/**
 * ==============================================================================
 * MODULE: The .keylayout Files The Phone Page Reads
 * DESCRIPTION:
 * Holds the page both phone applications show to the shared cases of the ways a
 * Mac layout file can be written (keylayout_vectors.json, which says how a case
 * reads): the readers in Java and Swift those cases were made for are gone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('#paths');
const { desk } = require('../lib/layout-phone.cjs');

const VECTORS = repoPaths.abs(
	'packages',
	'features/touch-keyboard/tests/android/unit/keylayout_vectors.json'
);
const { LAYOUT_PHONE: Desk, LAYOUT_FORMATS: Formats } = desk();

/** The template with the parts of a case, else the usual ones; a part may hold others. */
function fileOf({ template, parts }, own) {
	let file = template;
	for (let before = ''; before !== file; ) {
		before = file;
		for (const [part, usual] of Object.entries(parts))
			file = file.replace(`{${part}}`, () => own[part] ?? usual);
	}
	return new TextEncoder().encode(file);
}

/** Every value a case expects, null for what is not there. */
function holds(name, expected = {}, found = {}) {
	for (const [key, value] of Object.entries(expected))
		assert.deepEqual(JSON.parse(JSON.stringify(found[key] ?? null)), value, `${name}: ${key}`);
}

module.exports = async function everyFile() {
	// Two bytes tell how a file is written: alone, or half of them, they are no layout.
	for (const start of [[], [0xff], [0xff, 0], [0xfe, 0], [0xff, 0xfe], [0xfe, 0xff]])
		await assert.rejects(
			Desk.read({ name: 'essai.keylayout', bytes: Uint8Array.from(start) }),
			({ code }) => code.startsWith('format_'),
			`${start}`
		);
	const all = JSON.parse(fs.readFileSync(VECTORS, 'utf8'));
	assert.ok(all.cases.length > 40);
	for (const one of all.cases) {
		const given = { name: 'essai.keylayout', bytes: fileOf(all, one.parts) };
		if (one.refused) {
			const words = (error) => Boolean(Formats.refusalMessage(error).key);
			await assert.rejects(Desk.read(given), words, one.name);
			continue;
		}
		const [{ state }] = await Desk.read(given);
		const layout = Desk.phone(state);
		if (one.title !== undefined) assert.equal(layout.name, one.title, one.name);
		holds(one.name, one.rows, layout.rows);
		holds(one.name, one.dead, layout.dead);
	}
};
