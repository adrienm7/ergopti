// tools/maintainer/new-geometry.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Geometry Scaffold
 * DESCRIPTION:
 * `npm run new:geometry -- <id> "<name>" --from <geometry id>` adds a keyboard
 * geometry to @ergopti/keyviz: its file under
 * {keyviz}/src/common/geometries/, starting as a copy of the
 * keys of the geometry it comes from, its line in the catalogue (index.js),
 * its id in the catalogue test's expected list, its files in the list of what
 * the npm package holds (package-tarballs.json) and a test of its own.
 *
 * FEATURES & RATIONALE:
 * 1. The copy passes the closed geometry schema from the first commit; the
 *    contributor then reshapes the keys and the tests keep it valid.
 * 2. A geometry's name is the board's own name, the same in every language
 *    (a page may override it), so the scaffold writes no locale key.
 * 3. Fail fast: a malformed or existing id, an id naming a file already
 *    there, a short name or an unknown source geometry is refused before any
 *    file is written.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const lib = require('./scaffold-lib.cjs');

const KEYVIZ = `${repoPaths.rel('packages')}/layout/keyviz`;
const DIR = `${KEYVIZ}/src/common/geometries`;
const INDEX_REL = `${DIR}/index.js`;
const CATALOGUE_TEST_REL = `${KEYVIZ}/tests/common/unit/geometry.test.js`;
const TARBALLS_REL = repoPaths.rel('tools.ci', 'publishing/package-tarballs.json');
const SOURCES = Object.freeze(['staggered.js', 'ergonomic.js']);
const DECLARATION = /export const ([A-Z0-9_]+) = freezeGeometry\(\{\s*id: '([a-z0-9_]+)'/g;

/**
 * Lists the paths a plan reads.
 * @returns {string[]} The catalogue, its sources, its test and the npm file list.
 */
function inputs() {
	return [INDEX_REL, CATALOGUE_TEST_REL, TARBALLS_REL, ...SOURCES.map((file) => `${DIR}/${file}`)];
}

/**
 * Adds a geometry's module and its type declaration to what the npm package holds.
 * @param {string} text The text of package-tarballs.json.
 * @param {string} file The module's file name.
 * @returns {string} The new text.
 */
function withPackedFiles(text, file) {
	const ledger = JSON.parse(text);
	const { files } = ledger.packages['@ergopti/keyviz'];
	const stem = file.replace(/\.js$/, '');
	for (const [root, name] of [
		[files, file],
		[files.types, `${stem}.d.ts`]
	]) {
		const { common } = root.src;
		const names = [...new Set([...Object.keys(common.geometries), name])].sort();
		common.geometries = Object.fromEntries(names.map((entry) => [entry, true]));
	}
	return `${JSON.stringify(ledger, null, '\t')}\n`;
}

/**
 * Plans the new geometry.
 * @param {Record<string, string>} texts The texts of inputs().
 * @param {{id: string, name: string, from: string}} request The geometry.
 * @returns {Record<string, string>} The new and changed files.
 */
function plan(texts, { id, name, from }) {
	if (!/^[a-z][a-z0-9]*(?:_[a-z0-9]+)*$/.test(String(id)))
		throw new Error(`id « ${id} »: write lowercase snake_case, such as split_3x5_2`);
	if (typeof name !== 'string' || name.trim().length < 3)
		throw new Error('give the board its name');
	const known = new Map();
	for (const file of SOURCES)
		for (const [, constant, geometry] of texts[`${DIR}/${file}`].matchAll(DECLARATION))
			known.set(geometry, { constant, file });
	if (known.has(id) || texts[CATALOGUE_TEST_REL].includes(`'${id}'`))
		throw new Error(`geometry ${id} already exists`);
	const source = known.get(from);
	if (!source)
		throw new Error(`--from « ${from} »: not a geometry (${[...known.keys()].join(', ')})`);
	const constant = id.toUpperCase();
	const file = `${id.replace(/_/g, '-')}.js`;
	const rel = `${DIR}/${file}`;
	if (Object.hasOwn(texts, rel)) throw new Error(`${rel} already exists`);
	const testRel = `${KEYVIZ}/tests/common/unit/geometry-${file.replace(/\.js$/, '')}.test.js`;
	const module = [
		`// ${rel}`,
		'',
		'/**',
		' * ==============================================================================',
		` * MODULE: ${name.trim()} Geometry`,
		' * DESCRIPTION:',
		` * The ${name.trim()} board. It starts as a copy of the keys of ${source.constant}`,
		' * (new:geometry); reshape them to the board, the catalogue test keeps it valid.',
		' * ==============================================================================',
		' */',
		'',
		`import { freezeGeometry } from './build.js';`,
		`import { ${source.constant} } from './${source.file}';`,
		'',
		`export const ${constant} = freezeGeometry({`,
		`\tid: '${id}',`,
		`\tname: '${name.trim().replace(/\\/g, '\\\\').replace(/'/g, "\\'")}',`,
		`\tfamily: ${source.constant}.family,`,
		`\tkeys: ${source.constant}.keys.map((key) => ({ ...key, ...(key.bottom ? { bottom: { ...key.bottom } } : {}) }))`,
		'});',
		''
	].join('\n');
	const index = texts[INDEX_REL];
	const lastImport = index.lastIndexOf('\nimport ');
	const importEnd = index.indexOf(';\n', lastImport) + 2;
	const listEnd = index.indexOf('\n\t\t].map(');
	if (lastImport === -1 || importEnd === 1 || listEnd === -1)
		throw new Error(`${INDEX_REL}: the import block or the GEOMETRIES list was not found`);
	const nextIndex =
		index.slice(0, importEnd) +
		`import { ${constant} } from './${file}';\n` +
		index.slice(importEnd, listEnd) +
		`,\n\t\t\t${constant}` +
		index.slice(listEnd);
	const catalogueTest = texts[CATALOGUE_TEST_REL];
	const expectedEnd = catalogueTest.indexOf('\n];', catalogueTest.indexOf('const EXPECTED = ['));
	if (expectedEnd === -1) throw new Error(`${CATALOGUE_TEST_REL}: the EXPECTED list was not found`);
	const entry = path.posix.relative(path.posix.dirname(testRel), `${KEYVIZ}/src/common/index.js`);
	const ownTest = [
		`// ${testRel}`,
		'',
		'/**',
		` * The ${name.trim()} geometry is in the catalogue under its id and passes the schema.`,
		' */',
		'',
		"import { test } from 'node:test';",
		"import assert from 'node:assert/strict';",
		`import { geometryProblems, getGeometry } from '${entry}';`,
		'',
		`test('${id} is shipped and valid', () => {`,
		`\tconst geometry = getGeometry('${id}');`,
		`\tassert.equal(geometry.id, '${id}');`,
		'\tassert.deepEqual(geometryProblems(geometry), []);',
		'});',
		''
	].join('\n');
	return {
		[rel]: module,
		[INDEX_REL]: nextIndex,
		[CATALOGUE_TEST_REL]: `${catalogueTest.slice(0, expectedEnd)},\n\t'${id}'${catalogueTest.slice(expectedEnd)}`,
		[TARBALLS_REL]: withPackedFiles(texts[TARBALLS_REL], file),
		[testRel]: ownTest
	};
}

async function main() {
	const { options, words } = lib.parseArgs(process.argv.slice(2));
	if (words.length !== 2 || typeof options.from !== 'string')
		throw new Error('usage: npm run new:geometry -- <id> "<name>" --from <geometry id>');
	const root = repoPaths.REPO_ROOT;
	const read = inputs();
	const files = plan(lib.readTexts(root, read), {
		id: words[0],
		name: words[1],
		from: options.from
	});
	// An id can name a file the plan never read (build, apple): only the disk knows.
	for (const rel of Object.keys(files))
		if (!read.includes(rel) && fs.existsSync(path.join(root, rel)))
			throw new Error(`${rel} already exists`);
	await lib.writeFiles(root, files);
	for (const rel of Object.keys(files)) console.log(`  ${rel}`);
	console.log('Reshape the keys, then run npm run test:keyviz and npm run gen.');
}

if (require.main === module) lib.run('new:geometry', main);

module.exports = { plan, inputs, TARBALLS_REL };
