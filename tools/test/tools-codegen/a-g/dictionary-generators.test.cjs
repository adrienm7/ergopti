// tools/test/tools-codegen/a-g/dictionary-generators.test.cjs

/**
 * ==============================================================================
 * MODULE: Dictionary Generators
 * DESCRIPTION:
 * The generators of the word engine write the committed files, in a tree that has
 * no output folder too, and do nothing when a module loads them. Then what the
 * committed sources do not show: a key that types several characters, a board of
 * another form, two layouts of one name, a table out of date.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const toml = require('smol-toml');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { load } = require('../helpers/memory-sandbox.cjs');
const { freshOutputFs } = require('../helpers/fresh-output-fs.cjs');

const KEYBOARDS = 'dictionary/codegen-word-keyboards.cjs';
const UNICODE = 'dictionary/codegen-word-unicode.cjs';

for (const [script, count] of Object.entries({
	'dictionary/codegen-learned.cjs': 4,
	[KEYBOARDS]: 1,
	[UNICODE]: 1
}))
	test(`${script} writes its committed files, their folder first`, () => {
		const fresh = freshOutputFs();
		load(script, { main: true, modules: fresh.modules });
		assert.equal(fresh.writes.size, count);
		for (const [file, text] of fresh.writes)
			assert.ok(text === fs.readFileSync(file, 'utf8'), file);
	});

test('a module that loads one of them writes nothing', () => {
	for (const script of [KEYBOARDS, UNICODE]) assert.equal(load(script).writes.size, 0, script);
});

// ==========================================
// ======= 1/ The keys of a layout ==========
// ==========================================

const DATA = path.join(repoPaths.abs('ergoptia.shared'), 'layouts', 'data');
const REGISTRY = repoPaths.abs('layouts.registry');
const iso = (row, col, more = {}) => ({ iso: { row, col, width: 1, ...more } });
const key = (geometry, group = 'alphanumeric') => ({ group, geometry });
const BOARD = {
	Digit1: key(iso(1, 1)),
	KeyA: key(iso(2, 1)),
	KeyB: key(iso(3, 2, { width: 1.5 })),
	Enter: key(iso(3, 9, { height: 2 })),
	Space: key(iso(5, 4, { width: 6 })),
	Fn: key(iso(6, 1)),
	Up: key(iso(3, 15), 'navigation'),
	KeyC: key({ ansi: { row: 2, col: 3, width: 1 } }),
	KeyD: { group: 'alphanumeric' }
};
const source = (base, shift, form = 'iso') => {
	const layer = (id, keys) => ({
		id,
		keys: Object.fromEntries(Object.entries(keys).map(([code, text]) => [code, { text }]))
	});
	return { physical: { base: form }, layers: [layer('base', base), layer('shift', shift)] };
};

/** The layouts written for some planted sources and reference layouts. */
function keysOf(sources, references = {}) {
	const files = {
		[path.join(DATA, 'keycodes', 'physical_keys.json')]: JSON.stringify({ keys: BOARD }),
		[path.join(DATA, 'shortcut_layouts.json')]: JSON.stringify({ layouts: references }),
		// A folder of the registry that has no source of its own name.
		[path.join(REGISTRY, 'another', 'sources', 'other.toml')]: '?'
	};
	for (const [id, given] of Object.entries(sources))
		files[path.join(REGISTRY, id, 'sources', `${id}.toml`)] = toml.stringify(given);
	const { exports: generator } = load(KEYBOARDS, { files, roots: [REGISTRY, DATA] });
	return JSON.parse(generator.render()).layouts;
}

test('each key of the letter rows gives its letter, its other sign and its place', () => {
	const every = Object.fromEntries(Object.keys(BOARD).map((code) => [code, 'x']));
	assert.deepEqual(keysOf({ one: source(every, {}) }).one, [
		['x', '', 1, 2, 1, 1],
		['x', '', 2, 3, 1.5, 1],
		['x', '', 9, 3, 1, 2],
		['x', '', 4, 5, 6, 1]
	]);
	const base = { KeyA: 'É', KeyB: 'ab', Space: '😀' };
	const { two } = keysOf({ two: source(base, { KeyA: 'É', Space: '?' }) });
	assert.deepEqual(
		two.map(([letter, other]) => [letter, other]),
		[
			['é', ''],
			['😀', '?']
		]
	);
	const shifts = { KeyA: '1', KeyB: 'BB' };
	const { three } = keysOf({ three: source({ KeyA: 'a', KeyB: 'b' }, shifts) });
	assert.deepEqual(
		three.map(([letter, other]) => [letter, other]),
		[
			['a', '1'],
			['b', '']
		]
	);
});

test('the layouts of the shortcuts follow, with a space bar and no Shift', () => {
	const layouts = keysOf(
		{ b: source({ KeyA: 'b' }, {}), a: source({ KeyA: 'a' }, {}) },
		{ qz: { KeyA: 'q' } }
	);
	assert.deepEqual(Object.keys(layouts), ['a', 'b', 'qz']);
	assert.deepEqual(layouts.qz, [
		['q', '', 1, 2, 1, 1],
		[' ', '', 4, 5, 6, 1]
	]);
});

test('a source the board cannot place is refused', () => {
	const refuses = (given, message, references) =>
		assert.throws(() => keysOf({ one: given }, references), { message });
	refuses(source({}, {}, 'ansi'), 'one: a source of another board than iso');
	const base = source({ KeyA: 'a' }, {});
	for (const [kept, lost] of [
		[1, 'base'],
		[0, 'shift']
	])
		refuses({ ...base, layers: [base.layers[kept]] }, `one: no ${lost} layer`);
	refuses(base, 'one: two layouts of this name', { one: { KeyA: 'a' } });
});

// ==========================================
// ======= 2/ The Unicode classes ===========
// ==========================================

test('--check accepts the committed classes and refuses any other', () => {
	const [[file, text]] = load(UNICODE, { main: true }).writes;
	const checked = (options) => load(UNICODE, { main: true, argv: ['--check'], ...options });
	const fresh = checked();
	assert.deepEqual([fresh.errors, fresh.process.exitCode, fresh.writes.size], [[], undefined, 0]);
	const stale = [`${path.relative(repoPaths.REPO_ROOT, file)} is stale: run npm run gen`];
	for (const options of [{ files: { [file]: `${text} ` } }, { roots: [path.dirname(file)] }]) {
		const refused = checked(options);
		assert.deepEqual([refused.errors, refused.process.exitCode], [stale, 1]);
		assert.equal(refused.writes.size, 0);
	}
});
