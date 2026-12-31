// tools/test/test-change-impact-classify.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact File Rule Tests
 * DESCRIPTION:
 * For one changed file the planner says which lanes run, whether the run is
 * complete, whether the site chain runs, and why. These list each rule with a
 * path it takes and the whole answer it gives, and the text helpers the rules
 * read sources with.
 *
 * ROOT CAUSE ENCODED:
 * The rules were proved through a few whole plans, so a rule that ran another
 * lane, or said another reason, passed every test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { rel, expand } = require('#paths');
const { APP_REL, sharedRel } = require('../lib/paths.cjs');
const { APP_ROOT: APP } = require('./lib/change-features.cjs');
const Impact = require('../ci/scope/change-impact.cjs');
const { COUNTED_DATA } = require('../ci/scope/impact-classes.cjs');
const { narrowing } = require('../ci/scope/run-level.cjs');
const { pageSources } = require('../ci/scope/page-sources.cjs');

const ALL = ['windows', 'macos', 'linux'];
const SHARED = sharedRel() + '/';
const TOOLS = rel('tools') + '/';
const READ = 'read by a lane source';
const none = () => new Set();

// ==================================================
// ======= 1/ The lanes of one file =================
// ==================================================

const ports = (reads = {}, more = {}) => ({
	domains: ['hotstrings'],
	closure: { windows: none(), macos: none(), linux: none() },
	// A source of the lane quotes exactly the names listed for it.
	named: (name, lane, shared) =>
		(reads[lane] || []).includes(name) || (shared && (reads.shared || []).includes(name)),
	...more
});

function gives(file, kind, lanes, reason, extra = {}, given = ports()) {
	assert.deepEqual(
		Impact.classifyFile(file, given),
		{ kind, lanes, tail: lanes, full: false, features: [], reason, ...extra },
		file
	);
}

function infrastructure() {
	for (const file of [
		'package.json',
		'package-lock.json',
		'.node-version',
		'pyproject.toml',
		'uv.lock',
		rel('github') + '/dependabot.yml',
		'manifest/paths.json',
		rel('tools.ci') + '/a.cjs',
		rel('tools.lib') + '/a.cjs'
	]) {
		gives(file, 'infrastructure', ALL, 'shared infrastructure', { full: true });
	}
	gives('new-root-file', 'unclassified', ALL, 'unclassified path', { full: true });
}

function documents() {
	for (const file of [
		rel('docs') + '/a.lua',
		rel('agents') + '/a.json',
		'.claude/a.json',
		'.husky/pre-push',
		expand('{ergoptia.docs}') + '/a.lua',
		'README.md',
		'LICENSE'
	]) {
		gives(file, 'docs', [], 'docs');
	}
	const file = rel('docs') + '/sub/a.lua';
	gives(file, 'docs', ['linux'], READ, {}, ports({ linux: [rel('docs') + '/sub'] }));
	gives(
		file,
		'docs',
		['macos'],
		READ,
		{},
		ports(
			{ shared: [file], macos: [] },
			{
				named: (name, lane) => lane === 'macos' && name === file
			}
		)
	);
	// Only a file at the root, with that very name, is a root document.
	for (const other of ['LICENSE.txt', 'folder/notes.md', 'notes.mdx']) {
		gives(other, 'unclassified', ALL, 'unclassified path', { full: true });
	}
}

function site() {
	const file = rel('site') + '/src/a.js';
	gives(file, 'site', [], 'a web application');
	gives(file, 'site', ['windows'], READ, {}, ports({ windows: [file] }));
}

function drivers() {
	const file = `${APP}/linux/hotstrings/a.lua`;
	const features = ['hotstrings'];
	const tree = 'linux driver tree';
	gives(file, 'driver', ['linux'], tree, { features });
	const reads = ports({ macos: [`${APP}/linux/hotstrings`], windows: [`${APP}/linux`] });
	gives(file, 'driver', ['macos', 'linux'], tree, { features }, reads);
	// A shared source never counts as another driver reading the tree.
	gives(file, 'driver', ['linux'], tree, { features }, ports({ shared: [file] }));
	const shared = 'shared application tree';
	gives(SHARED + 'a.ahk', 'shared', ['windows'], shared);
	gives(SHARED + 'a.lua', 'shared', ['macos', 'linux'], shared);
	gives(SHARED + 'a.dat', 'shared', ALL, shared);
}

/** A phone keyboard builds apart: a computer lane runs only when its own source reads the app. */
function phones() {
	for (const [token, title] of [
		['ergoptia.android', 'the Android app'],
		['ergoptia.ios', 'the iOS keyboard']
	]) {
		const tree = rel(token);
		const file = tree + '/src/a.txt';
		gives(file, 'phone', [], title);
		gives(file, 'phone', ['linux'], title, {}, ports({ linux: [tree + '/src'] }));
		// The folders above the app are no read of it, nor is a source all lanes share.
		gives(file, 'phone', [], title, {}, ports({ macos: [APP], shared: [file] }));
	}
}

function tools() {
	const file = TOOLS + 'codegen/a.cjs';
	gives(file, 'tools', [], 'Common only');
	const closure = { windows: new Set([file]), macos: none(), linux: new Set([file]) };
	gives(file, 'tools', ['windows', 'linux'], 'run by the lane', {}, ports({}, { closure }));
}

/** The folder of the application is too broad a name to count as a read of its docs. */
function applicationDocs() {
	const folder = expand('{ergoptia.docs}');
	const file = folder + '/features.md';
	gives(file, 'docs', [], 'docs', {}, ports({ linux: [APP_REL] }));
	gives(file, 'docs', ['linux'], READ, {}, ports({ linux: [folder] }));
}

/** A lane source reading a package counts, whatever narrower class takes the file. */
function packages() {
	const file = rel('packages') + '/group/name/index.js';
	const reason = 'a package: its mounts carry it to the drivers';
	gives(file, 'package', [], reason);
	gives(file, 'package', ['linux'], READ, {}, ports({ linux: [rel('packages') + '/group/name'] }));
	// The top folders are too broad a name to count as a read of one file.
	gives(file, 'package', [], reason, {}, ports({ linux: [rel('packages') + '/group'] }));
	gives(file, 'package', [], reason, {}, ports({ shared: [file] }));
}

// ==================================================
// ======= 2/ The site chain ========================
// ==================================================

const siteSays = (file, site, reason, given = {}) => {
	const read = [];
	const decision = Impact.classifySiteFile(file, {
		siteClosure: none(),
		siteRead: (name) => (read.push(name), Boolean(given.read)),
		...given
	});
	assert.deepEqual(decision, { site, reason }, file);
};

/** A path the chain runs for only when a site source reads it. */
function siteIfRead(file, unread) {
	siteSays(file, false, unread);
	siteSays(file, true, 'read by a site source', { read: true });
}

/** The files that build the site before a push, and when their readers are searched. */
function sitePages() {
	const page = rel('site', 'src', 'web', 'a.svelte');
	const driver = expand('{ergoptia.linux}/init.lua');
	const asked = [];
	const readPort = (read) => (files) => (asked.push(...files), () => read);
	const said = (files, read = false) => pageSources(files, Impact, readPort(read));
	assert.deepEqual(said([page, driver]), [page]);
	assert.deepEqual(said([rel('tools') + '/a.js', 'package.json', expand('{site}/tests/a.js')]), []);
	assert.deepEqual(said([SHARED + 'a.toml', 'a.js']), []);
	assert.deepEqual(said([SHARED + 'ui/a.css']), [SHARED + 'ui/a.css']);
	assert.deepEqual(asked, [], 'nothing is searched while the place answers');
	assert.deepEqual(said([driver]), []);
	assert.deepEqual(said([driver], true), [driver]);
	assert.deepEqual(asked, [driver, driver]);
}

function siteChain() {
	const workflows = rel('github.workflows');
	siteSays(workflows + '/release.yml', false, 'a workflow no CI lane runs');
	siteSays(workflows + '/ci-linux.yml', false, 'the linux lane workflow');
	siteSays('.gitignore', false, 'repository settings');
	siteSays('vite.config.js', true, 'site build configuration');
	siteSays(workflows + '/ci-common.yml', true, 'shared infrastructure');
	siteSays(workflows + '/ci.yml', true, 'shared infrastructure');
	const scripts = { scriptLanes: [] };
	siteSays('package.json', false, 'npm scripts', scripts);
	siteSays('package.json', true, 'an npm script the site jobs run', {
		...scripts,
		siteScripts: true
	});
	siteSays('package.json', true, 'shared infrastructure');
	siteSays('uv.lock', true, 'shared infrastructure', scripts);
	siteSays('manifest/paths.json', true, 'shared infrastructure');
	siteSays(TOOLS + 'lint/baselines/a-baseline.json', false, 'a ratchet Common checks');
	siteIfRead(rel('docs') + '/a.json', 'docs');
	siteIfRead('README.md', 'docs');
	siteSays(rel('site') + '/a.js', true, 'site source');
	const [data] = COUNTED_DATA;
	siteSays(data, true, 'site source');
	siteSays(data, false, 'the number of tests the site states', { testCounts: [data] });
	siteSays('manifest/formats.json', false, 'a register Common checks');
	// What a package's drivers and keyboards compile, tests included, builds no page.
	const inPackage = rel('packages') + '/group/name/';
	for (const name of ['tests/a.ahk', 'a.lua', 'A.swift', 'a.java', 'a.kt'])
		siteIfRead(inPackage + name, 'package driver source no site page reads');
	for (const name of ['a.js', 'a.css', 'a.json', 'a.lua.js'])
		siteSays(inPackage + name, true, 'unclassified path');
	const unread = 'shared data no site page reads';
	siteIfRead(SHARED + 'hotstrings/data/a.toml', unread);
	siteIfRead(SHARED + 'tests/a.json', unread);
	siteSays('copies/' + SHARED + 'tests/a.json', true, 'unclassified path');
	for (const phone of [rel('ergoptia.android'), rel('ergoptia.ios')])
		siteIfRead(`${phone}/src/a.txt`, 'phone source no site page reads');
	for (const name of ['a.html', 'a.htm', 'a.css', 'a.js', 'a.mjs', 'a.cjs', 'a.svelte']) {
		siteSays(`${APP}/macos/ui/${name}`, true, 'web asset in a driver tree');
	}
	for (const name of ['a.lua', 'a.html.lua', 'a.jsx']) {
		siteIfRead(`${APP}/macos/ui/${name}`, 'driver source no site page reads');
	}
	for (const name of ['a.ahk', 'a.lua']) {
		siteIfRead(SHARED + 'core/' + name, 'shared driver source no site page reads');
	}
	for (const token of ['ergoptia.android', 'ergoptia.ios'])
		siteIfRead(rel(token) + '/src/a.html', 'phone source no site page reads');
	siteSays(SHARED + 'ui/a.html', true, 'shared UI, data or locales');
	const tool = TOOLS + 'codegen/a.cjs';
	siteSays(tool, false, 'not run by the site jobs');
	siteSays(tool, true, 'run by the site jobs', { siteClosure: new Set([tool]) });
	siteSays('new-root-file', true, 'unclassified path');
}

// ==================================================
// ======= 3/ The plan of several files =============
// ==================================================

function plans() {
	const windows = `${APP}/windows/hotstrings/a.ahk`;
	const linux = `${APP}/linux/hotstrings/a.lua`;
	const doc = rel('docs') + '/a.json';
	const given = { ...ports(), siteClosure: none(), siteRead: () => false };
	const plan = Impact.planImpact([doc, linux, windows], given);
	assert.deepEqual(plan.lanes, { windows: true, macos: false, linux: true });
	assert.deepEqual(plan.tail, { windows, macos: '', linux });
	assert.deepEqual(plan.features, ['hotstrings']);
	assert.deepEqual(plan.reasons, {
		windows: windows + ' (windows driver tree)',
		macos: 'not affected',
		linux: linux + ' (linux driver tree)'
	});
	assert.equal(plan.full, false);
	assert.deepEqual(
		[plan.site, plan.siteReason],
		[false, 'no changed file reaches a site page or a shared UI window']
	);
	assert.deepEqual(
		plan.files.map((record) => record.file),
		[doc, linux, windows]
	);
	// The first file of each lane, and of the site chain, gives the reason.
	const both = Impact.planImpact([windows, `${APP}/windows/b.ahk`, 'a-file', 'b-file'], given);
	assert.equal(both.reasons.windows, windows + ' (windows driver tree)');
	assert.deepEqual(
		[both.full, both.site, both.siteReason],
		[true, true, 'a-file (unclassified path)']
	);
}

/** The first file that reaches each phone keyboard is its reason to run; none leaves it out. */
function phonePlans() {
	const given = { ...ports(), siteClosure: none(), siteRead: () => false };
	const reached = (files) => {
		const { android, ios } = Impact.planImpact(files, given);
		return { android, ios };
	};
	const doc = rel('docs') + '/a.json';
	const android = rel('ergoptia.android') + '/src/a.txt';
	const ios = rel('ergoptia.ios') + '/src/a.txt';
	assert.deepEqual(reached([doc]), { android: '', ios: '' });
	assert.deepEqual(reached([doc, android, android + '2']), { android, ios: '' });
	assert.deepEqual(reached([doc, ios, ios + '2']), { android: '', ios });
}

/** A folder whose name only starts like another follows none of that folder's rules. */
function neighbours() {
	const unclassified = ['unclassified path', { full: true }];
	for (const folder of [
		rel('github') + 'x',
		'manifestx',
		rel('docs') + 'x',
		rel('agents') + 'x',
		'.claudex',
		'.huskyx',
		rel('tools') + 'x'
	]) {
		gives(folder + '/a.lua', 'unclassified', ALL, ...unclassified);
		siteSays(folder + '/a.lua', true, 'unclassified path');
	}
	for (const folder of [rel('tools.ci') + 'x', rel('tools.lib') + 'x']) {
		gives(folder + '/a.cjs', 'tools', [], 'Common only');
		siteSays(folder + '/a.cjs', false, 'not run by the site jobs');
	}
	const outside = 'the application outside its driver trees';
	gives(expand('{ergoptia.docs}') + 'x/a.lua', 'application', [], outside);
	gives(`${APP}/linux-tools/a.sh`, 'application', [], outside);
	siteSays(rel('site') + 'x/a.js', true, 'unclassified path');
}

function helpers() {
	assert.deepEqual(Impact.namesOf('a/b/c.lua'), ['a/b/c.lua', 'a/b']);
	assert.deepEqual(Impact.namesOf('a.lua'), ['a.lua']);
	const narrow = (event, ref, release, scope) => narrowing({ event, ref, release, scope });
	const publishing = { narrow: false, reason: 'a publishing run runs every lane' };
	assert.deepEqual(narrow('pull_request', 'refs/pull/1/merge', 'true'), publishing);
	assert.deepEqual(narrow('pull_request', 'x', 'false'), { narrow: true, reason: 'pull request' });
	assert.deepEqual(narrow('push', 'refs/heads/dev', 'false'), { narrow: true, reason: 'dev push' });
	const complete = {
		narrow: false,
		reason: 'only a dev push or a pull request narrows the lanes'
	};
	assert.deepEqual(narrow('push', 'refs/heads/main', 'false'), complete);
	const manual = (ref, scope, release = 'false') =>
		narrow('workflow_dispatch', ref, release, scope);
	assert.deepEqual(manual('refs/heads/work', 'changed'), {
		narrow: true,
		reason: 'manual run of a branch'
	});
	assert.deepEqual(manual('refs/heads/work', 'complete'), {
		narrow: false,
		reason: 'a complete manual run'
	});
	assert.deepEqual(manual('refs/heads/work', 'changed', 'true'), publishing);
	// Their runs are proofs of what is released, so no choice narrows them.
	for (const ref of ['refs/heads/dev', 'refs/heads/main', 'refs/tags/v1.0.0'])
		assert.deepEqual(manual(ref, 'changed'), {
			narrow: false,
			reason: 'only the manual run of a working branch narrows the lanes'
		});
	for (const scope of [undefined, '', 'Changed', 'all'])
		assert.throws(() => manual('refs/heads/work', scope), {
			message: 'Invalid manual CI scope: ' + scope
		});
}

/** What a workflow or script text names among the tracked tools files. */
function textReads() {
	const files = ['a.cjs', 'b.js', 'c.mjs', 'd.json', 'e/index.cjs', 'f/index.js'].map(
		(name) => TOOLS + 'test/' + name
	);
	const fixtures = [TOOLS + 'test/fixtures/x.txt', TOOLS + 'test/fixtures/y.txt'];
	const tools = Impact.toolsIndex([...files, ...fixtures]);
	assert.deepEqual(tools.folders.get(TOOLS + 'test/fixtures'), fixtures);
	assert.equal(tools.folders.has(TOOLS + 'test/a.cjs'), false);
	// A script that joins its way up to the root names no file.
	assert.equal(Impact.siteToolClosure().has(''), false);
	// Every folder above a file holds it, the top one too.
	for (const folder of [TOOLS + 'test', TOOLS.slice(0, -1)])
		assert.deepEqual(tools.folders.get(folder), [...files, ...fixtures], folder);
	const named = (text, from = TOOLS + 'test/from.cjs') => Impact.toolsNamedBy(text, from, tools);
	for (const file of files) {
		const bare = file.replace(/(?:\/index)?\.(?:cjs|js|mjs|json)$/, '');
		assert.deepEqual(named(`node ${bare}.`), [file], bare);
	}
	assert.deepEqual(named(`node ${files[0]}: then`), [files[0]]);
	assert.deepEqual(named(`ls ${TOOLS}test/fixtures/`), fixtures);
	// A top folder is prose, not a read of everything below it.
	assert.deepEqual(named(`the ${TOOLS}test folder`), []);
	assert.deepEqual(named('{tools.test}/a.cjs and {tools.nothing}/b.js'), [files[0]]);
	assert.deepEqual(named("require('./a') from '../test/b' import('./c.mjs')"), files.slice(0, 3));
	assert.deepEqual(named("require('a')"), []);
	assert.deepEqual(named("path.join(__dirname, 'e', 'index.cjs')"), [files[4]]);
	assert.deepEqual(named("path.resolve( __dirname , '..', 'test', 'd.json')"), [files[3]]);
	assert.deepEqual(named('path.join(__dirname, name)'), []);
}

function npmScripts() {
	const scripts = {
		prebuild: 'first',
		build: 'second && npm run lint:all',
		postbuild: 'third',
		'lint:all': 'fourth && npm run build',
		test: 'fifth',
		posttest: 'sixth'
	};
	const run = (text) => Impact.npmScriptsOf(text, scripts);
	assert.deepEqual(run('npm run build'), [
		'first',
		'second && npm run lint:all',
		'fourth && npm run build',
		'third'
	]);
	assert.deepEqual(run('npm test'), ['fifth', 'sixth']);
	assert.deepEqual(run('npm run-script  test'), ['fifth', 'sixth']);
	assert.deepEqual(run('npm run prebuild && npm run prebuild'), ['first']);
	assert.deepEqual(run('npm ci && npm run unknown && npm run constructor'), []);
}

/** The text of the site chain's jobs, and the quoted strings a source reads with. */
function sources() {
	const jobs = Impact.SITE_CHAIN_JOBS.map((job) => `  ${job}:\n    run: ${job}`);
	const workflow = ['jobs:', '  other:', '    run: other', ...jobs, '  last:', '    run: last'];
	assert.equal(Impact.siteJobsText(workflow.join('\n')), jobs.join('\n'));
	assert.equal(Impact.siteJobsText(jobs.join('\n')), jobs.join('\n'));
	assert.throws(() => Impact.siteJobsText('jobs:\n  common-e2e-x:'), {
		message: 'ci-common.yml has no site chain job common-e2e.'
	});
	const spelled = new Set(['a/b']);
	assert.deepEqual(Impact.quotedReadsOf(`x = 'a/b' + "a/b/c" + 'a/bc'`, spelled), ['a/b', 'a/b/c']);
	assert.deepEqual(Impact.quotedReadsOf(`'a/b" 'a/b\n' a/b`, spelled), []);
	assert.deepEqual(Impact.quotedReadsOf(`\n'a/b'`, spelled), ['a/b']);
	const pattern = new RegExp(Impact.quotedReadPattern('a+b/c.d'));
	for (const [text, read] of [
		["'a+b/c.d'", true],
		['"a+b/c.d/e"', true],
		["'aab/c.d'", false],
		["'a+b/cxd'", false],
		['a+b/c.d', false]
	]) {
		assert.equal(pattern.test(text), read, text);
	}
}

function siteStrings() {
	const file = `${APP}/macos/menu/items/a.lua`;
	for (const [read, expected] of [
		[file, true],
		['./' + file, true],
		['/' + file, true],
		[`${APP}/macos/menu`, true],
		[`${APP}/macos/menu//`, true],
		[`${APP}/macos`, false],
		[APP, false],
		['', false],
		['./', false],
		[`${APP}/macos/men`, false],
		[`${APP}/macos/menu/*/a.lua`, true],
		[`${APP}/macos/menu/items/\${name}.lua`, true],
		[`${APP}/macos/menu/?.lua`, false]
	]) {
		assert.equal(Impact.siteStringReads(read, file), expected, read);
	}
	// Outside the application the top folder is the root a read must go below.
	assert.equal(Impact.siteStringReads('a', 'a/b/c'), false);
	assert.equal(Impact.siteStringReads('a/b', 'a/b/c'), true);
	assert.equal(Impact.siteStringReads('a', 'a'), true);
}

infrastructure();
documents();
site();
drivers();
phones();
tools();
applicationDocs();
packages();
sitePages();
siteChain();
plans();
phonePlans();
neighbours();
helpers();
textReads();
npmScripts();
sources();
siteStrings();
console.log('Change impact file rules: passed.');
