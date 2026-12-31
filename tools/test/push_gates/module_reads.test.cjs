// tools/test/push_gates/module_reads.test.cjs

/**
 * ==============================================================================
 * MODULE: Files A Recorded Check Reads Since This Branch Units
 * DESCRIPTION:
 * Holds what a record leaves out once a branch adds modules and files. Git and the
 * files are doubles, so that no commit of this repository changes an answer.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const { test } = require('node:test');

// Before the module is loaded: it keeps the function it starts Git with.
let outputs = {};
const asked = [];
childProcess.spawnSync = (command, args, options) => {
	asked.push([command, options]);
	const answer = outputs[args.join(' ')];
	if (answer instanceof Error) return { error: answer };
	return answer === undefined ? { status: 128, stdout: 'noise' } : { status: 0, stdout: answer };
};
const Modules = require('../lib/module-reads.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');
const { plantedCheckout } = require('./helpers/planted_checkout.cjs');

const list = (...names) => names.map((name) => `${name}\0`).join('');

test('the modules of a script are the ones it loads as it starts, from its folder', () => {
	const source = [
		"const a = require('./a.cjs');",
		"let { b } = require( '../b.cjs' );",
		"var c = require('./deep/c.js').x;",
		"const d = require('node:fs');",
		"const e = require('#paths');",
		"\tconst f = require('./late.cjs');",
		"// const g = require('./said.cjs');",
		'const h = 1;'
	].join('\n');
	assert.deepEqual(Modules.modulesOf('lib/x/y.cjs', source), [
		'lib/x/a.cjs',
		'lib/b.cjs',
		'lib/x/deep/c.js'
	]);
});

const loads = (...names) =>
	names.map((name, at) => `const m${at} = require('./${name}');`).join('\n');

test('a script of the branch is asked for the modules it did not load on dev', (t) => {
	outputs = {
		'merge-base --all HEAD origin/dev': 'fork\n',
		'diff --name-only -z fork': list('t/old.cjs', 't/new.js', 't/gone.cjs', 't/doc.md'),
		'show fork:t/old.cjs': loads('kept.cjs')
	};
	plantedCheckout(t, {
		't/old.cjs': loads('kept.cjs', 'added.cjs'),
		't/new.js': loads('first.cjs'),
		't/doc.md': loads('never.cjs')
	});
	const added = Modules.createAddedModules();
	assert.deepEqual(added('t/old.cjs'), ['t/added.cjs']);
	assert.deepEqual(added('t/new.js'), ['t/first.cjs']);
	for (const file of ['t/gone.cjs', 't/doc.md', 't/untouched.cjs'])
		assert.deepEqual(added(file), [], file);
	const [command, options] = asked[0];
	assert.equal(command, 'git');
	assert.deepEqual(options, { cwd: REPO_ROOT, encoding: 'utf8', maxBuffer: Infinity });
});

test('without origin/dev the branch is what is not committed', (t) => {
	outputs = { 'diff --name-only -z HEAD': list('t/a.cjs') };
	plantedCheckout(t, { 't/a.cjs': loads('b.cjs') });
	assert.deepEqual(Modules.createAddedModules()('t/a.cjs'), ['t/b.cjs']);
	outputs = { 'merge-base --all HEAD origin/dev': new Error('no git') };
	assert.throws(() => Modules.createAddedModules(), { message: 'no git' });
});

test('the added files stand beside those of their kind already there', () => {
	outputs = {
		'merge-base --all HEAD origin/dev': 'fork\n',
		'diff --name-only --no-renames --diff-filter=A -z fork': list('a/new.lua', 'b/first.lua'),
		'ls-files --others --exclude-standard -z': list('a/draft.toml'),
		'ls-files -z': list('a/one.lua', 'a/two.lua', 'a/new.lua', 'a/x.toml', 'c/one.lua')
	};
	assert.deepEqual(
		[...Modules.addedBeside()],
		[
			['a/new.lua', ['a/one.lua', 'a/two.lua']],
			['b/first.lua', []],
			['a/draft.toml', ['a/x.toml']]
		]
	);
});

test('what any of several bases holds is not new', (t) => {
	outputs = {
		'merge-base --all HEAD origin/dev': 'one\ntwo\n',
		'diff --name-only -z one': list('t/ours.cjs', 't/theirs.cjs'),
		'diff --name-only -z two': list('t/ours.cjs'),
		'show one:t/ours.cjs': loads('kept.cjs'),
		'show two:t/ours.cjs': loads('taken.cjs'),
		'diff --name-only --no-renames --diff-filter=A -z one': list('a/ours.lua', 'a/theirs.lua'),
		'diff --name-only --no-renames --diff-filter=A -z two': list('a/ours.lua'),
		'ls-files -z': list('a/ours.lua', 'a/theirs.lua')
	};
	plantedCheckout(t, {
		't/ours.cjs': loads('kept.cjs', 'taken.cjs', 'added.cjs'),
		't/theirs.cjs': loads('other.cjs')
	});
	const added = Modules.createAddedModules();
	assert.deepEqual(added('t/ours.cjs'), ['t/added.cjs']);
	assert.deepEqual(added('t/theirs.cjs'), [], 'one base had it so already');
	assert.deepEqual([...Modules.addedBeside()], [['a/ours.lua', ['a/theirs.lua']]]);
});

const graph = (edges) => (file) => edges[file] ?? [];

test('a module loaded by a script of the entry is missing unless held or named', () => {
	const edges = {
		't/a.cjs': ['t/b.cjs', 't/held.cjs', 't/named.cjs'],
		't/b.cjs': ['t/c.cjs'],
		't/c.cjs': ['t/a.cjs'],
		't/x.lua': ['t/never.cjs']
	};
	const missing = (scans, sources = []) =>
		Modules.unrecordedModules({ scans }, sources, graph(edges));
	const held = ['t/a.cjs', 't/held.cjs'];
	assert.deepEqual(missing(held, [{ source: 'uses x/named here' }]), ['t/b.cjs', 't/c.cjs']);
	assert.deepEqual(missing(held), ['t/b.cjs', 't/named.cjs', 't/c.cjs']);
	assert.deepEqual(missing(['t/x.lua']), [], 'a file that is no script loads nothing');
	assert.deepEqual(missing(['t/*.cjs']), [], 'a folder holds them all');
	assert.deepEqual(missing(['**/a.cjs']), []);
});

test('an added file is missing when half of those beside it are held', () => {
	const beside = new Map([
		['a/new.lua', ['a/1.lua', 'a/2.lua', 'a/3.lua', 'a/4.lua']],
		['b/new.lua', []],
		['c/new.lua', ['c/1.lua', 'c/2.lua', 'c/3.lua']]
	]);
	const missing = (...scans) => Modules.unrecordedNeighbours({ scans }, beside);
	assert.deepEqual(missing('a/1.lua', 'a/2.lua'), ['a/new.lua']);
	assert.deepEqual(missing('a/1.lua'), []);
	assert.deepEqual(missing('a/1.lua', 'a/2.lua', 'a/new.lua'), []);
	assert.deepEqual(missing('a/*.lua'), []);
	assert.deepEqual(missing('c/1.lua'), [], 'one of three');
	assert.deepEqual(missing(), []);
});

test('what is missing brings what it loads and stands beside, each once', () => {
	const branch = {
		addedModules: graph({ 'a/new.cjs': ['lib/b.cjs'], 't/a.cjs': ['lib/b.cjs'] }),
		beside: new Map([
			['a/new.cjs', ['a/1.cjs']],
			['lib/near.cjs', ['lib/b.cjs']]
		])
	};
	assert.deepEqual(Modules.unrecorded({ scans: ['a/1.cjs', 't/a.cjs'] }, [], branch), [
		'lib/b.cjs',
		'a/new.cjs',
		'lib/near.cjs'
	]);
	assert.deepEqual(Modules.unrecorded({ scans: [] }, [], branch), []);
});
