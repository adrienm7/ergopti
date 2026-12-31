// tools/test/mutation/tools/build/gen-tap-hold-android-data.test.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Android Data Generator Tests
 * DESCRIPTION:
 * Runs gen-tap-hold-android-data.cjs ({tools.build}) on the shared files: the file it
 * writes, the names of the keys and the places of the preset.
 *
 * ROOT CAUSE ENCODED:
 * The engines name some keys in their own way, the layer files by their W3C code. A name
 * without its code would leave that key out of the layer. The layers themselves are read
 * on the phone (HeldLayerTest.java, LayerFileTest.java).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load } from '../lib/load-source.js';

const SCRIPT = repoPaths.rel('tools.build', 'gen-tap-hold-android-data.cjs');

/** Loads the generator, with another preset when one is given. */
function generator({ main = false, preset } = {}) {
	const written = [];
	const real = load(repoPaths.rel('tools.build', 'gen-tap-hold-web-data.cjs'), { fakes: { fs } });
	const { exports } = load(SCRIPT, {
		main,
		fakes: {
			fs: {
				...fs,
				mkdirSync: (folder, options) => written.push([folder, options.recursive]),
				writeFileSync: (file, text) => written.push([file, text])
			},
			'./gen-tap-hold-web-data.cjs': {
				...real.exports,
				collect: () => ({ ...real.exports.collect(), ...(preset && { preset }) })
			}
		}
	});
	return { ...exports, written };
}

/** The entries of one table of the Java class. */
const table = (java, name) =>
	java
		.split(`String[] ${name} = {\n`)[1]
		.split('\n\t};')[0]
		.split('\n')
		.map((line) => JSON.parse(line.trim().replace(/,$/, '')));

test('the command writes the class whole, in the folder it creates', () => {
	const { OUT, render, written } = generator({ main: true });
	assert.deepEqual(written, [
		[path.dirname(OUT), true],
		[OUT, render()]
	]);
	assert.equal(fs.readFileSync(OUT, 'utf8'), render(), 'the committed file is the generated one');
	assert.deepEqual(generator().written, [], 'reading the module writes nothing');
});

test('a key an engine names in its own way keeps the code of the layer files', () => {
	const codes = table(generator().render(), 'CODES').map((line) => line.split(' '));
	const named = new Map(codes);
	assert.equal(named.get('alt_gr'), 'AltRight');
	assert.equal(named.get('backspace'), 'Backspace');
	const known = JSON.parse(
		fs.readFileSync(repoPaths.abs('ergoptia.shared', 'layouts/data/keycodes/physical_keys.json'))
	).keys;
	for (const [name, code] of codes) {
		assert.ok(code in known, code);
		assert.notEqual(name, code, 'a key both name alike is not in the table');
	}
	assert.equal(new Set(named.values()).size, codes.length, 'a code has one name');
});

test('a missing role of a preset key keeps its place', () => {
	const preset = { a: { tap: 't' }, b: { hold: 'h' }, c: { hold_layer: 'nav' } };
	assert.deepEqual(table(generator({ preset }).render(), 'PRESET'), ['a t  ', 'b  h ', 'c   nav']);
});
