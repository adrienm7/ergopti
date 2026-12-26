// tools/test/test-ci-download-policy.cjs

/**
 * ==============================================================================
 * MODULE: Download Site Policy Tests
 * DESCRIPTION:
 * Holds every policy the download gate refuses, what it reports on planted
 * sources, and the command the pipeline runs.
 *
 * ROOT CAUSE ENCODED:
 * The gate was tested on the repository's own policy, so a malformed entry or a
 * silent command could not be seen.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Gate = require('../ci/security/download-sites.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/security/download-sites.cjs');
const OSES = ['windows', 'macos', 'linux'];
const base = () => ({
	schema: 1,
	primitives: [{ id: 'get', pattern: 'GET', why: 'downloads' }],
	sites: [{ path: 's', trigger: 'consent', guard: 'ask', why: 'w', counts: { get: 1 } }],
	ai_off: OSES.map((name) => ({ os: name, path: `${name}.boot`, pattern: 'off', why: 'boot' })),
	default_ai: { path: 'defaults', key: 'ai' }
});

/** Each change makes a policy the gate refuses, with its message. */
const REFUSED = [
	[/schema 1 expected/, (p) => (p.schema = 2)],
	[/primitives must be a nonempty array/, (p) => (p.primitives = {})],
	[/primitives must be a nonempty array/, (p) => (p.primitives = [])],
	[/primitive id 1 is missing or repeated/, (p) => (p.primitives[0].id = 1)],
	[/primitive id get is missing or repeated/, (p) => p.primitives.push(p.primitives[0])],
	[/primitive get needs its why/, (p) => (p.primitives[0].why = '')],
	[/primitive get needs its why/, (p) => delete p.primitives[0].why],
	[/site path 1 is missing or repeated/, (p) => (p.sites[0].path = 1)],
	[/site path s is missing or repeated/, (p) => p.sites.push(p.sites[0])],
	[/s needs the guard/, (p) => (p.sites[0].guard = 1)],
	[/s needs its why/, (p) => (p.sites[0].why = '')],
	[/s needs its why/, (p) => (p.sites[0].why = 1)],
	[/s needs its counts/, (p) => delete p.sites[0].counts],
	[/s needs its counts/, (p) => (p.sites[0].counts = 1)],
	[/s counts put=1 is invalid/, (p) => (p.sites[0].counts = { put: 1 })],
	[/s counts get=1\.5 is invalid/, (p) => (p.sites[0].counts = { get: 1.5 })],
	[/s counts get=0 is invalid/, (p) => (p.sites[0].counts = { get: 0 })],
	[/needs path, pattern and why/, (p) => (p.ai_off[0].path = 1)],
	[/needs path, pattern and why/, (p) => (p.ai_off[0].pattern = 1)],
	[/needs path, pattern and why/, (p) => delete p.ai_off[0].why],
	[/no boot gate for windows/, (p) => delete p.ai_off],
	[/default_ai must name/, (p) => delete p.default_ai],
	[/default_ai must name/, (p) => (p.default_ai.path = 1)],
	[/default_ai must name/, (p) => delete p.default_ai.key]
];

function aMalformedPolicyIsRefused() {
	assert.throws(() => Gate.validatePolicy(null), /schema 1 expected/);
	for (const [message, change] of REFUSED) {
		const policy = base();
		change(policy);
		assert.throws(() => Gate.validatePolicy(policy), message, String(change));
	}
	const empty = base();
	delete empty.sites;
	assert.deepEqual(Gate.validatePolicy(empty).sites, []);
}

function theReportNamesEachViolation() {
	const policy = Gate.validatePolicy(base());
	const clean = {
		s: 'ask GET',
		'windows.boot': 'off',
		'macos.boot': 'off',
		'linux.boot': 'off',
		defaults: '{"ai":false}'
	};
	const run = (more, files = ['s', 'gone', 'quiet'], given = policy) =>
		Gate.check(given, files, (file) => ({ quiet: 'x', ...clean, ...more })[file] ?? null);
	assert.deepEqual(run({}), { errors: [], found: { s: { get: 1 } } });
	assert.deepEqual(run({ s: 'ask GET GET' }).errors, [
		's: get occurs 2 times, registered 1; review the site and update its entry'
	]);
	assert.deepEqual(run({ s: 'ask' }).errors, [
		's: get occurs 0 times, registered 1; review the site and update its entry'
	]);
	// A primitive on one side only counts as none on the other.
	const two = base();
	two.primitives.push({ id: 'put', pattern: 'PUT', why: 'uploads' });
	const unlisted = Gate.validatePolicy(two);
	assert.deepEqual(run({ s: 'ask GET PUT' }, ['s'], unlisted).errors, [
		's: put occurs 1 times, registered 0; review the site and update its entry'
	]);
	two.sites[0].counts.put = 1;
	assert.deepEqual(run({}, ['s'], Gate.validatePolicy(two)).errors, [
		's: put occurs 0 times, registered 1; review the site and update its entry'
	]);
	assert.deepEqual(run({ s: 'GET' }).errors, ['s: its consent guard /ask/ is missing from s']);
	const apart = base();
	apart.sites[0].guard_path = 'g';
	const elsewhere = Gate.validatePolicy(apart);
	assert.deepEqual(run({ s: 'GET', g: 'ask' }, ['s'], elsewhere).errors, []);
	for (const g of [null, 'no'])
		assert.deepEqual(run({ g }, ['s'], elsewhere).errors, [
			's: its consent guard /ask/ is missing from g'
		]);
	assert.deepEqual(run({ 'macos.boot': null, 'linux.boot': 'on' }).errors, [
		'macos.boot (macos): the AI-off boot gate /off/ is missing: boot',
		'linux.boot (linux): the AI-off boot gate /off/ is missing: boot'
	]);
	for (const [defaults, found] of [
		['{"ai":true}', 'true'],
		['{"ai":0}', '0'],
		['not json', 'undefined'],
		[null, 'undefined']
	])
		assert.deepEqual(run({ defaults }).errors, [
			`defaults: ai must default to false (found ${found})`
		]);
	const text = policy.primitives;
	assert.deepEqual(Gate.countPrimitives(text, 'GETGET'), { get: 2 });
	assert.deepEqual(Gate.countPrimitives(text, 'GETGET'), { get: 2 }, 'the same twice');
	assert.deepEqual(Gate.countPrimitives(text, ''), {});
}

function theCheckoutIsReadFromItsRoot() {
	assert.equal(Gate.readRepo('no/such/file'), null);
	assert.ok(Gate.readRepo('package.json').startsWith('{'));
	const sources = Gate.listSources();
	assert.ok(sources.length > 0 && !sources.includes(''));
	assert.ok(sources.every((file) => /\.(lua|ahk|ps1|sh|py|swift|cs)$/.test(file)));
	assert.ok(!sources.some((file) => /\/(tests|Tests|testdata)\//.test(file)));
}

function theCommandPrintsAndFails(work) {
	const registered = JSON.parse(fs.readFileSync(Gate.POLICY_PATH, 'utf8'));
	const run = (args = [], stub) =>
		spawnSync(process.execPath, [...(stub ? ['--require', stub] : []), SCRIPT, ...args], {
			encoding: 'utf8'
		});
	const summary = `download-sites: ${registered.sites.length} registered download sites, ${registered.ai_off.length} AI-off boot gates, AI disabled by default.\n`;
	const quiet = run();
	assert.equal(quiet.status, 0, quiet.stderr);
	assert.equal(quiet.stdout, summary);
	const listed = run(['--list']);
	assert.ok(listed.stdout.endsWith(summary));
	const lines = listed.stdout.slice(0, -summary.length).trim().split('\n');
	assert.ok(lines.length >= registered.sites.length / 2, String(lines.length));
	for (const line of lines) assert.match(line, /^\S+ \{"\w+":\d+/);
	const stub = path.join(work, 'policy.cjs');
	const strict = { ...registered, sites: [] };
	fs.writeFileSync(
		stub,
		`const fs = require('node:fs');
const read = fs.readFileSync;
fs.readFileSync = (file, ...more) =>
	file === ${JSON.stringify(Gate.POLICY_PATH)}
		? ${JSON.stringify(JSON.stringify(strict))}
		: read(file, ...more);
`
	);
	const failed = run([], stub);
	assert.equal(failed.status, 1);
	assert.equal(failed.stdout, '');
	assert.match(failed.stderr, /^FAIL \S+: unregistered download site /);
	assert.equal(failed.stderr.match(/^FAIL /gm).length, lines.length);
	// One single violation is enough to fail.
	const gate = { os: 'linux', path: 'package.json', pattern: 'never-there', why: 'boot' };
	const one = { ...registered, ai_off: [...registered.ai_off, gate] };
	fs.writeFileSync(
		stub,
		fs
			.readFileSync(stub, 'utf8')
			.replace(JSON.stringify(JSON.stringify(strict)), JSON.stringify(JSON.stringify(one)))
	);
	const single = run([], stub);
	assert.equal(single.status, 1, single.stdout);
	assert.equal(
		single.stderr,
		'FAIL package.json (linux): the AI-off boot gate /never-there/ is missing: boot\n'
	);
	assertSilentImport(SCRIPT);
}

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'download-policy-'));
try {
	aMalformedPolicyIsRefused();
	theReportNamesEachViolation();
	theCheckoutIsReadFromItsRoot();
	theCommandPrintsAndFails(work);
	console.log('PASS download site policy: its refusals, its report and its command');
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
