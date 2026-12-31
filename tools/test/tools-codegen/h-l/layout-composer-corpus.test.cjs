// tools/test/tools-codegen/h-l/layout-composer-corpus.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Corpus Codegen Tests
 * DESCRIPTION:
 * Runs a copy of codegen-layout-composer-corpus.cjs against a recording
 * composer: the declaration it builds, the file it writes and the refusal of a
 * declaration with problems.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { makeTree } = require('../helpers/script-tree-site.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-layout-composer-corpus.cjs`;
const DIR = `${repoPath('{ergoptia.shared}')}/tests/corpus/layouts/composer`;
const OUTPUT = `${DIR}/_generated/composed.keylayout`;

// The model echoes what it is given, so the wiring is visible in the output.
const COMPOSER = `'use strict';
exports.loadComposer = () => ({
	TABLE: 'table',
	SOURCES: 'sources',
	Composer: {
		build: (declaration, sources, table) =>
			declaration.bad
				? { ok: false, problems: declaration.bad }
				: { ok: true, layout: { declaration, sources, table } },
		serialize: (layout, table) => JSON.stringify([layout, table])
	}
});
`;

function tree(t, declaration) {
	return makeTree(
		t,
		[SCRIPT, `${repoPath('{tools.lib}')}/repo-paths.cjs`, `${repoPath('{tools.lib}')}/paths.cjs`],
		{
			[`${repoPath('{tools.lib}')}/layouts/layout-composer.cjs`]: COMPOSER,
			[`${DIR}/composition.json`]: declaration
		}
	);
}

const EXPECTED = JSON.stringify([
	{ declaration: { name: 'corpus' }, sources: 'sources', table: 'table' },
	'table'
]);

test('the command writes the serialized composition of the declaration', (t) => {
	const repo = tree(t, { name: 'corpus' });
	const result = repo.ok(SCRIPT);
	assert.equal(repo.read(OUTPUT), EXPECTED);
	assert.ok(result.stdout.includes(`wrote ${repo.at(OUTPUT)}\n`));
});

test('requiring it writes nothing and exposes the source and output path', (t) => {
	const repo = tree(t, { name: 'corpus' });
	const generator = require(repo.at(SCRIPT));
	assert.equal(generator.OUT_PATH, repo.at(OUTPUT));
	assert.equal(generator.buildSource(), EXPECTED);
	assert.equal(repo.exists(OUTPUT), false);
});

test('a refused composition stops with its problem codes and writes nothing', (t) => {
	const repo = tree(t, { bad: [{ code: 'missing_key' }] });
	repo.refuses(SCRIPT, /the corpus composition is refused: \[\{"code":"missing_key"\}\]/);
	assert.equal(repo.exists(OUTPUT), false);
});
