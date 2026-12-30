// tools/test/mutation/tools/build/import-keycraft-layouts.test.js

/**
 * ==============================================================================
 * MODULE: keycraft Reference Layout Import Behaviour Tests
 * DESCRIPTION:
 * Which files of a keycraft checkout are reference layouts, how one is read or
 * refused, the document built from a folder, and the command, in memory.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import loader from './lib/tool-loader.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { loadTool, memoryFs } = loader;
const TOOL = 'imports/import-keycraft-layouts.cjs';
const OUT = repoPaths.abs('analyzer', 'catalog', 'common', 'keycraft_reference.json');
const DIR = path.resolve('/keycraft');
const FOLDER = path.join(DIR, 'data', 'layouts');
const ROWS = [
	'1 q w e r t y u i o p [',
	'2 a s d f g h j k l ; ]',
	"3 z x c v b n m , . / '",
	'4 5 6 7 8 9'
];
const KEYS = ROWS.join('').replace(/ /g, '');
const klf = (rows = ROWS, type = 'rowstag') => [type, ...rows].join('\n');

/** The reading of one file's text. */
function read(text) {
	const { exports } = loadTool(TOOL, { stubs: { 'node:fs': memoryFs({ 'a.klf': text }) } });
	return exports.readKlf('a.klf');
}

/** A checkout of `count` numbered layouts, and other files. */
const checkout = (count, more = {}) => ({
	[path.join(DIR, 'LICENSE')]: '\n The licence \n\n',
	...Object.fromEntries(
		Array.from({ length: count }, (_, i) => [
			path.join(FOLDER, `n${String(i).padStart(3, '0')}.klf`),
			klf()
		])
	),
	...Object.fromEntries(Object.entries(more).map(([name, text]) => [path.join(FOLDER, name), text]))
});

test('the scorer leaves its marked names out, wherever the mark stands', () => {
	const { isReference } = loadTool(TOOL).exports;
	for (const name of ['qwerty', 'trailing_', 'mid_dle', 'flipped', 'best', 'opt', 'a-op'])
		assert.equal(isReference(name), true, name);
	for (const name of [
		'_draft',
		'a-flipped',
		'a-flipped-b',
		'a-best',
		'a-best2',
		'a-opt',
		'a-opt-b'
	])
		assert.equal(isReference(name), false, name);
});

test('a file gives its geometry, its 42 keys and its first comment', () => {
	assert.deepEqual(read(klf()), { type: 'rowstag', keys: KEYS, credit: '' });
	const text = [
		'',
		'  #  By # someone  ',
		'# second',
		'',
		' ORTHO grid ',
		` ${ROWS[0].replace(/ /g, '\t ')} `,
		'',
		'#between',
		...ROWS.slice(1)
	].join('\r\n');
	assert.deepEqual(read(text), { type: 'ortho', keys: KEYS, credit: 'By # someone' });
	assert.equal(read(`#tight\n${klf()}`).credit, 'tight');
});

test('the geometry is the start of the first line', () => {
	for (const type of ['rowstag', 'anglemod', 'ortho', 'colstag'])
		assert.equal(read(klf(ROWS, `${type} board`)).type, type);
	assert.throws(() => read(klf(ROWS, 'my rowstag')), {
		message: 'a.klf: unknown layout type "my rowstag"'
	});
	assert.throws(() => read('# only a comment\n'), {
		message: 'a.klf: unknown layout type undefined'
	});
});

test('the escapes give an empty key or the character itself', () => {
	const rows = ['~ _ ~~ __ ## ~ _ u i o p [', ...ROWS.slice(1)];
	assert.equal(read(klf(rows)).keys.slice(0, 13), '  ~_#  uiop[2');
	assert.equal(read(klf(rows)).keys.length, 42);
});

test('a row of another length is refused with its number', () => {
	const change = (r, row) => klf(ROWS.map((one, i) => (i === r ? row : one)));
	assert.throws(() => read(change(0, ROWS[0].slice(2))), {
		message: 'a.klf: row 1 has 11 keys, expected 12'
	});
	assert.throws(() => read(change(2, `${ROWS[2]} 0`)), {
		message: 'a.klf: row 3 has 13 keys, expected 12'
	});
	assert.throws(() => read(change(3, `${ROWS[3]} 0`)), {
		message: 'a.klf: row 4 has 7 keys, expected 6'
	});
	assert.throws(() => read(klf(ROWS.slice(0, 3))), {
		message: 'a.klf: row 4 has 0 keys, expected 6'
	});
});

test('a key is one ASCII byte, typed once', () => {
	const first = (key) => klf([ROWS[0].replace('1', key), ...ROWS.slice(1)]);
	for (const key of ['ab', 'é'])
		assert.throws(() => read(first(key)), {
			message: `a.klf: key "${key}" is not one ASCII character`
		});
	assert.throws(() => read(first('6')), { message: 'a.klf: "6" twice' });
	assert.equal(read(first('Q')).keys[0], 'Q', 'a capital is another character');
});

test('the document holds the reference layouts in name order, with the licence', () => {
	const files = checkout(98, {
		'zz.last.KLF': klf(ROWS, 'colstag'),
		'aa.klf': `# credit\n${klf()}`,
		'_draft.klf': 'refused if read',
		'a-best.klf': 'refused if read',
		'notes.txt': 'not a layout',
		'klf.md': 'not a layout'
	});
	const { exports } = loadTool(TOOL, { stubs: { 'node:fs': memoryFs(files) } });
	const document = exports.build(DIR);
	const committed = JSON.parse(fs.readFileSync(OUT, 'utf8'));
	assert.deepEqual(Object.keys(document), ['_description', 'source', 'layouts']);
	assert.equal(document._description, committed._description);
	assert.deepEqual(document.source, { ...committed.source, licence_notice: 'The licence' });
	assert.equal(document.layouts.length, 100);
	assert.deepEqual(document.layouts[0], {
		name: 'aa',
		type: 'rowstag',
		keys: KEYS,
		credit: 'credit'
	});
	assert.equal(document.layouts[1].name, 'n000');
	assert.equal(document.layouts[98].name, 'n097');
	assert.deepEqual(document.layouts[99], {
		name: 'zz.last',
		type: 'colstag',
		keys: KEYS,
		credit: ''
	});
});

test('fewer than a hundred layouts are refused', () => {
	const { exports } = loadTool(TOOL, { stubs: { 'node:fs': memoryFs(checkout(99)) } });
	assert.throws(() => exports.build(DIR), {
		message: `only 99 keycraft layouts read from ${FOLDER}`
	});
});

test('the command writes the document, and only as the command', () => {
	const memory = memoryFs(checkout(100));
	const run = loadTool(TOOL, { stubs: { 'node:fs': memory }, argv: [DIR], main: true });
	assert.deepEqual(memory.written, [OUT]);
	assert.equal(memory.store.get(OUT), `${JSON.stringify(run.exports.build(DIR), null, '\t')}\n`);
	assert.deepEqual(run.out, ['import-keycraft-layouts — 100 reference layouts']);
	const idle = memoryFs(checkout(100));
	assert.deepEqual(loadTool(TOOL, { stubs: { 'node:fs': idle }, argv: [DIR] }).out, []);
	assert.deepEqual(idle.written, []);
});

test('the command needs a checkout holding data/layouts', () => {
	const usage = {
		message: `usage: node ${repoPaths.rel('tools.build', 'imports/import-keycraft-layouts.cjs')} <checkout of rbscholtus/keycraft>`
	};
	for (const argv of [[], [DIR]]) {
		const memory = memoryFs({ [path.join(DIR, 'LICENSE')]: 'x' });
		assert.throws(() => loadTool(TOOL, { stubs: { 'node:fs': memory }, argv, main: true }), usage);
		assert.deepEqual(memory.written, []);
	}
});

test('a checkout with data/ but no layouts in it is the wrong one', () => {
	const memory = memoryFs({ [path.join(DIR, 'data', 'readme')]: 'x' });
	assert.throws(() => loadTool(TOOL, { stubs: { 'node:fs': memory }, argv: [DIR], main: true }), {
		message: /^usage: node /
	});
});
