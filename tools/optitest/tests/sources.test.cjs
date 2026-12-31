// tests/sources.test.cjs

/**
 * ==============================================================================
 * MODULE: Sources And Planner Tests
 * DESCRIPTION:
 * Holds which files are the sources of a check, what they say no record can, and which
 * change runs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { createPlanner } = require('../src/planner.cjs');
const { sourceHash } = require('../src/selection.cjs');
const { createSources, scriptsOf } = require('../src/sources.cjs');
const { codeOf, readsUnseen } = require('../src/unseen.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

/** A folder with these files, and what reads the sources of its checks. */
function planted(t, files) {
	const root = temporaryFolder(t, 'sources');
	for (const [name, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
		fs.writeFileSync(path.join(root, name), text);
	}
	const sourcesOf = createSources(root, Object.keys(files));
	const named = (...args) =>
		sourcesOf({ id: args.join(' '), args }).map(({ file, depth }) => [file, depth]);
	return { root, sourcesOf, named };
}

test('the sources are the scripts of the command and the modules they load, one level down', (t) => {
	const { named, root, sourcesOf } = planted(t, {
		'a.cjs':
			"require('./lib/b.cjs'); require('./lib/c'); require('node:fs'); require('./gone.cjs');",
		'lib/b.cjs': "require('./deep.cjs'); require('../a.cjs');",
		'lib/c.js': '',
		'lib/deep.cjs': '',
		'm.mjs': "import x from './lib/c.js';\nimport './lib/deep.cjs';",
		'notes.txt': "require('./lib/b.cjs')"
	});
	assert.deepEqual(named('--flag', './a.cjs', 'notes.txt', 'lost.cjs'), [
		['a.cjs', 0],
		['lib/b.cjs', 1],
		['lib/c.js', 1]
	]);
	assert.deepEqual(named('a.cjs', 'lib/b.cjs', 'a.cjs'), [
		['a.cjs', 0],
		['lib/b.cjs', 0],
		['lib/c.js', 1],
		['lib/deep.cjs', 1]
	]);
	assert.deepEqual(named('m.mjs'), [
		['m.mjs', 0],
		['lib/c.js', 1],
		['lib/deep.cjs', 1]
	]);
	const check = { id: 'once', args: ['a.cjs'] };
	const first = sourcesOf(check);
	fs.rmSync(path.join(root, 'a.cjs'));
	assert.equal(sourcesOf(check), first);
});

test('a pattern names every file it matches, so that an edited test is a source', (t) => {
	const { named } = planted(t, {
		'tests/a.test.cjs': '',
		'tests/b.test.cjs': '',
		'tests/x/c.test.cjs': '',
		'tests/a.cjs': '',
		'tests/aXtest.cjs': ''
	});
	const files = (pattern) => named(pattern).map(([file]) => file);
	assert.deepEqual(files('tests/*.test.cjs'), ['tests/a.test.cjs', 'tests/b.test.cjs']);
	assert.deepEqual(files('tests/**/*.test.cjs'), [
		'tests/a.test.cjs',
		'tests/b.test.cjs',
		'tests/x/c.test.cjs'
	]);
	assert.deepEqual(files('tests/?.cjs'), ['tests/a.cjs']);
});

test('an npm script names the scripts of its command', (t) => {
	const { sourcesOf } = planted(t, {
		'package.json': JSON.stringify({ scripts: { units: "node --test 'tests/*.test.cjs' b.cjs" } }),
		'tests/a.test.cjs': '',
		'b.cjs': ''
	});
	const files = (id, args, cmd = 'npm') => sourcesOf({ id, cmd, args }).map(({ file }) => file);
	assert.deepEqual(files('one', ['run', '--silent', 'units']), ['tests/a.test.cjs', 'b.cjs']);
	assert.deepEqual(files('lost', ['run', 'gone']), []);
	assert.deepEqual(files('other', ['test', 'b.cjs']), ['b.cjs']);
	assert.deepEqual(files('node', ['run', 'units', 'b.cjs'], 'node'), ['b.cjs']);
	const repository = { filesUnder: () => ['a.cjs'], scripts: () => ({}) };
	const named = (...args) => scriptsOf({ cmd: 'node', args }, repository);
	assert.deepEqual(named('lost.cjs', '*.cjs'), ['lost.cjs', 'a.cjs'], 'a lost file is still named');
	const asked = [];
	const filesUnder = (folder) => (asked.push(folder), []);
	for (const pattern of ['a/b/x*.cjs', 'a/**/*.cjs', '*.cjs', 'a/b.cjs'])
		scriptsOf({ cmd: 'node', args: [pattern] }, { ...repository, filesUnder });
	assert.deepEqual(asked, ['a/b', 'a', '.'], 'only the folder of the pattern is listed');
	const bare = planted(t, {});
	assert.deepEqual(bare.sourcesOf({ id: 'one', cmd: 'npm', args: ['run', 'units'] }), []);
});

test('a source that asks for commits or copies the tree reads what no record says', () => {
	assert.equal(codeOf('// git log\nread()\n * git log\n/* git log'), '\nread()\n\n');
	const beyond = [
		"git(['log', '-1'])",
		"git('merge-base', 'a', 'b')",
		"run('git', ['rev-list', '--count'])",
		'git log --oneline',
		'refs/remotes/origin/dev',
		"execFileSync('git', ['show', 'HEAD:a'])",
		'git archive HEAD',
		"spawnSync('cp', ['-r', 'a', 'b'])",
		'cp -r a b'
	];
	for (const source of beyond) assert.equal(readsUnseen(source), true, source);
	for (const source of ["read('a.txt')", '// git log --oneline', ' * cp -r a b', "say('a log')"])
		assert.equal(readsUnseen(source), false, source);
});

test('a change runs what reads it, runs it, names it or has a rule for it', (t) => {
	const { root, sourcesOf } = planted(t, {
		'reads.cjs': "require('./lib.cjs')",
		'lib.cjs': '',
		'names.cjs': "exists('data/named.txt')",
		'ruled.cjs': '',
		'old.cjs': ''
	});
	const check = (id, more) => ({ id, group: null, always: false, args: [`${id}.cjs`], ...more });
	const checks = [
		check('reads'),
		check('names'),
		check('ruled', { group: 'looks' }),
		check('old'),
		check('ever', { always: true })
	];
	const entry = (id, scans) => [id, { source: sourceHash(sourcesOf(check(id))), scans }];
	const record = {
		known: ['data/*.txt'],
		checks: Object.fromEntries([
			entry('reads', ['data/read.txt']),
			entry('names', []),
			entry('ruled', [])
		])
	};
	const configuration = {
		checks,
		rules: [
			{ files: /[.]css$/, run: ['looks'], why: 'the look changed' },
			{ files: /[.]md$/, run: ['old'], why: 'the notes changed' }
		],
		isEverywhere: (file) => file === 'lock'
	};
	const { plan, selects } = createPlanner(configuration, record, { root, sourcesOf });
	const planned = (...files) => {
		const { selected, unjudged } = plan(files);
		return [Object.fromEntries(selected), unjudged];
	};
	const ever = 'runs for every change';
	assert.deepEqual(planned('data/read.txt'), [{ reads: 'reads a changed file', ever }, ['old']]);
	assert.deepEqual(planned('lib.cjs'), [{ reads: 'runs lib.cjs', ever }, ['old']]);
	assert.deepEqual(planned('data/named.txt'), [{ names: 'names data/named.txt', ever }, ['old']]);
	assert.deepEqual(planned('a.css', 'b.md'), [
		{ ruled: 'the look changed', old: 'the notes changed', ever },
		[]
	]);
	assert.deepEqual(planned(), [{ ever }, []], 'no change asks nothing of the record');
	const [everyone, none] = planned('lock');
	assert.deepEqual([Object.keys(everyone), none], [['reads', 'names', 'ruled', 'old', 'ever'], []]);
	assert.equal(everyone.old, 'every check depends on lock');
	const chosen = (file) => checks.filter((one) => selects(one, file)).map(({ id }) => id);
	assert.deepEqual(chosen('data/read.txt'), ['reads', 'ever']);
	assert.deepEqual(chosen('a.css'), ['ruled', 'ever']);
	assert.equal(chosen('lock').length, checks.length);
});
