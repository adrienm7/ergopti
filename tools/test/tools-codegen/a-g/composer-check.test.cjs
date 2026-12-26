// tools/test/tools-codegen/a-g/composer-check.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Check Codegen Behaviour Tests
 * DESCRIPTION:
 * The composer model has its own tests, so a fixture loader stands for it in a
 * disposable tree; one test then compiles the shipped declaration for real.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO, repoPaths, withTree, runScript, read, put } = require('../helpers/script-tree.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-layout-composer-check.cjs`;
const DIR = `${repoPaths.rel('ergoptia.shared')}/layouts/data/composer_check`;
const OUTPUT = `${repoPaths.rel('layouts')}/_generated/common/data/composer_check/composed.keylayout`;

// Serialises what it was handed, so the test sees what the script passed on.
const LOADER = `'use strict';
module.exports.loadComposer = () => ({
	TABLE: 'table',
	SOURCES: 'sources',
	Composer: {
		build: (declaration, sources, table) =>
			declaration.refuse
				? { ok: false, problems: declaration.refuse }
				: { ok: true, layout: [declaration.name, sources, table] },
		serialize: (layout, table) => layout.join('|') + '|' + table + '\\n'
	}
});
`;

const tree = (declaration) => ({
	copy: [SCRIPT],
	files: {
		[`${repoPath('{tools.lib}')}/layouts/layout-composer.cjs`]: LOADER,
		[`${DIR}/composition.json`]: JSON.stringify(declaration)
	}
});

test('the command compiles the declaration into composed.keylayout', () => {
	withTree(tree({ name: 'demo' }), (root) => {
		put(root, 'load.cjs', `require('./${SCRIPT}');\n`);
		assert.equal(runScript(root, 'load.cjs').status, 0);
		assert.ok(!fs.existsSync(path.join(root, OUTPUT)), 'requiring writes nothing');
		const run = runScript(root, SCRIPT);
		assert.equal(run.status, 0, run.stderr);
		assert.equal(read(root, OUTPUT), 'demo|sources|table|table\n');
		assert.equal(
			run.stdout,
			'codegen:layout-composer-check — compiling the check composition…\n' +
				`codegen:layout-composer-check — wrote ${path.join(root, OUTPUT)}\n`
		);
	});
});

test('a refused declaration stops with its problem codes and keeps the old file', () => {
	const spec = tree({ refuse: [{ code: 'no_such_source' }] });
	spec.files[OUTPUT] = 'previous';
	withTree(spec, (root) => {
		const run = runScript(root, SCRIPT);
		assert.notEqual(run.status, 0);
		assert.ok(
			run.stderr.includes('the check composition is refused: [{"code":"no_such_source"}]'),
			run.stderr
		);
		assert.equal(read(root, OUTPUT), 'previous');
	});
});

test('the shipped declaration compiles to the committed layout', () => {
	const codegen = require(path.join(REPO, SCRIPT));
	assert.equal(codegen.OUT_PATH, path.join(REPO, OUTPUT));
	assert.equal(codegen.buildSource(), read(REPO, OUTPUT));
});
