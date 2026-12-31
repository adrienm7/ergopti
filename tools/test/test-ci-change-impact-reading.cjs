// tools/test/test-ci-change-impact-reading.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Checkout Edge Tests
 * DESCRIPTION:
 * On a planted checkout: the deep and excluded files of each tool closure, the
 * folders each search covers, which changed files are searched for, and what a
 * failing Git command does.
 *
 * ROOT CAUSE ENCODED:
 * The checkout had one level of requires, one web mention and a Git that always
 * answered, so a closure that stopped one file early, or a failed search read
 * as « nothing found », passed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const planted = require('./fixtures/planted-checkout.cjs');

const { APP, SCRIPTS, WEB, action, commit, plantCheckout, planner, remove, root, tool, workflow } =
	planted;
const { write } = planted;
const { rel } = repoPaths;

// A test may make one Git command fail with a chosen status.
const git = { fails: null, calls: [] };
const original = childProcess.execFileSync;
childProcess.execFileSync = (program, args, options) => {
	if (program === 'git') git.calls.push(args);
	const status = program === 'git' ? git.fails?.(args) : undefined;
	if (status === undefined) return original(program, args, options);
	throw Object.assign(new Error('planted git ' + args[0] + ' ' + args[1]), { status });
};

/** Files that each closure must follow to their end, or leave out. */
function plantDepths() {
	const files = {
		'codegen/dep.cjs': `run('npm run lint'); require('../pkg'); // unused.cjs notes\n`,
		'codegen/table.json': '{"next": "codegen/unused.json"}\n',
		'codegen/notes': 'x\n',
		'codegen/spec.json': `{"code": "require('../test/run-js-suite.cjs')", "see": "unused.json"}\n`,
		'pkg/index.cjs': '\n',
		'build/chain-1.cjs': `require('./chain-2');\n`,
		'build/chain-2.cjs': `require('./chain-3');\n`,
		'build/chain-3.cjs': `require('./chain-4');\n`,
		'build/chain-4.cjs': '\n',
		'build/by-vite-two.cjs': '\n',
		'build/mac-only.cjs': '\n',
		'build/secret.cjs': '\n',
		'lib/infrastructure.cjs': `require('../build/secret.cjs');\n`,
		'test/browser/explicit.cjs': '\n',
		'test/browser/plain.js': '\n',
		'test/browser/module.mjs': '\n',
		'test/check.cjs':
			`require('./browser/common');\nrequire('./browser/explicit.cjs');\n` +
			`require('./browser/plain');\nrequire('./browser/module');\nrequire('./ghost');\n`
	};
	for (const [name, text] of Object.entries(files)) write(tool(name), text);
	// The common check is the first file the Windows workflow runs.
	write(
		workflow('ci-windows.yml'),
		`run: node ${tool('test/check.cjs')}\nrun: node ${tool('build/win.cjs')}\n` +
			`run: cat ${tool('codegen/spec.json')}\n`
	);
	write(
		`${APP}/windows/feature/names.lua`,
		`-- ${tool('test/run-js-suite.cjs')} ${tool('test/deep/helper.cjs')}\n`
	);
	write(`${APP}/macos/feature/names.lua`, `-- ${tool('build/mac-only.cjs')}\n`);
	write(
		`${WEB}/web/second.js`,
		`'${tool('build/chain-1.cjs')}' '${tool('lib/infrastructure.cjs')}'\n`
	);
	const vite = fs.readFileSync(path.join(root, 'vite.config.js'), 'utf8');
	write('vite.config.js', vite + `run(${tool('build/by-vite-two.cjs')}/* note */);\n`);
	return commit('depths');
}

function closures(Impact) {
	const { windows, linux } = Impact.laneToolClosure();
	for (const name of [
		'test/check.cjs',
		'test/browser/explicit.cjs',
		'test/browser/plain.js',
		'test/browser/module.mjs',
		'test/deep/helper.cjs'
	])
		assert.ok(windows.has(tool(name)), name);
	assert.equal(windows.has(tool('test/run-js-suite.cjs')), false, 'a data file runs nothing');
	assert.equal(windows.has(tool('codegen/unused.json')), false, "a data file's words join nothing");
	assert.equal(windows.has(tool('build/mac-only.cjs')), false, "another driver's source");
	assert.ok(linux.has(tool('pkg/index.cjs')), 'a folder required by name is its index');
	for (const name of ['codegen/unused.json', 'codegen/notes', 'unused.cjs'])
		assert.equal(linux.has(tool(name)), false, name);
	const site = Impact.siteToolClosure();
	for (const name of ['build/chain-4.cjs', 'build/by-vite-two.cjs', 'lib/infrastructure.cjs'])
		assert.ok(site.has(tool(name)), name);
	assert.equal(site.has(tool('build/secret.cjs')), false, 'infrastructure reads are not followed');
}

function plantSearches() {
	write(`${APP}/elsewhere/reads.lua`, `'notes/elsewhere'\n`);
	write(`${APP}/linux/feature/page.js`, `'notes/by-driver-js'\n`);
	write(`${APP}/common/top.js`, `'notes/by-shared-top'\n`);
	write(`${WEB}/top.ts`, `'notes/by-top' 'z' 'n+(1)/a.json' '${APP}x/a.json' 'notes/by-ts'\n`);
	commit('searches');
}

function searches(Impact) {
	const named = Impact.quotedReadPort(['notes/elsewhere']);
	assert.equal(named('notes/elsewhere', 'linux'), false, 'only the trees that run are searched');
	const read = (file) => Impact.siteReadPort([file], new Set())(file);
	for (const file of [
		'notes/by-ts',
		'notes/by-top',
		'notes/by-shared-top',
		'z',
		'n+(1)/a.json',
		`${APP}x/a.json`
	])
		assert.equal(read(file), true, file);
	assert.equal(read('notes/by-driver-js'), false);
	git.calls = [];
	assert.equal(Impact.siteReadPort([], new Set())('z'), false);
	assert.deepEqual(git.calls, [], 'nothing to search for starts no search');
}

/** Which changed files the two searches look for, each one alone. */
function searched(Impact, base) {
	const files = [
		`${rel('docs')}/a.lua`,
		`${APP}/linux/feature/q.lua`,
		`${APP}/common/hotstrings/data/q.toml`,
		`${APP}/common/tests/q.json`,
		`${APP}/common/feature/q.ahk`,
		`${APP}/common/feature/q.lua`
	];
	const others = [`${APP}/common/feature/q.json`, 'notes/q.lua'];
	const quoted = [...files, ...others].map((file) => `'${file}'`).join(' ');
	write(`${WEB}/web/quotes.js`, quoted + '\n');
	write(`${APP}/windows/feature/quotes.lua`, `'${tool('')}x/a.cjs' '${rel('tools')}x/a.cjs'\n`);
	commit('quotes to search');
	for (const file of files) assert.equal(Impact.repositoryPorts([file]).siteRead(file), true, file);
	for (const file of others)
		assert.equal(Impact.repositoryPorts([file]).siteRead(file), false, file);
	const sibling = `${rel('tools')}x/a.cjs`;
	assert.equal(Impact.repositoryPorts([sibling]).named(sibling, 'windows', false), true);
	assert.equal(Impact.repositoryPorts(['notes/q.lua'], base).scriptLanes, undefined);
}

/**
 * Root cause: a plan counts from one commit per part, and read what the lanes and
 * the site run again for each of them, though the checkout alone decides it.
 */
function readsCheckoutOnce(Impact) {
	const files = [[`${APP}/common/feature/q.lua`], ['notes/q.lua'], [`${rel('docs')}/a.lua`]];
	const mentions = () =>
		git.calls.filter(
			(args) =>
				args[0] === 'grep' && args.some((arg) => arg.startsWith(repoPaths.expand('{tools}/[')))
		).length;
	const facts = ({ closure, domains, siteClosure }) => ({ closure, domains, siteClosure });
	const read = Impact.repositoryPortsReader();
	git.calls = [];
	const shared = files.map((changed) => facts(read(changed)));
	const once = mentions();
	assert.ok(once > 0, 'the checkout is read');
	const apart = files.map((changed) => facts(Impact.repositoryPorts(changed)));
	assert.equal(mentions(), once * (files.length + 1), 'one reader searches the checkout once');
	assert.deepEqual(shared, apart, 'and answers as separate reads do');
}

/** A script reaches what runs it by name, after npm, in a workflow or an action. */
function scripts(Impact) {
	const more = { win: 'echo', ma: 'echo', 'web.x': 'echo', extra: 'echo', tail: 'echo' };
	const change = (changed) =>
		write('package.json', JSON.stringify({ scripts: { ...SCRIPTS, ...more, ...changed } }));
	change({});
	write(workflow('ci-macos.yml'), 'run: npm run mac\nrun: npm run web.x\n');
	write(workflow('ci-linux.yml'), 'run: npm run other');
	write(action('linux'), 'name: tail\nruns: npm run extra\n');
	const base = commit('named scripts');
	const lanesFor = (name) => {
		change({ [name]: 'echo changed' });
		commit('change ' + name);
		return Impact.repositoryPorts(['package.json'], base).scriptLanes;
	};
	assert.deepEqual(lanesFor('web.x'), ['macos']);
	assert.deepEqual(lanesFor('extra'), ['linux']);
	// A name that is only a word of a path, of a longer name or of the next file is not run.
	for (const name of ['win', 'ma', 'tail']) assert.deepEqual(lanesFor(name), [], name);
}

/** A Git failure that is not « no match » stops the plan instead of emptying it. */
function failures(Impact, base) {
	const failing = (match, status, call, message) => {
		git.fails = (args) => (match(args) ? status : undefined);
		try {
			assert.throws(call, message);
		} finally {
			git.fails = null;
		}
	};
	const has = (flag) => (args) => args[0] === 'grep' && args.includes(flag);
	failing(has('-l'), 2, () => Impact.laneToolClosure(() => new Set()), /planted git grep/);
	const port = () => Impact.quotedReadPort(['notes/a/b']);
	// One process searches the projections once: only a planner that has not yet can fail there.
	const unread = () => planner().quotedReadPort(['notes/a/b']);
	failing(has('-l'), 2, unread, /planted git grep -l/);
	failing(has('-z'), 2, port, /planted git grep -I/);
	failing(has('-f'), 2, () => Impact.siteReadPort(['notes/a'], new Set()), /planted git grep/);
	git.fails = (args) => (has('-f')(args) ? 1 : undefined);
	assert.equal(Impact.siteReadPort(['notes/by-ts'], new Set())('notes/by-ts'), false);
	git.fails = null;
	const since = () => Impact.repositoryPorts(['notes/a'], base);
	assert.doesNotThrow(since);
	const inventory = require.cache[require.resolve('./lib/js-feature-inventory.cjs')];
	const ids = ['planted', 'integration-other'];
	inventory.exports.loadInventory = () => ({
		features: ids,
		checks: ids.map((id) => ({ id, feature: id, name: id, args: ['a.cjs'] }))
	});
	const written = { log: [], output: '' };
	const plan = () =>
		Impact.main(
			{
				CI_LANE_WINDOWS: 'true',
				CI_LANE_MACOS: 'true',
				CI_LANE_LINUX: 'true',
				CI_EVENT: 'pull_request',
				CI_REF: 'refs/pull/1/merge',
				CI_RELEASE: 'false',
				CI_PR_BASE: base
			},
			{
				output: (text) => (written.output += text),
				summary: () => {},
				log: (line) => written.log.push(line),
				readApi: () => assert.fail('a pull request reads no run')
			}
		);
	failing((args) => args[0] === 'merge-base', 2, plan, /planted git merge-base/);
}

try {
	const first = plantCheckout();
	plantDepths();
	const Impact = planner();
	closures(Impact);
	plantSearches();
	searches(Impact);
	searched(Impact, first);
	readsCheckoutOnce(Impact);
	failures(Impact, first);
	scripts(Impact);
} finally {
	childProcess.execFileSync = original;
	remove();
}
console.log('PASS change impact checkout edges');
