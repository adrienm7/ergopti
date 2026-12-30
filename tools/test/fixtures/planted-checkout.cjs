// tools/test/fixtures/planted-checkout.cjs

/**
 * ==============================================================================
 * MODULE: Planted Checkout for the Change Impact Planner
 * DESCRIPTION:
 * A small Git checkout with workflows, tools, lane sources and web sources, and
 * the planner pointed at it instead of the real tree.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { plantedRepo } = require('../lib/planted-repo.cjs');
const { APP_ROOT: APP } = require('../lib/change-features.cjs');

const { rel } = repoPaths;
const SCRIPT = path.join(__dirname, '..', '..', 'ci', 'scope/change-impact.cjs');
const root = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'change-impact-'));
const LANES = ['windows', 'macos', 'linux'];
const tool = (name) => `${rel('tools')}/${name}`;
const workflow = (name) => `${rel('github.workflows')}/${name}`;
const action = (lane) => `${rel('github')}/actions/build-${lane}/action.yml`;
const WEB = path.posix.dirname(rel('site'));

const { git, write, commit } = plantedRepo(root);

const SITE_JOBS = require('../../ci/scope/change-impact.cjs').SITE_CHAIN_JOBS;

const SCRIPTS = {
	'pre:web': 'echo',
	lint: `node ${tool('lint/linted.cjs')}`,
	site: `node ${tool('build/by-site-script.cjs')}`,
	mac: `node ${tool('build/by-mac-script.cjs')}`,
	premac: `node ${tool('build/before-mac.cjs')}`
};

/** Tools files that only need to exist. */
function plantTools() {
	for (const name of [
		'codegen/from-shell.cjs',
		'codegen/table.json',
		'codegen/unused.json',
		'lint/linted.cjs',
		'build/win.cjs',
		'build/action.cjs',
		'build/anchored.cjs',
		'build/by-mac-script.cjs',
		'build/before-mac.cjs',
		'build/by-site-script.cjs',
		'build/by-vite.cjs',
		'build/in-comment.cjs',
		'build/by-web.cjs',
		'build/by-shared.cjs',
		'lib/infrastructure.cjs',
		'test/browser/common.cjs',
		'test/features/a.json',
		'test/run-js-suite.cjs',
		'test/verify-change.cjs',
		'test/_generated/table.cjs',
		'test/test-unit.cjs',
		'test/deep/helper.cjs',
		'unused.cjs'
	]) {
		write(tool(name), '\n');
	}
}

/** The checkout: workflows, actions, tools, lane sources and web sources. */
function plantCheckout() {
	git('init', '-q');
	write('package.json', JSON.stringify({ scripts: SCRIPTS }));
	write(
		workflow('ci-windows.yml'),
		`# node ${tool('test/verify-change.cjs')}\nrun: node ${tool('build/win.cjs')}\n` +
			`run: node ${tool('test/check.cjs')}\n`
	);
	write(workflow('ci-macos.yml'), `run: npm run mac\nrun: node {tools.build}/anchored.cjs\n`);
	write(workflow('ci-linux.yml'), `run: node ${tool('codegen/linux.cjs')}\n`);
	write(action('linux'), `run: node ${tool('build/action.cjs')}\n`);
	const jobs = SITE_JOBS.map((job) =>
		job === 'common-build' ? `  ${job}:\n    run: npm run site` : `  ${job}:\n    run: echo`
	);
	write(workflow('ci-common.yml'), `jobs:\n${jobs.join('\n')}\n  other:\n    run: true\n`);
	write(
		tool('codegen/linux.cjs'),
		`require('./dep');\nconst data = 'table.json';\n// see ${tool('codegen/named.sh')}\n`
	);
	write(tool('codegen/dep.cjs'), `run('npm run lint');\n`);
	write(tool('codegen/named.sh'), `node ${tool('codegen/from-shell.cjs')}\n`);
	plantTools();
	// What a check no job runs reads is no job's; a runner starts one by its path.
	write(tool('test/verify-change.cjs'), `spawn('${tool('test/deep/helper.cjs')}');\n`);
	write(tool('build/win.cjs'), `spawn('${tool('build/before-mac.cjs')}');\n`);
	write(
		tool('test/check.cjs'),
		"require('./browser/common');\nrequire('./features');\nrequire('./ghost');\n"
	);
	write(
		'vite.config.js',
		`/* ${tool('build/in-comment.cjs')} */\nimport x from './${tool('build/by-vite.cjs')}';\n` +
			`// node ${tool('build/in-comment.cjs')}\n`
	);
	write(
		`${WEB}/web/build.js`,
		`// ${tool('test/verify-change.cjs')} knows it\nspawn('node', ['${tool('build/by-web.cjs')}']);\n`
	);
	for (const lane of LANES) write(`${APP}/${lane}/feature/init.lua`, '\n');
	// Each runner's own test groups, which the Unit rows come from.
	// The distributions the Linux Unit stage also has a row for.
	for (const name of ['linux-install-matrix.json', 'linux-ci-coverage.json']) {
		const file = `${rel('github')}/${name}`;
		write(file, fs.readFileSync(path.join(repoPaths.REPO_ROOT, file)));
	}
	write(
		`${APP}/windows/tests/test_framework.ahk`,
		'global TEST_MODULE_GROUPS := [\n\t["core", "^unit/"]\n]\n'
	);
	for (const lane of ['macos', 'linux']) {
		write(
			`${APP}/${lane}/tests/support/module_groups.lua`,
			'M.GROUPS = {\n\t{ name = "all", prefixes = {} },\n}\n'
		);
	}
	write(`${APP}/common/feature/init.lua`, `-- ${tool('build/by-shared.cjs')}\n`);
	write(`${APP}/macos/feature/reads.lua`, `open('${tool('test/check.cjs')}')\n`);
	return commit('planted');
}

/** The planner reading the planted checkout. */
function planner() {
	const paths = require.resolve('../../lib/repo-paths.cjs');
	require.cache[paths].exports = { ...repoPaths, REPO_ROOT: root };
	const inventory = require.resolve('../lib/js-feature-inventory.cjs');
	require(inventory);
	require.cache[inventory].exports = {
		...require.cache[inventory].exports,
		loadInventory: () => ({
			checks: [
				{ args: [tool('test/check.cjs'), '--flag'] },
				{ args: [tool('build/before-mac.cjs')] }
			]
		})
	};
	// Its search of the manifest's names keeps the root it was loaded with.
	delete require.cache[path.join(path.dirname(SCRIPT), 'manifest-names.cjs')];
	delete require.cache[SCRIPT];
	return require(SCRIPT);
}

/** Removes the planted checkout. */
function remove() {
	fs.rmSync(root, { recursive: true, force: true });
}

module.exports = {
	APP,
	LANES,
	SCRIPT,
	SCRIPTS,
	WEB,
	action,
	commit,
	git,
	plantCheckout,
	planner,
	remove,
	root,
	tool,
	workflow,
	write
};
