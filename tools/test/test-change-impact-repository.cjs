// tools/test/test-change-impact-repository.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Repository Reading Tests
 * DESCRIPTION:
 * The planner reads the checkout to know which tools each lane and the site
 * chain run, which lane sources quote a changed file and what changed since a
 * commit. These plant a small checkout and point the planner at it, so that each
 * answer is compared with the files written here.
 *
 * ROOT CAUSE ENCODED:
 * Read only on the real tree, a closure that lost a file, or a search that
 * found nothing, looked like any other answer and passed every test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const planted = require('./fixtures/planted-checkout.cjs');

const {
	APP,
	LANES,
	SCRIPTS,
	WEB,
	commit,
	plantCheckout,
	planner,
	remove,
	root,
	tool,
	workflow,
	write
} = planted;
const { rel } = repoPaths;

const sorted = (set) => [...set].sort();

function closures(Impact) {
	const closure = Impact.laneToolClosure();
	const common = [tool('build/by-shared.cjs')];
	// A check of Common a lane runs keeps what it requires; one only commented out is not run.
	assert.deepEqual(
		sorted(closure.windows),
		sorted([
			...common,
			tool('build/win.cjs'),
			tool('test/check.cjs'),
			tool('build/before-mac.cjs'),
			tool('test/browser/common.cjs')
		])
	);
	// A check of Common named by a lane's source runs only where its workflow runs it.
	assert.deepEqual(
		sorted(closure.macos),
		sorted([
			...common,
			tool('build/anchored.cjs'),
			tool('build/before-mac.cjs'),
			tool('build/by-mac-script.cjs')
		])
	);
	assert.deepEqual(
		sorted(closure.linux),
		sorted([
			...common,
			tool('build/action.cjs'),
			tool('codegen/linux.cjs'),
			tool('codegen/dep.cjs'),
			tool('codegen/named.sh'),
			tool('codegen/from-shell.cjs'),
			tool('codegen/table.json'),
			tool('lint/linted.cjs')
		])
	);
	assert.deepEqual(sorted(Impact.siteToolClosure()), [
		tool('build/by-site-script.cjs'),
		tool('build/by-vite.cjs'),
		tool('build/by-web.cjs')
	]);
}

/** A folder with nothing to find, and a checkout Git cannot read. */
function searches(Impact) {
	assert.deepEqual(Impact.quotedReadPort([])('a', 'linux'), false);
	const file = 'notes/guide/page.json';
	write(`${APP}/linux/feature/reads.lua`, `load("${file}")\n`);
	write(`${APP}/common/feature/reads.lua`, `load("notes/shared-only")\n`);
	write(`${APP}/macos/feature/reads.md`, `'notes/markdown'\n`);
	write(`${rel('packages')}/a/index.js`, `read('notes/from-package');\n`);
	write(workflow('ci-windows.yml'), `run: cat 'notes/from-workflow'\n`);
	const table = `${APP}/linux/feature/table.lua`;
	write(table, `-- AUTO-GENERATED from manifest/paths.json\nx = 'notes/generated'\n`);
	write(`${APP}/linux/feature/by-id.lua`, `dir('docs.memory')\n`);
	commit('quotes');
	const files = [
		file,
		'notes/shared-only/a',
		'notes/markdown',
		'notes/from-package',
		'notes/from-workflow',
		'notes/generated',
		rel('docs.memory') + '/a.md'
	];
	const named = Impact.quotedReadPort(files);
	const readers = (name, shared) => LANES.filter((lane) => named(name, lane, shared));
	assert.deepEqual(readers(file), ['linux']);
	// A read counts for every folder above the one it names.
	assert.deepEqual(readers('notes/guide'), ['linux']);
	assert.deepEqual(readers('notes/gui'), []);
	// Shared Lua is run by the two Lua lanes, and is no lane's own source.
	assert.deepEqual(readers('notes/shared-only'), ['macos', 'linux']);
	assert.deepEqual(readers('notes/shared-only', false), []);
	assert.deepEqual(readers('notes/from-package'), LANES);
	assert.deepEqual(readers('notes/from-package', false), []);
	assert.deepEqual(readers('notes/from-workflow', false), ['windows']);
	assert.deepEqual(readers('notes/markdown'), []);
	assert.deepEqual(readers('notes/generated'), []);
	assert.deepEqual(readers(rel('docs.memory')), ['linux']);
	assert.deepEqual(readers('notes/nobody'), []);
}

/** Builds the site read port; two planners of one host each keep their own file of patterns. */
function readWithOwnPatterns(Impact, changed, closure) {
	const names = [];
	const real = fs.writeFileSync;
	fs.writeFileSync = (file, ...rest) => {
		if (path.dirname(String(file)) === os.tmpdir()) names.push(path.basename(file));
		return real(file, ...rest);
	};
	try {
		return Impact.siteReadPort(changed, closure);
	} finally {
		fs.writeFileSync = real;
		assert.deepEqual(names, [`change-impact-site-${process.pid}.txt`], 'one file per planner');
	}
}

/** Which web, shared and build sources quote a changed file. */
function siteReads(Impact) {
	const app = `${APP}/linux/feature/page.lua`;
	const reads = {
		'web/a.ts': `'notes/by-ts'`,
		'web/b.svelte': `"./notes/by-svelte"`,
		'web/c.html': `\`/notes/by-html\``,
		'web/d.mjs': `'notes/by-mjs/*.json'`,
		'web/e.cjs': `'notes/by-cjs'`,
		'web/f.lua': `'notes/by-lua'`,
		'web/g.md': `'notes/by-markdown'`,
		'web/h.js': `// AUTO-GENERATED from manifest/paths.json\n'notes/by-projection'`,
		'web/i.js': `'docs.memory' '${app}'`
	};
	for (const [name, text] of Object.entries(reads)) write(`${WEB}/${name}`, text + '\n');
	write(`${APP}/common/feature/view.js`, `'notes/by-shared'\n`);
	write(`${rel('packages')}/a/view.js`, `'notes/by-package'\n`);
	write('vite.config.js', `'notes/by-config'\n`);
	const closure = [
		'build/reads.cjs',
		'build/test-reads.cjs',
		'build/_generated/reads.cjs',
		'lib/reads.cjs',
		'build/reads.json'
	].map((name, at) => {
		write(tool(name), `'notes/by-tool-${at}'\n`);
		return tool(name);
	});
	commit('site reads');
	const changed = [
		...['ts', 'svelte', 'html', 'cjs', 'lua', 'markdown', 'projection', 'shared', 'package'].map(
			(name) => 'notes/by-' + name
		),
		'notes/by-config',
		'notes/by-mjs/a.json',
		...closure.map((_, at) => 'notes/by-tool-' + at),
		rel('docs.memory') + '/a.md',
		app
	];
	const read = readWithOwnPatterns(Impact, changed, new Set(closure));
	assert.deepEqual(changed.filter(read), [
		'notes/by-ts',
		'notes/by-svelte',
		'notes/by-html',
		'notes/by-cjs',
		'notes/by-shared',
		'notes/by-package',
		'notes/by-config',
		'notes/by-mjs/a.json',
		'notes/by-tool-0',
		app
	]);
	assert.equal(
		fs.existsSync(path.join(os.tmpdir(), `change-impact-site-${process.pid}.txt`)),
		false
	);
	// An application file is read through the manifest id of a folder above it.
	write(`${WEB}/web/i.js`, `'lab.ui' 'docs.memory'\n`);
	commit('ids');
	const windowFile = rel('lab.ui') + '/menu/a.html';
	const outside = rel('docs.memory') + '/a.md';
	const byId = Impact.siteReadPort([windowFile, outside], new Set());
	assert.equal(byId(windowFile), true);
	// Outside the application an id is prose: the site tools name docs ids to write them.
	assert.equal(byId(outside), false);
	assert.equal(Impact.siteReadPort([], new Set())('notes/by-ts'), false);
	const many = Array.from({ length: 1501 }, (_, at) => 'notes/' + at);
	assert.equal(Impact.siteReadPort(many, new Set())('anything'), true);
	assert.equal(Impact.siteReadPort(many.slice(1), new Set())('anything'), false);
}

/** The ports of a change: which of its files are searched for. */
function ports(Impact, base) {
	const own = `${APP}/linux/feature/init.lua`;
	const doc = 'notes/x/page.json';
	const shared = `${APP}/common/feature/data.lua`;
	const top = 'loose-file';
	for (const name of [own, doc, shared, top, tool('build/win.cjs')]) {
		write(`${APP}/windows/feature/q-${name.replace(/\W/g, '-')}.lua`, `'${name}'\n`);
	}
	commit('guards');
	const files = [own, doc, shared, top, tool('build/win.cjs'), 'README.md'];
	write(`${APP}/windows/feature/readme.lua`, `'README.md'\n`);
	commit('readme');
	const given = Impact.repositoryPorts(files);
	const quoted = files.filter((file) => given.named(file, 'windows', false));
	// A shared file beside an application file is searched with it.
	assert.deepEqual(quoted, [own, doc, shared, 'README.md']);
	for (const alone of [shared, top, tool('build/win.cjs')]) {
		assert.equal(Impact.repositoryPorts([alone]).named(alone, 'windows', false), false, alone);
	}
	assert.deepEqual(given.domains, ['feature']);
	assert.ok(given.closure.windows.has(tool('build/win.cjs')));
	assert.ok(given.siteClosure.has(tool('build/by-site-script.cjs')));
	assert.equal(given.scriptLanes, undefined);
	assert.equal(given.siteScripts, undefined);
}

/** Site data where the number of tests alone changed is no change of a page. */
function testCounts(Impact) {
	const file = rel('site', 'content/data/_generated/site_content.json');
	const say = (tests, actions) =>
		write(file, JSON.stringify({ counts: { actions, tests: { js: tests } } }));
	const start = commit('before the data');
	const of = (base) => Impact.repositoryPorts([file], base).testCounts;
	say(1, 1);
	const base = commit('data');
	assert.deepEqual(of(start), [], 'a new file');
	say(2, 1);
	commit('a test more');
	assert.deepEqual(of(base), [file]);
	assert.deepEqual(of(null), [], 'no base to compare with');
	say(2, 2);
	commit('an action more');
	assert.deepEqual(of(base), []);
	fs.rmSync(path.join(root, file));
	assert.deepEqual(of(base), [], 'a removed file');
}

/** A package.json whose scripts alone changed reaches only what runs them. */
function scripts(Impact) {
	const change = (more) =>
		write('package.json', JSON.stringify({ scripts: { ...SCRIPTS, ...more }, name: 'x' }));
	change({});
	const base = commit('named');
	const of = () => {
		const { scriptLanes, siteScripts } = Impact.repositoryPorts(['package.json'], base);
		return { scriptLanes, siteScripts };
	};
	// A base Git does not know is refused in Git's own words.
	assert.throws(() => Impact.repositoryPorts(['package.json'], 'no-such-base'), /\n.*no-such-base/);
	change({ mac: 'echo other' });
	commit('mac script');
	assert.deepEqual(of(), { scriptLanes: ['macos'], siteScripts: false });
	change({ site: 'echo other' });
	commit('site script');
	assert.deepEqual(of(), { scriptLanes: [], siteScripts: true });
	change({ lint: 'echo other', 'ma.': 'echo' });
	commit('unused scripts');
	assert.deepEqual(of(), { scriptLanes: [], siteScripts: false });
	write('package.json', JSON.stringify({ scripts: SCRIPTS, name: 'y' }));
	commit('renamed');
	assert.deepEqual(of(), { scriptLanes: undefined, siteScripts: undefined });
}

try {
	const base = plantCheckout();
	const Impact = planner();
	closures(Impact);
	searches(Impact);
	siteReads(Impact);
	ports(Impact, base);
	scripts(Impact);
	testCounts(Impact);
} finally {
	remove();
}
console.log('Change impact repository reading: passed.');
