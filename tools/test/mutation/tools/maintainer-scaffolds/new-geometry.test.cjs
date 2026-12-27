// tools/test/mutation/tools/maintainer-scaffolds/new-geometry.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Geometry Scaffold Mutation Suite
 * DESCRIPTION:
 * On a two-geometry package held in memory: the files the scaffold writes, the
 * names it refuses, and that no existing file is ever replaced.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');

const repoPaths = require('../../../../lib/repo-paths.cjs');
const geometry = require('../../../../maintainer/new-geometry.cjs');
const { ROOT, scaffold } = require('./scaffold-harness.cjs');

const KEYVIZ = `${repoPaths.rel('packages')}/layout/keyviz`;
const DIR = `${KEYVIZ}/src/common/geometries`;
const INDEX = `${DIR}/index.js`;
const CATALOGUE_TEST = `${KEYVIZ}/tests/common/unit/geometry.test.js`;
const TARBALLS = geometry.TARBALLS_REL;

const INDEX_TEXT = [
	"import { ISO } from './staggered.js';",
	"import { PLANCK } from './ergonomic.js';",
	'',
	'export const G = Object.fromEntries(',
	'\t\t[',
	'\t\t\tISO,',
	'\t\t\tPLANCK',
	'\t\t].map((g) => [g.id, g])',
	');',
	''
].join('\n');

const tree = () => ({
	[`${DIR}/staggered.js`]: "export const ISO = freezeGeometry({\n\tid: 'iso',\n});\n",
	[`${DIR}/ergonomic.js`]: "export const PLANCK = freezeGeometry({ id: 'ortho_4x12' });\n",
	[INDEX]: INDEX_TEXT,
	[CATALOGUE_TEST]: "const A = [\n];\nconst EXPECTED = [\n\t'iso',\n\t'listed'\n];\n",
	[TARBALLS]: JSON.stringify({
		packages: {
			'@ergopti/keyviz': {
				files: {
					src: { common: { geometries: { 'rows.js': true, 'apple.js': true } } },
					types: { src: { common: { geometries: { 'rows.d.ts': true } } } }
				}
			}
		}
	})
});

const request = { id: 'split_3x5_2', name: "  Bob's \\ board  ", from: 'ortho_4x12' };

test('the plan reads the catalogue, its test, the npm list and both sources', () => {
	assert.deepEqual(geometry.inputs(), [
		INDEX,
		CATALOGUE_TEST,
		TARBALLS,
		`${DIR}/staggered.js`,
		`${DIR}/ergonomic.js`
	]);
	assert.match(TARBALLS, /publishing\/package-tarballs\.json$/);
});

test('the new module copies the keys of the geometry it comes from', () => {
	const files = geometry.plan(tree(), request);
	const rel = `${DIR}/split-3x5-2.js`;
	assert.equal(
		files[rel],
		`// ${rel}

/**
 * ==============================================================================
 * MODULE: Bob's \\ board Geometry
 * DESCRIPTION:
 * The Bob's \\ board board. It starts as a copy of the keys of PLANCK
 * (new:geometry); reshape them to the board, the catalogue test keeps it valid.
 * ==============================================================================
 */

import { freezeGeometry } from './build.js';
import { PLANCK } from './ergonomic.js';

export const SPLIT_3X5_2 = freezeGeometry({
\tid: 'split_3x5_2',
\tname: 'Bob\\'s \\\\ board',
\tfamily: PLANCK.family,
\tkeys: PLANCK.keys.map((key) => ({ ...key, ...(key.bottom ? { bottom: { ...key.bottom } } : {}) }))
});
`
	);
});

test('the catalogue, its expected list and its own test name the new geometry', () => {
	const files = geometry.plan(tree(), request);
	assert.equal(
		files[INDEX],
		INDEX_TEXT.replace(
			"from './ergonomic.js';\n",
			"from './ergonomic.js';\nimport { SPLIT_3X5_2 } from './split-3x5-2.js';\n"
		).replace('PLANCK\n\t\t]', 'PLANCK,\n\t\t\tSPLIT_3X5_2\n\t\t]')
	);
	assert.equal(
		files[CATALOGUE_TEST],
		"const A = [\n];\nconst EXPECTED = [\n\t'iso',\n\t'listed',\n\t'split_3x5_2'\n];\n"
	);
	const own = `${KEYVIZ}/tests/common/unit/geometry-split-3x5-2.test.js`;
	assert.equal(
		files[own],
		`// ${own}

/**
 * The Bob's \\ board geometry is in the catalogue under its id and passes the schema.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { geometryProblems, getGeometry } from '../../../src/common/index.js';

test('split_3x5_2 is shipped and valid', () => {
\tconst geometry = getGeometry('split_3x5_2');
\tassert.equal(geometry.id, 'split_3x5_2');
\tassert.deepEqual(geometryProblems(geometry), []);
});
`
	);
	assert.equal(Object.keys(files).length, 5);
});

test('the npm list gains the module and its types, in name order', () => {
	const text = geometry.plan(tree(), request)[TARBALLS];
	const { files } = JSON.parse(text).packages['@ergopti/keyviz'];
	assert.deepEqual(Object.entries(files.src.common.geometries), [
		['apple.js', true],
		['rows.js', true],
		['split-3x5-2.js', true]
	]);
	assert.deepEqual(Object.keys(files.types.src.common.geometries), [
		'rows.d.ts',
		'split-3x5-2.d.ts'
	]);
	assert.equal(text, `${JSON.stringify(JSON.parse(text), null, '\t')}\n`);
});

test('a malformed id or a name under three letters is refused', () => {
	for (const id of ['Iso2', '1a', 'a__b', 'a_', '_a', 'a-b', ' a', 'a ', 'a/b', ''])
		assert.throws(() => geometry.plan(tree(), { ...request, id }), {
			message: `id « ${id} »: write lowercase snake_case, such as split_3x5_2`
		});
	for (const name of ['ab', '  ab  ', '', undefined, 123])
		assert.throws(() => geometry.plan(tree(), { ...request, name }), {
			message: 'give the board its name'
		});
	assert.ok(geometry.plan(tree(), { ...request, id: 'a', name: 'abc' })[`${DIR}/a.js`]);
	assert.ok(geometry.plan(tree(), { ...request, id: 'ab_c_1' })[`${DIR}/ab-c-1.js`]);
});

test('an existing geometry or an unknown source is refused', () => {
	for (const id of ['iso', 'ortho_4x12', 'listed'])
		assert.throws(() => geometry.plan(tree(), { ...request, id }), {
			message: `geometry ${id} already exists`
		});
	assert.throws(() => geometry.plan(tree(), { ...request, from: 'nope' }), {
		message: '--from « nope »: not a geometry (iso, ortho_4x12)'
	});
});

test('an id that names a source or catalogue file is refused', () => {
	for (const id of ['index', 'staggered', 'ergonomic'])
		assert.throws(() => geometry.plan(tree(), { ...request, id }), {
			message: `${DIR}/${id}.js already exists`
		});
});

test('a catalogue the scaffold cannot edit is refused', () => {
	const missing = { message: `${INDEX}: the import block or the GEOMETRIES list was not found` };
	for (const index of [
		"import { ISO } from './staggered.js';\n\t\t].map(f);\n",
		"\nimport { ISO } from './staggered.js'\n\t\t].map(f)\n",
		"\nimport { ISO } from './staggered.js';\nconst G = [ISO];\n"
	])
		assert.throws(() => geometry.plan({ ...tree(), [INDEX]: index }, request), missing);
	const noList = { ...tree(), [CATALOGUE_TEST]: 'const EXPECTED = [];\n' };
	assert.throws(() => geometry.plan(noList, request), {
		message: `${CATALOGUE_TEST}: the EXPECTED list was not found`
	});
});

const command = ['dome_1', 'Dome', '--from', 'iso'];

test('the command writes the planned files and names them', async () => {
	const run = scaffold('new-geometry.cjs', { argv: command, texts: tree() });
	assert.deepEqual(
		run.runs.map((r) => r.label),
		['new:geometry']
	);
	await run.runs[0].main();
	const planned = geometry.plan(tree(), { id: 'dome_1', name: 'Dome', from: 'iso' });
	assert.deepEqual(run.reads, [[ROOT, geometry.inputs()]]);
	assert.deepEqual(run.written, [[ROOT, planned]]);
	assert.deepEqual(run.logs, [
		...Object.keys(planned).map((rel) => [`  ${rel}`]),
		['Reshape the keys, then run npm run test:keyviz and npm run gen.']
	]);
});

test('the command never replaces a file that is already there', async () => {
	for (const rel of [`${DIR}/dome-1.js`, `${KEYVIZ}/tests/common/unit/geometry-dome-1.test.js`]) {
		const run = scaffold('new-geometry.cjs', { argv: command, texts: tree(), existing: [rel] });
		await assert.rejects(run.runs[0].main(), { message: `${rel} already exists` });
		assert.deepEqual(run.written, []);
	}
	const edited = scaffold('new-geometry.cjs', {
		argv: command,
		texts: tree(),
		existing: [INDEX, CATALOGUE_TEST, TARBALLS]
	});
	await edited.runs[0].main();
	assert.equal(edited.written.length, 1);
});

test('a command without id, name or source says how to call it', async () => {
	for (const argv of [
		['dome_1', '--from', 'iso'],
		['dome_1', 'Dome', 'more', '--from', 'iso'],
		['dome_1', 'Dome']
	]) {
		const run = scaffold('new-geometry.cjs', { argv, texts: tree() });
		await assert.rejects(run.runs[0].main(), {
			message: 'usage: npm run new:geometry -- <id> "<name>" --from <geometry id>'
		});
		assert.deepEqual(run.written, []);
	}
});

test('loading the scaffold as a library runs nothing', () => {
	assert.deepEqual(scaffold('new-geometry.cjs', { isMain: false }).runs, []);
});
