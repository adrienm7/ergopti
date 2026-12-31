// packages/features/touch-keyboard/tests/common/unit/fonts.test.js

/**
 * ==============================================================================
 * MODULE: Fonts of the Keys
 * DESCRIPTION:
 * Holds the catalog of the fonts that the applications carry to their files:
 * each is offered by the setting, names itself as the catalog says, comes with
 * the text of its license, and draws every letter of French.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { createRequire } = require('node:module');
const repoPaths = createRequire(path.join(process.cwd(), 'package.json'))('#paths');
const { fonts } = require('../../../catalog/common/fonts.json');
const { font: choices } = require('../../../catalog/common/settings/choices.json');

const FOLDER = repoPaths.abs('lab.ui', 'fonts');
const POSTSCRIPT = 6;
const FRENCH = 'abcdefghijklmnopqrstuvwxyzàâäçéèêëîïôöùûüÿœæ0123456789’«»…';

/** The tables of a font file, by their names. */
function tables(file) {
	const all = {};
	for (let i = 0; i < file.readUInt16BE(4); i++) {
		const at = 12 + 16 * i;
		const start = file.readUInt32BE(at + 8);
		all[file.toString('latin1', at, at + 4)] = file.subarray(
			start,
			start + file.readUInt32BE(at + 12)
		);
	}
	return all;
}

/** The PostScript name that the file gives itself, as Windows reads it. */
function postscript(name) {
	const texts = name.readUInt16BE(4);
	for (let i = 0; i < name.readUInt16BE(2); i++) {
		const at = 6 + 12 * i;
		if (name.readUInt16BE(at) !== 3 || name.readUInt16BE(at + 6) !== POSTSCRIPT) continue;
		const from = texts + name.readUInt16BE(at + 10);
		return Buffer.from(name.subarray(from, from + name.readUInt16BE(at + 8)))
			.swap16()
			.toString('utf16le');
	}
	return null;
}

/** Whether the first table of 16 bits of a font holds this character. */
function draws(cmap, character) {
	const code = character.codePointAt(0);
	for (let i = 0; i < cmap.readUInt16BE(2); i++) {
		const at = cmap.readUInt32BE(8 + 8 * i);
		if (cmap.readUInt16BE(at) !== 4) continue;
		const size = cmap.readUInt16BE(at + 6);
		for (let k = 0; k < size; k += 2)
			if (code <= cmap.readUInt16BE(at + 14 + k))
				return code >= cmap.readUInt16BE(at + 16 + size + k);
	}
	return false;
}

test('every font is offered, has its file, its name and its license', () => {
	const offered = choices.map(({ id }) => id);
	for (const { id, file, postscript: name, text, license, credit, source } of fonts) {
		assert.ok(offered.includes(id), id);
		const { name: names, cmap } = tables(fs.readFileSync(path.join(FOLDER, file)));
		assert.equal(postscript(names), name, id);
		assert.deepEqual(
			[...FRENCH].filter((letter) => !draws(cmap, letter)),
			[],
			id
		);
		assert.match(
			fs.readFileSync(path.join(FOLDER, text), 'utf8'),
			/Open Font License|Creative Commons Attribution/iu,
			id
		);
		assert.ok(license && credit && source.startsWith('https://'), id);
	}
	assert.equal(new Set(offered).size, offered.length);
});

test('every font has the web files that the windows of the computers load', () => {
	for (const { id, text, web } of fonts) {
		const folder = path.join(FOLDER, web.folder);
		const css = fs.readFileSync(path.join(folder, 'font.css'), 'utf8');
		const files = [...css.matchAll(/url\('([^']+)'\)/gu)].map(([, file]) => file);
		assert.ok(files.length > 0, id);
		for (const file of files)
			assert.equal(fs.readFileSync(path.join(folder, file)).toString('latin1', 0, 4), 'wOF2', file);
		assert.ok(css.includes(`font-family: '${web.family}';`), id);
		assert.ok(
			['400', '700'].every((weight) => css.includes(`font-weight: ${weight};`)),
			id
		);
		assert.ok(text.startsWith(`${web.folder}/`), id);
	}
});
