#!/usr/bin/env node
// tools/test/test-underscore-names.cjs

/**
 * ==============================================================================
 * MODULE: Underscore Renamer
 * DESCRIPTION:
 * Holds each rule of the program that replaces the hyphens of our names on invented
 * trees: what is a name, what is only a word, and what keeps its hyphen.
 *
 * USAGE: npm run test:underscore-names
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { formerFile, formerName } = require('../lib/text/former-name.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
const { carry } = require('../maintainer/renames/carry-check-record.cjs');
const Checks = require('../maintainer/underscores/underscore-checks.cjs');
const { folderMoves, renameFolders } = require('../maintainer/underscores/folder-names.cjs');
const Rules = require('../maintainer/underscores/hyphen-rules.cjs');
const Scripts = require('../maintainer/underscores/underscore-scripts.cjs');
const {
	createIndex,
	renameIn,
	renamePrefixes
} = require('../maintainer/underscores/name-reader.cjs');

// The invented paths are cut so that no reader of this file takes them for real ones.
const at = (...parts) => parts.join('/');
const TREE = [
	at('src', 'tap-hold', 'engine-core.js'),
	at('src', 'tap-hold', 'plain.js'),
	at('src', 'other', 'user-list.json'),
	at('site', 'user-list.json'),
	at('site', 'page-one.html'),
	at('docs', 'tap-hold.md'),
	at('suites', 'input-keys', 'suite.json'),
	at('.github', 'actions', 'upload-file', 'action.yml'),
	at('kept', 'our-name.txt'),
	'build-one.sh',
	'build-two.sh',
	'test-one-thing.cjs'
];
const SITE = {
	schema: 1,
	roots: { site: 'site' },
	anchors: {},
	public: [{ url: '', from: 'site' }]
};
const KEEP = [
	{ why: 'its address is known', public: true },
	{ why: 'another project names it', path: ['kept/**'] }
];
const whyKept = Rules.createKeeper(KEEP, TREE, SITE);
const moves = Rules.newPaths(TREE, whyKept);

function paths() {
	assert.deepEqual(Object.fromEntries(moves), {
		[TREE[0]]: at('src', 'tap_hold', 'engine_core.js'),
		[TREE[1]]: at('src', 'tap_hold', 'plain.js'),
		[TREE[5]]: at('docs', 'tap_hold.md'),
		[TREE[6]]: at('suites', 'input_keys', 'suite.json'),
		[TREE[7]]: at('.github', 'actions', 'upload_file', 'action.yml'),
		'build-one.sh': 'build_one.sh',
		'build-two.sh': 'build_two.sh',
		'test-one-thing.cjs': 'test_one_thing.cjs'
	});
	assert.equal(whyKept(TREE[4]), 'its address is known');
	assert.equal(
		whyKept(TREE[2]),
		'its address is known',
		'a namesake of a published file follows it'
	);
	assert.equal(whyKept(TREE[8]), 'another project names it');
	assert.throws(
		() => Rules.newPaths(['a-b', 'a_B'], () => null),
		/would both be a_/,
		'two names that differ by case only cannot share a disk'
	);
}

/** The id of a check, in our tools and in the application. */
function checkIds(read) {
	const step = "count(db, 'live-check')";
	assert.equal(read(step), "count(db, 'live_check')");
	assert.equal(
		read(step, undefined, { isShipped: true }),
		step,
		'the id of a check is a word in the application'
	);
}

/** The names Lua patterns escape, and those whose start may be a folder or nothing. */
function rareSpellings(read) {
	const cases = [
		// A Lua pattern escapes each hyphen.
		['path:match("^(.*)/main/build%-one%.sh$")', 'path:match("^(.*)/main/build_one%.sh$")'],
		['find("/tap%-hold/plain%.js$")', 'find("/tap_hold/plain%.js$")'],
		['find("a tap%-hold key")', 'find("a tap%-hold key")'],
		['find("user%-list%.json$")', 'find("user%-list%.json$")'],
		["`a/${b ? 'c/' : ''}build-${kind}.sh`", "`a/${b ? 'c/' : ''}build_${kind}.sh`"],
		["`a/${b ? 'c/' : ''}deploy-${kind}.sh`", "`a/${b ? 'c/' : ''}deploy-${kind}.sh`"],
		// What a replacement matched.
		["replace(/x/, 'build-$&.sh')", "replace(/x/, 'build_$&.sh')"]
	];
	for (const [text, wanted] of cases) assert.equal(read(text), wanted);
}

function references() {
	const index = createIndex(
		TREE,
		moves,
		{ lib: at('src', 'tap-hold') },
		{ idFolders: ['suites'], given: ['live-check'] }
	);
	const read = (text, file = at('src', 'main.js'), how = {}) => renameIn(text, file, index, how);
	const cases = [
		// A full name is a name wherever it stands; so is a folder beside a path.
		['engine-core.js', 'engine_core.js'],
		[at('src', 'tap-hold', 'plain.js'), at('src', 'tap_hold', 'plain.js')],
		["join('src', 'tap-hold')", "join('src', 'tap_hold')"],
		["require('./tap-hold/engine-core')", "require('./tap_hold/engine_core')"],
		["rel('lib', 'engine-core.js')", "rel('lib', 'engine_core.js')"],
		['src\\\\tap-hold\\\\plain.js', 'src\\\\tap_hold\\\\plain.js'],
		['engine-core\\.js', 'engine_core\\.js'],
		// So is the first name after a path id.
		["`${paths.rel('lib')}/engine-core`", "`${paths.rel('lib')}/engine_core`"],
		["join(paths.abs('lib'), 'engine-core')", "join(paths.abs('lib'), 'engine_core')"],
		["paths.rel('lib') + '/engine-core'", "paths.rel('lib') + '/engine_core'"],
		["`${paths.rel('other')}/engine-core`", "`${paths.rel('other')}/engine-core`"],
		['`${route}/engine-core`', '`${route}/engine-core`'],
		// A word is not.
		['a tap-hold key', 'a tap-hold key'],
		["id: 'tap-hold'", "id: 'tap-hold'"],
		['npm run test:tap-hold', 'npm run test:tap-hold'],
		['`test-one-thing` checks', '`test_one_thing` checks'],
		[`'${at('actions', 'build-one.sh')}'`, `'${at('actions', 'build_one.sh')}'`],
		// Nor is a package or an address, though it ends the same way.
		['@scope/tap-hold/plain.js', '@scope/tap-hold/plain.js'],
		[`https://example.org/${TREE[1]}`, `https://example.org/${TREE[1]}`],
		[at('src', 'tap-hold@v4'), at('src', 'tap-hold@v4')],
		["'#tap-hold/plain.js'", "'#tap-hold/plain.js'"],
		['/actions\\/upload-file/', '/actions\\/upload-file/'],
		['`${github}/actions/upload-file/action.yml`', '`${github}/actions/upload_file/action.yml`'],
		[at('.github', 'actions', 'upload-file'), at('.github', 'actions', 'upload_file')],
		// What keeps its hyphen keeps it in the texts.
		['user-list.json', 'user-list.json'],
		['our-name.txt', 'our-name.txt'],
		// A pattern over renamed files.
		['build-*.sh', 'build_*.sh'],
		['`build-${kind}.sh`', '`build_${kind}.sh`'],
		['deploy-*.sh', 'deploy-*.sh'],
		["'build-' + kind + '.sh'", "'build_' + kind + '.sh'"],
		['/^build-.*\\.sh$/', '/^build_.*\\.sh$/'],
		['/^build-.+\\.sh$/', '/^build_.+\\.sh$/'],
		['/build-[a-z-]+\\.sh$/', '/build_[a-z_]+\\.sh$/'],
		['/^build-.*\\.(sh|cjs)$/', '/^build_.*\\.(sh|cjs)$/'],
		['/\\bbuild-[\\w.-]+\\.(?:sh|cjs)\\b/', '/\\bbuild_[\\w.-]+\\.(?:sh|cjs)\\b/'],
		['/\\bbuild-one\\.sh\\b/', '/\\bbuild_one\\.sh\\b/'],
		['.\\\\build-one.sh', '.\\\\build_one.sh'],
		// A link of a page, and the argument of a call that builds a path.
		['[one](main/engine-core.js)', '[one](main/engine_core.js)'],
		["path.join(ROOT, BUILD, 'tap-hold')", "path.join(ROOT, BUILD, 'tap_hold')"],
		["say(ROOT, 'tap-hold')", "say(ROOT, 'tap-hold')"],
		// A folder that names what it holds.
		["feature: 'input-keys'", "feature: 'input_keys'"],
		["'live-check'", "'live_check'"],
		['live-check  its title', 'live_check  its title'],
		['a live-check of ours', 'a live-check of ours']
	];
	rareSpellings(read);
	checkIds(read);
	for (const [text, wanted] of cases) assert.equal(read(text), wanted);
	const prefixes = "[/^(edit-history-|a-b)/, 'bug-csv-', 'x-', 'a-word', 'edit-x.test.cjs']";
	assert.equal(
		renamePrefixes(prefixes),
		"[/^(edit_history_|a_b)/, 'bug_csv_', 'x_', 'a-word', 'edit_x.test.cjs']"
	);
	assert.equal(read("load('tap-hold')", undefined, { isNamer: true }), "load('tap_hold')");
	const told = [];
	read("id: 'tap-hold'", undefined, { tell: (kind, name) => told.push([kind, name]) });
	assert.deepEqual(told, [['quoted', 'tap-hold']]);
	for (const [text] of cases) assert.equal(read(read(text)), read(text), 'a second run is idle');
}

/** What a check reads, carried to the new names with the hash of its script. */
function record() {
	const old = at('src', 'tap-hold');
	const checks = {
		'reads-a': { source: '1', scans: [at(old, 'plain.js'), at(old, '*.js'), '**/engine-core.js'] }
	};
	const hashes = new Map([['reads_a', { before: '1', after: '2' }]]);
	const result = carry({ description: '', known: [], checks }, hashes, moves, TREE);
	assert.deepEqual(result.record.checks, {
		reads_a: {
			source: '2',
			scans: ['**/engine_core.js', at('src', 'tap_hold', '*.js'), at('src', 'tap_hold', 'plain.js')]
		}
	});
}

function scripts() {
	const manifest = JSON.stringify(
		{ scripts: { 'test:key-map': 'x', 'pretest:key-map': 'y', 'draw-key': 'z', 'test:a': 'w' } },
		null,
		'\t'
	);
	const names = Scripts.hyphenScripts(new Map([['package.json', manifest]]));
	assert.deepEqual([...names], ['test:key-map', 'pretest:key-map', 'draw-key']);
	assert.deepEqual(Object.keys(JSON.parse(Scripts.renameKeys(manifest, names)).scripts), [
		'test:key_map',
		'pretest:key_map',
		'draw_key',
		'test:a'
	]);
	const cases = [
		['npm run test:key-map -- --fix-all', 'npm run test:key_map -- --fix-all'],
		['npm run draw-key', 'npm run draw_key'],
		['npm run -s draw-key', 'npm run -s draw_key'],
		['`test:key-${kind}`', '`test:key_${kind}`'],
		['test:*-map', 'test:*_map'],
		['Run test:key-map.', 'Run test:key_map.'],
		['a draw-key tool', 'a draw-key tool'],
		['tool:key-map', 'tool:key-map']
	];
	for (const [text, wanted] of cases) assert.equal(Scripts.renameScripts(text, names), wanted);
	const twins = JSON.stringify({ scripts: { 'a:b-c': '', 'a:b_c': '' } });
	assert.throws(() => Scripts.hyphenScripts(new Map([['p', twins]])), /both the scripts/);
}

function checks() {
	// Cut, or the program would rename the samples of its own test.
	const numbered = ['js', '0042'].join('-');
	const suite = JSON.stringify({ checks: [{ id: numbered }, { id: 'key-map' }] }, null, '\t');
	const named = ['js', 'one', 'check'].join('-');
	const gates = "	'slow-suite': { npm: 'x' },\n	add({ gate: 'other-suite' })";
	const ids = Checks.hyphenIds(new Map([['suite.json', suite]]), gates);
	assert.deepEqual([...ids], [numbered, 'key-map', 'slow-suite', 'other-suite']);
	assert.deepEqual(JSON.parse(Checks.renameSuite(suite, ids)).checks, [
		{ id: 'js_0042' },
		{ id: 'key_map' }
	]);
	const told = [];
	const tell = (kind, name) => told.push(name);
	const text = `a ${numbered}, 'key-map'`;
	assert.equal(Checks.renameIds(text, ids, true), "a js_0042, 'key_map'");
	assert.equal(Checks.renameIds(text, ids, false, tell), "a js_0042, 'key-map'");
	assert.deepEqual(told, ['key-map']);
	const asserted = '/key-map FAILED/';
	assert.equal(Checks.renameIds(asserted, ids, true), '/key_map FAILED/');
	assert.equal(Checks.renameIds(asserted, ids, false), asserted);
	assert.equal(Checks.renameIds(`see ${named}`, new Set([named]), false), 'see js_one_check');
	const longer = `verify-${numbered} ${numbered}1`;
	assert.equal(Checks.renameIds(longer, ids, false), longer);
}

/** A folder name we no longer give, which is also an everyday word. */
function folders() {
	const names = [{ from: 'shared', to: 'common' }];
	const app = at('apps', 'phone');
	const tree = [
		at(app, 'src', 'shared', 'Key.swift'),
		at(app, 'project.yml'),
		at('lib', 'shared.js'),
		at('archive', 'shared', 'old.txt')
	];
	const isKept = (file) => file.startsWith('archive/');
	const found = folderMoves(tree, names, isKept);
	assert.deepEqual([...found.moves], [[tree[0], at(app, 'src', 'common', 'Key.swift')]]);
	assert.deepEqual([...found.folders], [at(app, 'src', 'shared')]);
	assert.throws(
		() => folderMoves([...tree, at(app, 'src', 'common', 'Key.swift')], names, isKept),
		/would replace/
	);
	const known = {
		folders: found.folders,
		moved: [...found.moves.keys()],
		names,
		ids: { phone: app }
	};
	const cases = [
		[tree[0], at('docs', 'a.md'), at(app, 'src', 'common', 'Key.swift')],
		[
			at('{phone}', 'src', 'shared', '*.swift'),
			'a.json',
			at('{phone}', 'src', 'common', '*.swift')
		],
		[at('${ROOT}', 'src', 'shared'), tree[1], at('${ROOT}', 'src', 'common')],
		[`${at('src', 'shared')}/ holds`, at(app, 'README.md'), `${at('src', 'common')}/ holds`],
		['src\\\\shared\\\\Key', tree[1], 'src\\\\common\\\\Key'],
		// A table leaves `src` out, and gives another file of the same name.
		[at('phone', 'shared', 'Key.swift'), 'a.toml', at('phone', 'common', 'Key.swift')],
		[at('tablet', 'shared', 'Key.swift'), 'a.toml', at('tablet', 'shared', 'Key.swift')],
		// The same words elsewhere name another folder, or none.
		[at('src', 'shared', 'layouts'), at('docs', 'a.md'), at('src', 'shared', 'layouts')],
		[tree[2], tree[1], tree[2]],
		[tree[3], tree[1], tree[3]],
		["runtime = 'shared'", tree[1], "runtime = 'shared'"]
	];
	for (const [text, file, wanted] of cases) {
		assert.equal(renameFolders(text, file, known), wanted);
		assert.equal(renameFolders(wanted, file, known), wanted, 'a second run is idle');
	}
}

/** The program plans on this very tree: a module it needs may have moved. */
function program() {
	const script = path.join(__dirname, '..', 'maintainer', 'underscores', 'underscore-names.cjs');
	const run = spawnSync(process.execPath, [script, '--step=folders'], { encoding: 'utf8' });
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /^folders: \d+ paths to move, \d+ files to rewrite\.$/m);
}

function olderTree() {
	const old = ['key-map', 'plain', 'both_ways', 'both-ways'];
	assert.equal(formerName('key_map', old), 'key-map');
	assert.equal(formerName('key-map', old), 'key-map');
	assert.equal(formerName('both_ways', old), 'both_ways', 'the name itself comes first');
	assert.equal(formerName('new_one', old), 'new_one');
	assert.equal(formerName('key_map', { 'key-map': 1 }), 'key-map');
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'underscores_'));
	try {
		for (const file of [at('a-b', 'c-d.js'), 'e_f.js']) {
			fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
			fs.writeFileSync(path.join(root, file), '');
		}
		for (const args of [
			['init', '--quiet'],
			['add', '--all']
		]) {
			const run = spawnSync('git', args, { cwd: root, encoding: 'utf8', env: isolatedGitEnv() });
			assert.equal(run.status, 0, run.stderr);
		}
		const seen = (file) => path.relative(root, formerFile(root, file)).replaceAll('\\', '/');
		assert.equal(seen(at('a_b', 'c_d.js')), at('a-b', 'c-d.js'));
		assert.equal(seen('e_f.js'), 'e_f.js');
		assert.equal(seen('new_g.js'), 'new_g.js');
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

paths();
references();
scripts();
checks();
folders();
program();
olderTree();
record();
console.log('✅ The hyphens of our names become underscores; words, addresses and packages stay.');
