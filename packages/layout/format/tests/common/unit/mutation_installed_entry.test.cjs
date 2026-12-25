// packages/layout/format/tests/common/unit/mutation_installed_entry.test.cjs

/**
 * ==============================================================================
 * MODULE: Installed Entry Tests
 * DESCRIPTION:
 * The entry npm users load reads the model, the TOML codec and the key tables
 * the packer copies beside it. The repository has no such folder: each read of
 * it is answered by the file publishConfig.include copies there, and every call
 * of the entry must answer as the repository's own binding does.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const repoPaths = require('../../../../../../tools/lib/repo-paths.cjs');
const { loadLayoutSource } = require('../../../../../../tools/lib/layout-source.cjs');

const PACKAGE = path.resolve(__dirname, '..', '..', '..');
const { include } = require('../../../package.json').publishConfig;

/** The file the packer copies to a path of the package. */
function original(copied) {
	const from = include[copied];
	return from.startsWith('{')
		? path.join(repoPaths.REPO_ROOT, repoPaths.expand(from))
		: path.resolve(PACKAGE, from);
}

/** The installed entry, loaded as an installed package would load it. */
function installed(t) {
	const read = fs.readFileSync;
	t.mock.method(fs, 'readFileSync', (file, ...rest) => {
		const inside = path.relative(PACKAGE, String(file)).split(path.sep).join('/');
		return read(inside in include ? original(inside) : file, ...rest);
	});
	const entry = require.resolve('../../../src/node/index.js');
	delete require.cache[entry];
	return require(entry);
}

/** A value without the prototypes of the context that made it. */
const plain = (value) => JSON.parse(JSON.stringify(value));

test('every call of the installed entry answers as the repository binding', (t) => {
	const api = installed(t);
	const repo = loadLayoutSource();
	const keylayout = fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'tests', 'corpus', 'layouts', 'source', 'source.keylayout'),
		'utf8'
	);

	const source = api.importKeylayout(keylayout, 'installed_entry', 'iso');
	assert.deepEqual(
		plain(source),
		plain(repo.importStructured(keylayout, 'installed_entry', 'iso'))
	);
	const text = api.write(source);
	assert.equal(text, repo.write(source));
	assert.deepEqual(plain(api.read(text)), plain(repo.read(text)));
	assert.equal(api.validate(source), source);
	const compiled = api.compileKeylayout(source, { variant: 'iso' });
	const expected = repo.compileKeylayout(source, { variant: 'iso' });
	assert.deepEqual(plain(compiled), {
		text: expected.text,
		convention: expected.convention,
		omitted: plain(expected.omitted)
	});
	assert.deepEqual(plain(api.compileEmulation(source)), plain(repo.compileEmulation(source)));
	assert.deepEqual(plain(api.target(source, 'linux')), plain(repo.target(source, 'linux')));
});
