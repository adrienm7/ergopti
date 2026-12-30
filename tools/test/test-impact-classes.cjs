// tools/test/test-impact-classes.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Class Tests
 * DESCRIPTION:
 * A changed file's class decides which native lanes run their tests and their
 * build. These list, for every class, a path it takes with the whole record it
 * gives, and a near miss it leaves to the planner's own rules.
 *
 * ROOT CAUSE ENCODED:
 * The classes were only exercised through whole plans of a few files, so a
 * class that took no path, or another lane than its own, passed every test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { rel } = require('#paths');
const { APP_REL: APP, TREES_REL, sharedRel } = require('../lib/paths.cjs');
const {
	impactClass,
	isPlainWord,
	sameButTestCounts,
	changedScripts
} = require('../ci/scope/impact-classes.cjs');

const ALL = ['windows', 'macos', 'linux'];
const WORKFLOWS = rel('github.workflows');
const ACTIONS = rel('github') + '/actions';

/** The class of one file; the planted sources of `readers` lanes quote it. */
const classOf = (file, { readers = [], scriptLanes = null } = {}) =>
	impactClass(file, {
		readers: () => readers,
		featuresOf: (name) => ['feature of ' + name],
		scriptLanes
	});

function gives(file, kind, lanes, reason, extra = {}, ports) {
	assert.deepEqual(
		classOf(file, ports),
		{ kind, lanes, tail: lanes, full: false, features: [], reason, ...extra },
		file
	);
}

const leaves = (file, ports) => assert.equal(classOf(file, ports), null, file);

function packageScripts() {
	const lanes = { scriptLanes: ['linux'] };
	gives('package.json', 'tools', ['linux'], 'an npm script the lane runs', {}, lanes);
	gives('package.json', 'tools', [], 'npm scripts Common runs', {}, { scriptLanes: [] });
	leaves('package.json');
	leaves('unknown.json', lanes);
}

/** The registers of the formats, which one check of Common reads. */
function registers() {
	for (const file of [
		'manifest/formats.json',
		'manifest/format-shapes.json',
		sharedRel('settings/data/features/phone_parity.toml'),
		sharedRel('settings/data/features/linux_evidence.json')
	])
		gives(file, 'tools', [], 'a register Common checks');
	leaves('manifest/paths.json');
	leaves(sharedRel('settings/data/features/manifest.toml'));
}

/** A package's id is a plain word: only a call that resolves an id reads it. */
function plainWords() {
	for (const line of ['if type(value) == "actions" then', "tab('actions')", '["actions"]'])
		assert.ok(isPlainWord('actions', line), line);
	for (const line of [
		'RepoPaths.Abs("actions") . "x"',
		"require('repo_root').id_from_tree('actions', 'x')",
		"RepoRoot.above(folder, 'actions')"
	])
		assert.ok(!isPlainWord('actions', line), line);
	for (const name of ['docs.memory', rel('actions'), 'Makefile'])
		assert.ok(!isPlainWord(name, `x = '${name}'`), name);
}

/** The number of tests moves with every added test; any other difference is a page's. */
function testCounts() {
	const content = (tests, actions = 3, more = {}) =>
		JSON.stringify({ counts: { actions, tests: { js_checks: tests } }, ...more });
	assert.ok(sameButTestCounts(content(1), content(2)));
	assert.ok(!sameButTestCounts(content(1), content(1, 4)), 'another count');
	assert.ok(!sameButTestCounts(content(1), content(2, 3, { gaps: {} })), 'another part');
	const keys = (tests, actions = 3) =>
		JSON.stringify({
			keys: { 'counts.tests.js': { value: tests }, 'counts.actions': { value: actions } }
		});
	assert.ok(sameButTestCounts(keys(1), keys(2)));
	assert.ok(!sameButTestCounts(keys(1), keys(2, 4)));
	assert.ok(sameButTestCounts('{"a":1}', '{"a":1}') && !sameButTestCounts('{"a":1}', '{"a":2}'));
}

function toolchain() {
	for (const file of ['.gitattributes', '.npmrc', '.python-version', 'mise.toml']) {
		gives(file, 'infrastructure', ALL, 'toolchain or checkout setting', { full: true });
	}
}

function settings() {
	for (const file of [
		'.commitlintrc.json',
		'.editorconfig',
		'.gitignore',
		'.luacheckrc',
		'.prettierignore',
		'.prettierrc',
		'CNAME',
		'stryker.config.mjs',
		'tsconfig.base.json',
		'vite.config.js',
		'.changeset/a.md',
		'.vscode/settings.json',
		'.zed/a.json',
		'.signpath/a.xml'
	]) {
		gives(file, 'settings', [], 'repository settings');
	}
	leaves('copies/.vscode/settings.json');
	leaves('application.md');
}

function github() {
	leaves(`${WORKFLOWS}/ci.yml`);
	for (const lane of ALL) {
		const file = `${WORKFLOWS}/ci-${lane}.yml`;
		gives(file, 'workflow', [lane], `the ${lane} lane workflow`);
	}
	const common = `${WORKFLOWS}/ci-common.yml`;
	gives(common, 'workflow', [], 'the Common workflow', { common: true });
	gives(`${WORKFLOWS}/release.yml`, 'workflow', [], 'a workflow no CI lane runs');
	for (const [action, lane] of [
		['build-windows', 'windows'],
		['build-macos', 'macos'],
		['build-managed-ollama', 'macos'],
		['build-linux', 'linux']
	]) {
		gives(`${ACTIONS}/${action}/action.yml`, 'workflow', [lane], 'an action of the lane');
	}
	gives(`${ACTIONS}/other/action.yml`, 'workflow', [], 'an action no CI lane runs');
	leaves(rel('github') + '/dependabot.yml');
	const form = rel('github') + '/ISSUE_TEMPLATE/a.yml';
	gives(form, 'data', [], 'a form of the issue tracker');
	gives(form, 'data', ['macos'], 'read by a lane source', { tail: [] }, { readers: ['macos'] });
	leaves(rel('github') + '/ISSUE_TEMPLATE.md');
}

function data() {
	const hotstrings = sharedRel() + '/hotstrings/data/a.toml';
	gives(hotstrings, 'data', [], 'packaged hotstrings: checked once, in Common', {
		features: ['feature of ' + hotstrings]
	});
	const tested = (file, reason) =>
		gives(file, 'data', ALL, reason, { tail: [], features: ['feature of ' + file] });
	const locale = rel('i18n') + '/data/locales/fr.json';
	tested(locale, 'translations: the tests that read them');
	const asset = rel('lab.ui') + '/menu/a.html';
	tested(asset, 'shared window: the tests that name it');
	gives('manifest/format-shapes.json', 'data', [], 'format shapes: checked once, in Common');
	leaves('manifest/formats.json');
	// The same names elsewhere are not that data.
	for (const file of [hotstrings, asset]) leaves('copies/' + file);
	const outside = 'the application outside its driver trees';
	gives(`${APP}/copies/${locale}`, 'application', [], outside);
	gives(
		rel('i18n.package') + '/locales/fr.json',
		'package',
		[],
		'a package: its mounts carry it to the drivers'
	);
	// Another kind of file beside the windows is left to the planner.
	leaves(rel('lab.ui') + '/notes.md');
}

function tests() {
	for (const lane of ALL) {
		const file = `${TREES_REL}/${lane}/tests/unit/a.lua`;
		gives(file, 'driver', [lane], lane + ' unit test', {
			tail: [],
			features: ['feature of ' + file]
		});
		leaves('copies/' + file);
		leaves(`${TREES_REL}/${lane}/hotstrings/a.lua`);
	}
	const baseline = rel('tools') + '/lint/baselines/a-baseline.json';
	gives(baseline, 'tools', [], 'a ratchet Common checks');
	gives(rel('tools') + '/lint/baselines/a-exceptions.json', 'tools', [], 'a ratchet Common checks');
	leaves('copies/' + baseline);
}

function quoted() {
	const packaged = rel('packages') + '/a/index.js';
	gives(packaged, 'package', [], 'a package: its mounts carry it to the drivers');
	// Lanes come back in their fixed order, whatever the reader answers.
	const readers = { readers: ['linux', 'bsd', 'windows'] };
	gives(packaged, 'package', ['windows', 'linux'], 'read by a lane source', {}, readers);
	const sibling = APP.slice(0, APP.lastIndexOf('/') + 1) + 'another/a.js';
	gives(sibling, 'site', [], 'a web application');
	gives(APP + '/README.md', 'application', [], 'the application outside its driver trees');
	leaves(rel('ergoptia.docs') + '/a.md');
	// A folder whose name only starts like another is not that folder.
	leaves(rel('packages') + '-old/a.js');
	gives(APP + '-lab/a.js', 'site', [], 'a web application');
	const outside = 'the application outside its driver trees';
	gives(rel('ergoptia.docs') + '-old/a.md', 'application', [], outside);
	gives(`${TREES_REL}/linux-tools/a.sh`, 'application', [], outside);
}

function scripts() {
	const text = (names, more = {}) => JSON.stringify({ name: 'x', scripts: names, ...more });
	assert.deepEqual(changedScripts(text({ a: '1', b: '1' }), text({ a: '1', b: '1' })), []);
	assert.deepEqual(
		changedScripts(text({ c: '1', b: '1', a: '1' }), text({ b: '2', a: '1', d: '1' })),
		['b', 'c', 'd']
	);
	assert.deepEqual(changedScripts(text(undefined), text({ a: '1' })), ['a']);
	assert.deepEqual(changedScripts(text({ a: '1' }), text(undefined)), ['a']);
	assert.equal(changedScripts(text({ a: '1' }), text({ a: '1' }, { engines: {} })), null);
}

packageScripts();
registers();
plainWords();
testCounts();
toolchain();
settings();
github();
data();
tests();
quoted();
scripts();
console.log('Change impact classes: passed.');
