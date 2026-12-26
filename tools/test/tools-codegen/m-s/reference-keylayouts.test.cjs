// tools/test/tools-codegen/m-s/reference-keylayouts.test.cjs

/**
 * ==============================================================================
 * MODULE: Reference Keylayouts Generator Behaviour
 * DESCRIPTION:
 * The reference layouts must be composed from their own table on an ISO board,
 * a refused layout must stop the generation with its problems, and the file
 * must be one the composer reads back identically.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const repoPaths = require('../../../lib/repo-paths.cjs');
const generator = require('../../../codegen/layouts/codegen-reference-keylayouts.cjs');
const { loadComposer } = require('../../../lib/layouts/layout-composer.cjs');
const { makeTree } = require('../helpers/script-tree-theme.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-reference-keylayouts.cjs`;
const OUTPUT = repoPaths.rel('layouts.reference', 'azerty.keylayout');

/** A composer that reports what it was asked to build. */
const STUB = (ok) => `exports.loadComposer = () => ({
	REFERENCE: { azerty: { name: 'French' } },
	TABLE: { table: true },
	SOURCES: { azerty: { src: 1 } },
	Composer: {
		SCHEMA_VERSION: 7,
		build: (declaration, sources, table) => ${
			ok
				? '({ ok: true, layout: { declaration, sources, table } })'
				: "({ ok: false, problems: ['dead key lost'] })"
		},
		serialize: (layout, table) => JSON.stringify({ layout, table })
	}
});
`;

function project(t, ok) {
	return makeTree(t, {
		copy: [SCRIPT, `${repoPath('{tools.lib}')}/repo-paths.cjs`, 'manifest/paths.json'],
		files: { [`${repoPath('{tools.lib}')}/layouts/layout-composer.cjs`]: STUB(ok) }
	});
}

test('the command composes the reference table on an ISO board and writes it', (t) => {
	const tree = project(t, true);
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /wrote .*azerty\.keylayout/);
	const source = { source: 'azerty' };
	assert.deepEqual(JSON.parse(tree.read(OUTPUT)), {
		layout: {
			declaration: {
				schema_version: 7,
				name: 'French',
				keycode_convention: 'iso',
				layers: { base: source, shift: source, altgr: source, shift_altgr: source }
			},
			sources: { azerty: { src: 1 } },
			table: { table: true }
		},
		table: { table: true }
	});
});

test('a refused layout stops the generation with its problems and writes nothing', (t) => {
	const tree = project(t, false);
	const run = tree.run(SCRIPT);
	assert.notEqual(run.status, 0);
	assert.match(run.stderr, /the reference layout azerty is refused: \["dead key lost"\]/);
	assert.equal(tree.exists(OUTPUT), false);
});

test('the drawn layouts are the reference ids, written under the reference folder', () => {
	assert.deepEqual([...generator.DRAWN], ['azerty']);
	assert.equal(generator.outputOf('azerty'), path.join(repoPaths.REPO_ROOT, OUTPUT));
});

test('the real composed AZERTY reads back and recompiles to the same file', () => {
	const { Composer, TABLE, SOURCES, REFERENCE } = loadComposer();
	const text = generator.buildSource('azerty');
	const parsed = Composer.parseSource('azerty', text, generator.CONVENTION, TABLE);
	const layers = Object.fromEntries(
		['base', 'shift', 'altgr', 'shift_altgr'].map((layer) => [layer, { source: 'azerty' }])
	);
	const built = Composer.build(
		{
			schema_version: Composer.SCHEMA_VERSION,
			name: REFERENCE.azerty.name,
			keycode_convention: generator.CONVENTION,
			layers
		},
		{ ...SOURCES, azerty: parsed },
		TABLE
	);
	assert.equal(built.ok, true, JSON.stringify(built.problems));
	// Recompiling namespaces each dead key by its source a second time, nothing else.
	const again = Composer.serialize(built.layout, TABLE).replaceAll('azerty__azerty__', 'azerty__');
	assert.equal(again, text);
	assert.match(text, /name="AZERTY \(FR\)"/);
});
