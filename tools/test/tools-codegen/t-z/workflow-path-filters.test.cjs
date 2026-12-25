// tools/test/tools-codegen/t-z/workflow-path-filters.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Path Filters Codegen Tests
 * DESCRIPTION:
 * Calls codegen-workflow-path-filters.cjs's rewriter on fixture workflows and
 * runs a copy of it on a fixture specification.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { makeTree, REPO } = require('../helpers/script-tree-site.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/repository/codegen-workflow-path-filters.cjs`;
const { rewrite, outputs } = require(path.join(REPO, SCRIPT));

// ============================
// ============================
// ======= 1/ Rewriting =======
// ============================
// ============================

const BEGIN = (name) => `# BEGIN GENERATED path filter: ${name}`;
const END = (name) => `# END GENERATED path filter: ${name}`;
const FILTERS = { app: ['{ergoptia.windows}/**', 'package.json'], docs: ['{docs}/**'] };

const workflow = (app, docs) =>
	[
		'on:',
		'  push:',
		'    paths:',
		`      ${BEGIN('app')}  `,
		...app.map((l) => `      ${l}`),
		`      ${END('app')}`,
		'  pull_request:',
		'    paths:',
		`\t${BEGIN('app')}`,
		...app.map((l) => `\t${l}`),
		`        ${END('app')}`,
		'    other:',
		BEGIN('docs'),
		...docs,
		END('docs'),
		'jobs: {}',
		''
	].join('\n');

const EXPANDED_APP = [`- '${repoPath('{ergoptia.windows}')}/**'`, "- 'package.json'"];
const EXPANDED_DOCS = [`- '${repoPath('{docs}')}/**'`];

test('every marked block is replaced by the expanded templates at its indent', () => {
	const after = rewrite(workflow(['- old', '- older'], []), FILTERS, 'ci.yml');
	assert.equal(after, workflow(EXPANDED_APP, EXPANDED_DOCS));
	assert.equal(rewrite(after, FILTERS, 'ci.yml'), after);
});

test('a broken workflow is refused with the file and filter', async (t) => {
	const good = workflow([], []);
	const cases = [
		['unknown filter', good, { app: [] }, /^Error: ci\.yml: unknown path filter "docs"\.$/],
		[
			'inherited name',
			`${BEGIN('toString')}\n${END('toString')}`,
			{},
			/unknown path filter "toString"/
		],
		[
			'no END',
			good.replace(END('docs'), END('dogs')),
			FILTERS,
			/ci\.yml: path filter "docs" has no END marker\./
		],
		['END only before BEGIN', `${END('docs')}\n${BEGIN('docs')}`, FILTERS, /has no END marker/],
		[
			'unmarked filter',
			good,
			{ ...FILTERS, extra: [] },
			/ci\.yml: path filter "extra" has no marked block\./
		]
	];
	for (const [name, text, filters, pattern] of cases)
		await t.test(name, () => assert.throws(() => rewrite(text, filters, 'ci.yml'), pattern));
});

test('a marker with trailing words is not a marker', () => {
	const text = `${BEGIN('docs')} later\n${BEGIN('docs')}\n${END('docs')}`;
	assert.equal(
		rewrite(text, { docs: ['a'] }, 'ci.yml'),
		`${BEGIN('docs')} later\n${BEGIN('docs')}\n- 'a'\n${END('docs')}`
	);
});

test('outputs() names the workflows of the specification, comments apart', () => {
	assert.deepEqual(outputs({ _comment: 'x', 'a.yml': {}, 'b.yml': {} }), [
		`${repoPath('{github.workflows}')}/a.yml`,
		`${repoPath('{github.workflows}')}/b.yml`
	]);
});

// ==========================
// ==========================
// ======= 2/ Command =======
// ==========================
// ==========================

test('the command rewrites the stale workflows of the specification only', (t) => {
	const current = workflow(EXPANDED_APP, EXPANDED_DOCS);
	const repo = makeTree(t, [SCRIPT, `${repoPath('{tools.lib}')}/repo-paths.cjs`], {
		[`${repoPath('{tools.ci}')}/scope/workflow-path-filters.json`]: {
			_comment: 'x',
			'stale.yml': FILTERS,
			'current.yml': FILTERS
		},
		[`${repoPath('{github.workflows}')}/stale.yml`]: workflow(['- old'], []),
		[`${repoPath('{github.workflows}')}/current.yml`]: current
	});
	const past = new Date(2000, 0, 1);
	fs.utimesSync(repo.at(`${repoPath('{github.workflows}')}/current.yml`), past, past);
	const result = repo.ok(SCRIPT);
	assert.equal(result.stdout, `wrote ${repoPath('{github.workflows}')}/stale.yml\n`);
	assert.equal(repo.read(`${repoPath('{github.workflows}')}/stale.yml`), current);
	assert.equal(
		fs.statSync(repo.at(`${repoPath('{github.workflows}')}/current.yml`)).mtime.getFullYear(),
		2000
	);
	// Without an argument, outputs() reads the committed specification.
	assert.deepEqual(require(repo.at(SCRIPT)).outputs(), [
		`${repoPath('{github.workflows}')}/stale.yml`,
		`${repoPath('{github.workflows}')}/current.yml`
	]);
});
