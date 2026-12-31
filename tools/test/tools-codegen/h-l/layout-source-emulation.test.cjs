// tools/test/tools-codegen/h-l/layout-source-emulation.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Emulation Tables
 * DESCRIPTION:
 * Runs codegen-layout-source-emulation.cjs with a stand-in layout compiler in a
 * throwaway tree: which document is compiled for which platform, into which
 * fixture file, and what --check refuses.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const PRODUCTS = require('../../../lib/product/products.cjs').manifest;
const test = require('node:test');
const assert = require('node:assert/strict');
const { makeTree } = require('../helpers/script-tree-catalogue.cjs');

// ==========================================
// ==========================================
// ======= 1/ Fixture =======================
// ==========================================
// ==========================================

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-layout-source-emulation.cjs`;
const CORPUS = `${repoPath('{ergoptia.shared}')}/tests/corpus/layouts/source`;
const CATALOG = repoPath('{layouts.registry}');
const SOURCE = `${CATALOG}/ergopti/sources/ergopti.toml`;
const REGISTRY = [
	['ergopti', 'iso'],
	[PRODUCTS.products.app.former[0].folder, 'iso'],
	['ergopti_ansi', 'ansi'],
	[`${PRODUCTS.products.app.former[0].folder}_ansi`, 'ansi']
];
const INPUTS = [
	['emulation_source.toml', '_generated/emulation.json'],
	['source.toml', '_generated/source_emulation.json'],
	['neo2_source.toml', '_generated/neo2_emulation.json'],
	['context_source.toml', '_generated/context_emulation.json']
];

/** A compiler that echoes what it was given. */
const COMPILER = `
'use strict';
const compiler = {
	read: (text) => ({ read: text }),
	compileEmulation: (document, { platform }) => ({ document, platform }),
	// Odd ids come back wrapped in { source }, the others bare.
	importStructured: (text, id, convention) => {
		const document = { imported: text, id, convention };
		return id.endsWith('ansi') ? document : { source: document };
	}
};
module.exports = { compiler, loadLayoutSource: () => compiler };
`;

/** The expected tables of one document. */
const tables = (document) =>
	Object.fromEntries(
		['macos', 'linux', 'windows'].map((platform) => [platform, { document, platform }])
	);
const json = (value) => `${JSON.stringify(value, null, '\t')}\n`;

function expected() {
	const out = {};
	for (const [input, output] of INPUTS) out[output] = json(tables({ read: `text of ${input}` }));
	const ergopti = { 'ergopti.toml': tables({ read: 'ergopti source' }) };
	for (const [id, convention] of REGISTRY)
		ergopti[`${id}/${id}.keylayout`] = tables({ imported: `keys of ${id}`, id, convention });
	out['_generated/ergopti_emulation.json'] = json(ergopti);
	return out;
}

function load(t, committed = {}) {
	const files = {
		[`${repoPath('{tools.lib}')}/layouts/layout-source.cjs`]: COMPILER,
		[SOURCE]: 'ergopti source'
	};
	for (const [input] of INPUTS) files[`${CORPUS}/${input}`] = `text of ${input}`;
	for (const [id] of REGISTRY) files[`${CATALOG}/${id}/${id}.keylayout`] = `keys of ${id}`;
	for (const [name, text] of Object.entries(committed)) files[`${CORPUS}/${name}`] = text;
	const repo = makeTree(t, { copy: [SCRIPT], files });
	return repo;
}

const DONE = '[OK] Layout source emulation tables match the compiler.\n';

// ==========================================
// ==========================================
// ======= 2/ Tables ========================
// ==========================================
// ==========================================

test('one source is compiled for macOS, Linux and Windows', (t) => {
	const repo = load(t);
	const { render } = require(repo.path(SCRIPT));
	const { compiler } = require(repo.path(`${repoPath('{tools.lib}')}/layouts/layout-source.cjs`));
	assert.equal(render(compiler, 'abc'), json(tables({ read: 'abc' })));
	// Importing the module must not regenerate the committed tables.
	for (const [, output] of INPUTS) assert.ok(!repo.exists(`${CORPUS}/${output}`), output);
});

test('the Ergopti tables are keyed by the file each is read from', (t) => {
	const repo = load(t);
	const { renderErgopti } = require(repo.path(SCRIPT));
	const { compiler } = require(repo.path(`${repoPath('{tools.lib}')}/layouts/layout-source.cjs`));
	assert.equal(renderErgopti(compiler), expected()['_generated/ergopti_emulation.json']);
});

// ==========================================
// ==========================================
// ======= 3/ Command =======================
// ==========================================
// ==========================================

test('the command writes the five fixture tables', (t) => {
	const repo = load(t);
	const run = repo.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, DONE);
	for (const [name, text] of Object.entries(expected()))
		assert.equal(repo.read(`${CORPUS}/${name}`), text, name);
});

test('--check accepts current tables', (t) => {
	const run = load(t, expected()).run(SCRIPT, ['--check']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, DONE);
});

test('--check names a stale table and writes nothing', (t) => {
	for (const name of Object.keys(expected())) {
		const repo = load(t, { ...expected(), [name]: 'old\n' });
		const run = repo.run(SCRIPT, ['--check']);
		assert.equal(run.status, 1, name);
		assert.ok(
			run.stderr.includes(
				`${name} is stale: run node ${repoPath('{tools.codegen}')}/layouts/codegen-layout-source-emulation.cjs.`
			),
			run.stderr
		);
		assert.equal(repo.read(`${CORPUS}/${name}`), 'old\n');
	}
});
