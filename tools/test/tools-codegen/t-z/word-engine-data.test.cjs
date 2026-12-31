// tools/test/tools-codegen/t-z/word-engine-data.test.cjs

/**
 * ==============================================================================
 * MODULE: Data Of The Word Engine
 * DESCRIPTION:
 * Runs the two generators of the word engine on small sources: the Unicode classes
 * it reads a text by, and where each letter sits on the layouts of a computer.
 *
 * ROOT CAUSE ENCODED:
 * A correction is weighed by the keys that touch. A layout drawn for another board,
 * or two layouts of one name, would weigh it by keys the user does not have.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const test = require('node:test');

const repoPaths = require('#paths');
const { ROOT, load } = require('../helpers/memory-sandbox.cjs');

const CLASSES = path.join('dictionary', 'codegen-word-unicode.cjs');
const KEYBOARDS = path.join('dictionary', 'codegen-word-keyboards.cjs');
const generated = (...parts) =>
	repoPaths.abs('dictionary.package', '_generated', 'common', ...parts);
const CLASSES_OUT = generated('engine', 'words', 'data', 'unicode_classes.lua');

/** Runs the classes with this file in the place of the committed one, or none. */
const checked = (text) =>
	load(CLASSES, {
		main: true,
		argv: ['--check'],
		roots: [CLASSES_OUT],
		files: text === null ? {} : { [CLASSES_OUT]: text }
	});

test('the classes are written, and the check accepts what was written', () => {
	const { writes } = load(CLASSES, { main: true });
	assert.deepEqual([...writes.keys()], [CLASSES_OUT]);
	const text = writes.get(CLASSES_OUT);
	const { errors, process: ended, writes: none } = checked(text);
	assert.deepEqual([errors, ended.exitCode, none.size], [[], undefined, 0]);
});

test('the check refuses other classes, and none at all', () => {
	for (const text of ['return {}\n', null]) {
		const run = checked(text);
		const file = path.relative(ROOT, CLASSES_OUT);
		assert.deepEqual(run.errors, [`${file} is stale: run npm run gen`]);
		assert.equal(run.process.exitCode, 1);
		assert.equal(run.writes.size, 0);
	}
});

const CATALOG = repoPaths.abs('layouts.registry');
const DATA = path.join(repoPaths.abs('ergoptia.shared'), 'layouts', 'data');
const source = (base, layers) =>
	[
		`[physical]\nbase = "${base}"`,
		...Object.entries(layers).map(
			([id, keys]) =>
				`[[layers]]\nid = "${id}"\n[layers.keys]\n${Object.entries(keys)
					.map(([code, text]) => `${code} = { text = "${text}" }`)
					.join('\n')}`
		)
	].join('\n');
const key = (row, col, more) => ({
	group: 'alphanumeric',
	geometry: { iso: { row, col, width: 1, ...more } }
});

/** Writes the keys of these layout sources, by layout, beside one reference layout. */
function keyboards(sources) {
	const files = {
		[path.join(DATA, 'keycodes', 'physical_keys.json')]: JSON.stringify({
			keys: {
				KeyA: key(3, 1),
				KeyB: key(4, 5, { height: 2 }),
				KeyC: key(4, 6),
				Space: key(5, 4),
				Digit1: key(1, 1),
				Numpad1: { ...key(3, 9), group: 'numpad' },
				Lang1: { group: 'alphanumeric' }
			}
		}),
		[path.join(DATA, 'shortcut_layouts.json')]: JSON.stringify({
			layouts: { known: { KeyA: 'q', Digit1: '&' } }
		}),
		[path.join(CATALOG, 'drafts', 'readme.md')]: 'no source here'
	};
	for (const [id, text] of Object.entries(sources))
		files[path.join(CATALOG, id, 'sources', `${id}.toml`)] = text;
	return load(KEYBOARDS, { files, roots: [CATALOG, DATA], main: true }).writes;
}

test('each letter is written with its place and what Shift types besides its capital', () => {
	const writes = keyboards({
		mine: source('iso', {
			base: { KeyA: '\u00c9', KeyB: ',', KeyC: 'qu', Digit1: '1' },
			shift: { KeyA: '\u00c9', KeyB: ';' }
		})
	});
	const [[file, text]] = writes;
	assert.equal(writes.size, 1);
	assert.equal(file, generated('data', 'word_keyboards.json'));
	assert.deepEqual(JSON.parse(text).layouts, {
		mine: [
			['\u00e9', '', 1, 3, 1, 1],
			[',', ';', 5, 4, 1, 2]
		],
		known: [
			['q', '', 1, 3, 1, 1],
			[' ', '', 4, 5, 1, 1]
		]
	});
});

test('a source of another board, without a layer or of a name already taken is refused', () => {
	const layers = { base: { KeyA: 'a' }, shift: { KeyA: 'A' } };
	for (const [sources, message] of [
		[{ mine: source('ansi', layers) }, 'mine: a source of another board than iso'],
		[{ mine: source('iso', { base: layers.base }) }, 'mine: no shift layer'],
		[{ known: source('iso', layers) }, 'known: two layouts of this name']
	])
		assert.throws(() => keyboards(sources), { message });
});
