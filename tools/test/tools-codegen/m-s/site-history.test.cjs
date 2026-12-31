// tools/test/tools-codegen/m-s/site-history.test.cjs

/**
 * ==============================================================================
 * MODULE: Site History Generator Behaviour
 * DESCRIPTION:
 * Release listing and last-change dates of codegen-site-history.cjs, on fixture Git repositories with fixed dates.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { sandbox } = require('../helpers/script-tree-icons.cjs');
const { isolatedGitEnv } = require('../../lib/isolated-git-env.cjs');
const history = require('../../../codegen/site/codegen-site-history.cjs');

// =================================
// =================================
// ======= 1/ Fixtures =============
// =================================
// =================================

/** A throwaway repository whose commits carry the given dates. */
function repository(t, root) {
	if (!root) {
		root = fs.mkdtempSync(path.join(os.tmpdir(), 'g8-history-'));
		t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	}
	const git = (args, date) =>
		execFileSync('git', args, {
			cwd: root,
			encoding: 'utf8',
			env: {
				...isolatedGitEnv(process.env),
				GIT_AUTHOR_NAME: 'a',
				GIT_AUTHOR_EMAIL: 'a@example.invalid',
				GIT_COMMITTER_NAME: 'a',
				GIT_COMMITTER_EMAIL: 'a@example.invalid',
				GIT_CONFIG_GLOBAL: os.devNull,
				GIT_CONFIG_NOSYSTEM: '1',
				...(date ? { GIT_AUTHOR_DATE: date, GIT_COMMITTER_DATE: date } : {})
			}
		}).trim();
	git(['init', '-q', '-b', 'main']);
	const write = (rel, content) => {
		fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
		fs.writeFileSync(path.join(root, rel), content);
	};
	const commit = (date, files) => {
		for (const [rel, content] of Object.entries(files)) write(rel, content);
		git(['add', '-A']);
		git(['commit', '-q', '--allow-empty', '-m', 'c'], date);
	};
	return { root, git, write, commit };
}

/** Clones the last commit of a repository only, as a CI checkout does. */
function shallowClone(t, origin) {
	const clone = fs.mkdtempSync(path.join(os.tmpdir(), 'site-history-shallow-'));
	t.after(() => fs.rmSync(clone, { recursive: true, force: true }));
	origin.git(['clone', '-q', '--depth', '1', `file://${origin.root}`, clone]);
	return clone;
}

// =================================
// =================================
// ======= 2/ Releases =============
// =================================
// =================================

test('stable releases are sorted by number with their prereleases, in Paris time', (t) => {
	const repo = repository(t);
	repo.commit('2026-01-10T12:00:00Z', { 'a.txt': '1' });
	repo.git(['tag', 'v1.2.0']);
	repo.git(['tag', 'v1.10.0']);
	repo.git(['tag', 'v1.10.0-rc.1']);
	repo.git(['tag', 'v1.10.0-beta_2']);
	repo.git(['tag', 'v1.2.10']);
	repo.git(['tag', 'v10.0.0']);
	repo.git(['tag', 'v3.0.0-rc1']);
	repo.git(['tag', 'nightly']);
	repo.git(['tag', 'x1.0.0']);
	repo.git(['tag', 'v1.0']);
	repo.git(['tag', '-a', 'v9.0.0', '-m', 'r'], '2026-07-10T12:00:00Z');
	const rows = history.releases(repo.root);
	assert.deepEqual(
		rows.map((row) => [row.version, row.prereleases]),
		[
			['10.0.0', 0],
			['9.0.0', 0],
			['1.10.0', 2],
			['1.2.10', 0],
			['1.2.0', 0]
		]
	);
	assert.deepEqual(rows[4], {
		version: '1.2.0',
		tag: 'v1.2.0',
		date: '2026-01-10T13:00:00+01:00',
		prereleases: 0
	});
	assert.equal(rows[1].date, '2026-07-10T14:00:00+02:00', 'an annotated tag dates itself');
});

test('only whole release tags count, whatever the width of their numbers', (t) => {
	const repo = repository(t);
	repo.commit('2026-01-10T12:00:00Z', { 'a.txt': '1' });
	for (const tag of [
		'v10.0.12',
		'v10.0.12-rc.1',
		'dev10.0.12',
		'dev10.0.12-rc',
		'v10.0.12-rc.2/draft',
		'v2.0.0',
		'v2.0.0-rc'
	])
		repo.git(['tag', tag]);
	assert.deepEqual(
		history.releases(repo.root).map((row) => [row.version, row.prereleases]),
		[
			['10.0.12', 1],
			['2.0.0', 1]
		]
	);
});

test('a clone with no tag has no release', (t) => {
	const repo = repository(t);
	repo.commit('2026-01-10T12:00:00Z', { 'a.txt': '1' });
	assert.deepEqual(history.releases(repo.root), []);
});

// ===================================
// ===================================
// ======= 3/ Whole history ==========
// ===================================
// ===================================

test('the history dates each path from its last commit', (t) => {
	const repo = repository(t);
	repo.commit('2026-01-05T12:00:00Z', { 'mod/a.txt': 'first phrase\n' + 'line\n'.repeat(20) });
	repo.git(['tag', 'v2.1.1']);
	repo.commit('2026-02-05T12:00:00Z', { 'other.txt': 'x' });
	repo.git(['tag', 'v2.1.0']);
	repo.git(['tag', 'v2.10.0']);
	repo.git(['mv', 'mod/a.txt', 'mod/b.txt']);
	repo.commit('2026-03-05T12:00:00Z', {});
	fs.appendFileSync(path.join(repo.root, 'mod/b.txt'), 'second phrase\n');
	repo.commit('2026-04-05T12:00:00Z', {});
	repo.commit('2026-05-05T12:00:00Z', { 'last.txt': 'x' });
	const head = repo.git(['rev-parse', 'HEAD']);
	const built = history.buildHistory({ root: repo.root, paths: ['other.txt', 'mod', 'absent'] });

	assert.equal(built.schema_version, 1);
	assert.equal(built.generator, `${repoPath('{tools.codegen}')}/site/codegen-site-history.cjs`);
	assert.equal(built.time_zone, 'Europe/Paris');
	assert.equal(built.complete, true);
	assert.deepEqual(built.problems, []);
	assert.deepEqual(built.head, { commit: head, date: '2026-05-05T14:00:00+02:00' });
	assert.deepEqual(Object.entries(built.last_updated), [
		['absent', null],
		['mod', '2026-04-05T14:00:00+02:00'],
		['other.txt', '2026-02-05T13:00:00+01:00']
	]);
	assert.equal(built.posts, undefined, 'no text of the site has a date');
});

test('every problem of an incomplete clone is named', (t) => {
	const origin = repository(t);
	origin.commit('2026-01-05T12:00:00Z', { 'a.txt': '1' });
	origin.commit('2026-01-06T12:00:00Z', { 'a.txt': '2' });
	const clone = shallowClone(t, origin);
	assert.throws(
		() => history.buildHistory({ root: clone, paths: [] }),
		/graft date; no stable release tag/
	);
});

test('a tagless clone is refused unless an incomplete history is asked for', (t) => {
	const repo = repository(t);
	repo.commit('2026-01-05T12:00:00Z', { 'a.txt': '1' });
	assert.throws(
		() => history.buildHistory({ root: repo.root, paths: ['a.txt'] }),
		/no stable release tag \(vX\.Y\.Z\) in this clone\. Fetch .*--allow-incomplete/
	);
	const built = history.buildHistory({ root: repo.root, paths: ['a.txt'], allowIncomplete: true });
	assert.equal(built.complete, false);
	assert.deepEqual(built.problems, ['no stable release tag (vX.Y.Z) in this clone']);
	assert.deepEqual(built.last_updated, {});
	assert.equal(built.head.date, '2026-01-05T13:00:00+01:00');
});

test('a shallow clone is refused: its dates would be the graft date', (t) => {
	const origin = repository(t);
	origin.commit('2026-01-05T12:00:00Z', { 'a.txt': '1' });
	origin.commit('2026-01-06T12:00:00Z', { 'a.txt': '2' });
	origin.git(['tag', 'v1.0.0']);
	const clone = shallowClone(t, origin);
	assert.throws(
		() => history.buildHistory({ root: clone, paths: [] }),
		/^Error: shallow clone: last-updated dates would be the graft date\. Fetch/
	);
	const built = history.buildHistory({ root: clone, paths: ['a.txt'], allowIncomplete: true });
	assert.equal(built.complete, false);
	assert.deepEqual(built.last_updated, {});
});

// =================================
// =================================
// ======= 4/ Command line =========
// =================================
// =================================

test('a run writes the ignored history file for the modules and sources', (t) => {
	const script = `${repoPath('{tools.codegen}')}/site/codegen-site-history.cjs`;
	const box = sandbox(
		(cleanup) => t.after(cleanup),
		[
			script,
			`${repoPath('{tools.lib}')}/modules/modules.cjs`,
			`${repoPath('{tools.lib}')}/host/git-paths.cjs`,
			`${repoPath('{tools.test}')}/lib/isolated-git-env.cjs`,
			'manifest/module.schema.json'
		]
	);
	const repo = repository(t, box.root);
	repo.write('.gitignore', 'node_modules/\n');
	const platforms = { windows: true, macos: true, linux: true, web: true };
	repo.write(
		'apps/demo/module.json',
		JSON.stringify({
			schema: 1,
			name: 'demo',
			kind: 'app',
			description: 'A module of the fixture repository.',
			entry: path.posix.join('src', 'index.js'),
			test: 'node --test',
			platforms
		})
	);
	repo.write('apps/demo/src/index.js', '');
	repo.write('apps/demo/README.md', 'demo');
	repo.write('apps/demo/package.json', '{"name":"@ergopti/demo"}');
	repo.commit('2026-01-05T12:00:00Z', {});
	const output = `${repoPath('{site}')}/content/data/_history/site_history.json`;

	const refused = box.run(script);
	assert.notEqual(refused.status, 0);
	assert.equal(box.exists(output), false);

	const incomplete = box.run(script, ['--allow-incomplete']);
	assert.equal(incomplete.status, 0, incomplete.stderr);
	assert.match(incomplete.stderr, /\[WARNING\] .*site_history\.json incomplete: no stable/);
	assert.equal(JSON.parse(box.read(output)).complete, false);

	repo.git(['tag', 'v1.0.0']);
	const complete = box.run(script);
	assert.equal(complete.status, 0, complete.stderr);
	assert.equal(complete.stderr, '');
	assert.match(box.read(output), /^\{\n\t"schema_version": 1,[\s\S]*\}\n$/);
	const tracked = Object.keys(JSON.parse(box.read(output)).last_updated);
	for (const source of [
		'apps/demo',
		`${repoPath('{ergoptia}')}/competitors.json`,
		`${repoPath('{site}')}/content/legal/en/notice.md`,
		`${repoPath('{site}')}/content/legal/fr/privacy.md`,
		`${repoPath('{site}')}/content/legal/fr/licences.md`,
		`${repoPath('{site}')}/content/data/catalog`,
		repoPath('{layouts.registry}'),
		repoPath('{ergoptia.hotstrings_catalogue}')
	])
		assert.ok(tracked.includes(source), source);
	assert.deepEqual(tracked, [...tracked].sort());
});
