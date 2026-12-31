// tools/test/test-repository-labels.cjs

/**
 * ==============================================================================
 * MODULE: Repository Labels Command Tests
 * DESCRIPTION:
 * Runs the command the Labels workflow runs, against a planted GitHub, and reads
 * every call it makes: what it creates and corrects, the labels a pull request
 * and an issue end with, and what stops it.
 *
 * ROOT CAUSE ENCODED:
 * Only the pure plans had tests. The calls that write to the repository, their
 * paging and their refusals had none.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Labels = require('../ci/runner/repository-labels.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadModules } = require('../lib/modules/modules.cjs');

const SCRIPT = path.join(__dirname, '..', 'ci', 'runner/repository-labels.cjs');
const REPOSITORY = 'planted-owner/planted.repo';
const ROOT = `repos/${REPOSITORY}`;
const config = JSON.parse(fs.readFileSync(Labels.LABELS_FILE, 'utf8'));
const { prefix } = config.module;
const known = Labels.areas(loadModules());
const wanted = Labels.wantedLabels(config, known);

/** The preload that answers `gh` from a planted table and records each call. */
function ghStub(folder) {
	const file = path.join(folder, 'gh.cjs');
	fs.writeFileSync(
		file,
		`const fs = require('node:fs');
const cp = require('node:child_process');
const real = cp.spawnSync;
const answers = JSON.parse(fs.readFileSync(process.env.PLANTED_ANSWERS, 'utf8'));
cp.spawnSync = (command, args, options) => {
	if (command !== 'gh') return real(command, args, options);
	const [verb, flag, method, url, ...rest] = args;
	const call = { method, url };
	const piped = options.input === undefined ? '' : '--input -';
	if (verb !== 'api' || flag !== '--method' || rest.join(' ') !== piped) call.mismatch = args;
	if (options.input !== undefined) call.body = JSON.parse(options.input);
	fs.appendFileSync(process.env.PLANTED_CALLS, JSON.stringify(call) + '\\n');
	const answer = answers[method + ' ' + url];
	if (answer === 'missing') return { error: new Error('spawn gh ENOENT') };
	if (answer === 'refused') return { status: 1, stdout: '', stderr: 'HTTP 403\\n' };
	const text = answer === undefined ? '\\n' : JSON.stringify(answer);
	// Like the real call, text comes back as text only when an encoding is asked for.
	const read = (value) => (options.encoding ? value : Buffer.from(value));
	return { status: 0, stdout: read(text), stderr: read('') };
};
`
	);
	return file;
}

/** Runs the command and returns what it printed and every call it made. */
function run(args, answers = {}, env = { GITHUB_REPOSITORY: REPOSITORY }) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'labels-'));
	try {
		const table = path.join(folder, 'answers.json');
		const calls = path.join(folder, 'calls.jsonl');
		fs.writeFileSync(table, JSON.stringify(answers));
		fs.writeFileSync(calls, '');
		const clean = { ...process.env, PLANTED_ANSWERS: table, PLANTED_CALLS: calls };
		delete clean.GITHUB_REPOSITORY;
		const done = spawnSync(process.execPath, ['--require', ghStub(folder), SCRIPT, ...args], {
			encoding: 'utf8',
			env: { ...clean, ...env }
		});
		return {
			status: done.status,
			stdout: done.stdout,
			stderr: done.stderr,
			calls: fs.readFileSync(calls, 'utf8').split('\n').filter(Boolean).map(JSON.parse)
		};
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

const page = (url, number) => `GET ${url}?per_page=100&page=${number}`;

function syncCreatesAndCorrects() {
	const [first, second, ...rest] = wanted;
	const existing = [
		{ ...first, name: first.name.toUpperCase(), color: '000000' },
		{ ...second, description: null },
		...rest.slice(1),
		{ name: 'kept by hand', color: 'ffffff', description: '' }
	];
	// A full first page makes the command ask for the next one.
	const filler = Array.from({ length: 100 }, (_, i) => ({ name: `other ${i}`, color: 'f' }));
	const done = run(['sync'], {
		[page(`${ROOT}/labels`, 1)]: filler,
		[page(`${ROOT}/labels`, 2)]: existing
	});
	assert.equal(done.status, 0, done.stderr);
	assert.equal(done.stdout, 'labels: 1 created, 2 corrected\n');
	const patch = ({ name, color, description }) => ({
		method: 'PATCH',
		url: `${ROOT}/labels/${encodeURIComponent(name)}`,
		body: { color, description }
	});
	assert.deepEqual(done.calls, [
		{ method: 'GET', url: `${ROOT}/labels?per_page=100&page=1` },
		{ method: 'GET', url: `${ROOT}/labels?per_page=100&page=2` },
		{ method: 'POST', url: `${ROOT}/labels`, body: rest[0] },
		patch(first),
		patch(second)
	]);
}

function pullRequestKeepsOtherLabels() {
	const [module] = loadModules();
	const done = run(['pull-request', '12'], {
		[page(`${ROOT}/pulls/12/files`, 1)]: [{ filename: `${module.dir}/planted.txt` }],
		[page(`${ROOT}/issues/12/labels`, 1)]: [{ name: 'bug' }, { name: `${prefix}gone` }]
	});
	assert.equal(done.status, 0, done.stderr);
	assert.equal(done.stdout, `pull request 12: bug, ${prefix}${module.name}\n`);
	assert.deepEqual(done.calls.at(-1), {
		method: 'PUT',
		url: `${ROOT}/issues/12/labels`,
		body: { labels: ['bug', prefix + module.name] }
	});
	const empty = run(['pull-request', '3'], {
		[page(`${ROOT}/pulls/3/files`, 1)]: [],
		[page(`${ROOT}/issues/3/labels`, 1)]: []
	});
	assert.equal(empty.stdout, 'pull request 3: no label\n');
}

function issueTakesTheNamedModule() {
	const [module] = loadModules();
	const read = `GET ${ROOT}/issues/7`;
	const named = run(['issue', '7'], {
		[read]: { body: `### ${Labels.MODULE_HEADING}\r\n\r\n  ${module.name}  \r\n` }
	});
	assert.equal(named.stdout, `issue 7: ${prefix}${module.name}\n`);
	assert.deepEqual(named.calls, [
		{ method: 'GET', url: `${ROOT}/issues/7` },
		{
			method: 'POST',
			url: `${ROOT}/issues/7/labels`,
			body: { labels: [prefix + module.name] }
		}
	]);
	// A body that only writes the name, outside the form's heading, names nothing.
	const unnamed = run(['issue', '7'], { [read]: { body: module.name } });
	assert.equal(unnamed.status, 0, unnamed.stderr);
	assert.equal(unnamed.stdout, 'issue 7: names no module\n');
	assert.equal(unnamed.calls.length, 1);
}

function refusals() {
	const refused = (done, message) => {
		assert.equal(done.status, 1, done.stdout);
		assert.match(done.stderr, message);
		assert.equal(done.stdout, '');
	};
	refused(run(['sync'], {}, {}), /GITHUB_REPOSITORY is not set/);
	for (const repository of ['', 'alone', 'a/b/c', 'a b/c', 'a/b c']) {
		const done = run(['sync'], {}, { GITHUB_REPOSITORY: repository });
		refused(done, /GITHUB_REPOSITORY is not set/);
		assert.deepEqual(done.calls, []);
	}
	for (const number of [undefined, '', '0', '-1', '1a', 'a1', '1/labels']) {
		const done = run(['pull-request', ...(number === undefined ? [] : [number])]);
		refused(done, /usage: sync \| pull-request <number> \| issue <number>/);
		assert.deepEqual(done.calls, []);
	}
	refused(run(['prune', '1']), /unknown command prune/);
	const list = page(`${ROOT}/labels`, 1);
	refused(
		run(['sync'], { [list]: 'refused' }),
		new RegExp(`gh api GET ${ROOT}/labels\\?per_page=100&page=1: HTTP 403\\n`)
	);
	refused(run(['sync'], { [list]: 'missing' }), /spawn gh ENOENT/);
}

function plansReadTheirEdges() {
	const modules = [{ name: 'one', dir: 'tree/one' }];
	assert.ok(
		known.some(({ dir }) => dir === path.posix.dirname(repoPaths.rel('ergoptia.docs'))),
		'the application has its label'
	);
	const long = 'd'.repeat(Labels.DESCRIPTION_MAX);
	const [label] = Labels.wantedLabels(
		{ general: [], module: { prefix: 'm: ', color: 'c', description: `{dir} ${long}` } },
		modules
	);
	// GitHub refuses a description over 100 characters.
	assert.equal(label.description, `tree/one ${long}`.slice(0, 100));
	const heading = `### ${Labels.MODULE_HEADING}`;
	assert.equal(Labels.areaOfIssue(`${heading}\none`, modules), 'one');
	assert.equal(Labels.areaOfIssue('intro\n\none', modules), null, 'no form heading, no module');
	const bare = { name: 'one', color: 'c', description: '' };
	assert.deepEqual(Labels.planSync([{ ...bare, description: null }], [bare]), {
		create: [],
		update: []
	});
	const nested = [...modules, { name: 'two', dir: 'tree/one/two' }];
	assert.deepEqual(Labels.areasOfFiles(['tree/one/two/x', 'tree/one/x'], nested), ['one', 'two']);
	assert.deepEqual(Labels.areasOfFiles(['tree/one', 'tree/oneself/x'], nested), []);
	assert.equal(Labels.MODULE_HEADING, 'Module');
}

syncCreatesAndCorrects();
pullRequestKeepsOtherLabels();
issueTakesTheNamedModule();
refusals();
plansReadTheirEdges();
console.log('PASS repository labels: the calls the Labels workflow makes and what stops it');
