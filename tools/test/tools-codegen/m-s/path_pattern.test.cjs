// tools/test/tools-codegen/m-s/path_pattern.test.cjs

/**
 * ==============================================================================
 * MODULE: Tests Of Path Patterns, Ledgers And The Zero Gate
 * DESCRIPTION:
 * A pattern matches the folder the manifest gives and nothing near it; a ledger on
 * disk names its files by id and gives its caller paths; a gate without exceptions
 * says where each place stands.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { matching } = require('../../../lib/path_pattern.cjs');
const { readLedger, writeLedger } = require('../../../lib/quality/ledger.cjs');
const { placesOf } = require('../../../lib/quality/zero_gate.cjs');
const { find } = require('../../../lib/path-literals/scope.cjs');
const { spelledIds } = require('../../../lib/path-literals/spelled.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const TESTS = repoPaths.rel('tools.test');
const DRIVER = repoPaths.rel('ergoptia.macos');
const kinds = (file, text) => find(file, text).map(({ kind }) => kind);

test('a pattern reads its folders by id and keeps its flags', () => {
	const pattern = matching.gm`^run: node {tools.test}/(\w+)\.cjs$`;
	assert.equal(pattern.flags, 'gm');
	const text = `run: node ${TESTS}/one.cjs\nrun: node ${TESTS}/two.cjs`;
	assert.deepEqual(
		[...text.matchAll(pattern)].map((m) => m[1]),
		['one', 'two']
	);
	assert.doesNotMatch(`run: node x${TESTS}/one.cjs`, matching`^run: node {tools.test}/`);
});

test('the dot of a folder matches a dot alone', () => {
	const workflows = repoPaths.rel('github.workflows');
	assert.match(`${workflows}/ci.yml`, matching`^{github.workflows}/`);
	assert.doesNotMatch(`${workflows.replace('.', 'x')}/ci.yml`, matching`^{github.workflows}/`);
});

test('a quantifier and an escaped brace are no id, and an unknown id is refused', () => {
	assert.match('aa {tools}', matching`^a{2} \{tools\}$`);
	assert.throws(() => matching`{no.such.folder}/x`, /no\.such\.folder/);
});

test('a ledger names its files by id on disk and by path for its reader', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ledger-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const file = path.join(folder, 'ledger.json');
	const ledger = {
		_comment: 'see {tools.test}/x.cjs',
		files: { [`${TESTS}/x.cjs`]: { tools: 1 }, 'package.json': { tools: 2 } }
	};
	writeLedger(file, ledger);
	const written = JSON.parse(fs.readFileSync(file, 'utf8'));
	assert.deepEqual(Object.keys(written.files), ['{tools.test}/x.cjs', 'package.json']);
	assert.equal(written._comment, ledger._comment, 'a comment is a text and stays as written');
	assert.deepEqual(readLedger(file), ledger);
});

test('the finder sees a path in a regular expression and a folder that ends a text', () => {
	const kinds = (text) => find('x.cjs', text).map(({ kind }) => kind);
	const slash = String.raw`\/`;
	const inRegex = (id) => repoPaths.rel(id).replaceAll('/', slash);
	assert.deepEqual(kinds(`/^${inRegex('ergoptia.windows')}${slash}x/`), ['escaped']);
	assert.deepEqual(kinds(`/node ${inRegex('tools')}${slash}[a-z]+/`), ['escaped']);
	assert.deepEqual(kinds(`/a${slash}${inRegex('tools')}${slash}b/`), []);
	assert.deepEqual(kinds(`f.startsWith('${repoPaths.rel('lab')}/')`), ['slash']);
	assert.deepEqual(kinds(`x = '${repoPaths.rel('tools')}/';`), ['slash']);
	assert.deepEqual(kinds('"tools": "docs("'), []);
});

test('the gate gives the file, the line and the kind of a place', () => {
	const file = repoPaths.rel('tools.test', 'tools-codegen/m-s/path_pattern.test.cjs');
	const seen = (name, text) => [
		{ kind: 'slash', index: text.indexOf("'use strict'"), match: name.slice(0, 5) }
	];
	const line = fs.readFileSync(__filename, 'utf8').split("'use strict'")[0].split('\n').length;
	assert.deepEqual(placesOf(file, seen), [`${file}:${line} slash "tools"`]);
	assert.deepEqual(placesOf('no/such/file.cjs', seen), []);
});

test('a path below any folder is found, in either separator, and an address is not', () => {
	const back = (by) => TESTS.replaceAll('/', by);
	assert.deepEqual(kinds('zz.lua', `f("/App.app/Contents/Resources/${DRIVER}/x.lua")`), ['held']);
	assert.deepEqual(kinds('zz.lua', `f("/repo/${TESTS}/x.lua")`), ['held']);
	assert.deepEqual(kinds('zz.lua', `-- Lives in ${DRIVER}.`), ['slash']);
	assert.deepEqual(kinds('zz.ps1', `"\${{ github.workspace }}\\${back('\\')}"`), ['backslash']);
	assert.deepEqual(kinds('zz.cjs', `'C:\\\\repo\\\\${back('\\\\')}\\\\x'`), ['backslash']);
	assert.deepEqual(kinds('zz.lua', `f("https://github.com/a/b/tree/main/${DRIVER}/x")`), []);
	assert.deepEqual(kinds('zz.lua', `f("/any/${TESTS}/x.lua")`), [], 'two common words');
});

test('the trigger paths of a workflow are not places, and its steps are', () => {
	const file = `${repoPaths.rel('github.workflows')}/zz.yml`;
	const on = `on:\n  push:\n    paths:\n      - '${TESTS}/x.cjs'\n`;
	assert.deepEqual(kinds(file, `${on}jobs:\n`), []);
	assert.deepEqual(kinds(file, `${on}jobs:\n  a: node ${TESTS}/x.cjs\n`), ['slash']);
});

test('PowerShell reads a folder in the separator of Windows', () => {
	const read = String.raw`"$root\$($env:P_TOOLS_TEST.Replace('/', '\'))\x.cjs"`;
	const spelt = `"$root\\${TESTS.replaceAll('/', '\\')}\\x.cjs"`;
	assert.equal(spelledIds(read), spelt);
	assert.equal(
		spelledIds(read.replace('TOOLS_TEST', 'NO_SUCH')),
		read.replace('TOOLS_TEST', 'NO_SUCH')
	);
});
