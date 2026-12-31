// tools/test/test-ci-advisories.cjs

/**
 * ==============================================================================
 * MODULE: Advisory Check Tests
 * DESCRIPTION:
 * Holds the daily advisory check on a planted osv.dev: what it reads from each
 * lock file, what it asks, which answers touch a pinned version, and that any
 * answer it cannot trust fails the run.
 *
 * ROOT CAUSE ENCODED:
 * Only the verdict on ready records had tests, so a lock reader or a query that
 * found nothing could leave the check green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Advisories = require('../ci/security/check-advisories.cjs');
const identifiers = require('../lib/product/identifiers.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/security/check-advisories.cjs');

function eachLockGivesItsRegistryPackages() {
	const packages = {
		'': { name: 'root', version: '1.0.0' },
		'node_modules/a': { version: '1.0.0' },
		'node_modules/b/node_modules/@s/c': { version: '2.0.0' },
		'node_modules/aliased': { name: 'real', version: '3.0.0' },
		'node_modules/linked': { version: '1.0.0', link: true },
		'node_modules/unversioned': {},
		'workspace/d': { version: '1.0.0' }
	};
	assert.deepEqual(Advisories.npmPackages(JSON.stringify({ packages })), [
		['a', '1.0.0'],
		['@s/c', '2.0.0'],
		['real', '3.0.0']
	]);
	const uv = [
		'[[package]]\nname = "kept"\nversion = "1.0"\nsource = { registry = "x" }',
		'[[package]]\nname = "local"\nversion = "1.0"\nsource = { virtual = "." }'
	].join('\n');
	assert.deepEqual(Advisories.uvPackages(uv), [['kept', '1.0']]);
	const pins = [
		{ location: 'https://host.example/one/two.git', state: { version: '1.2.3' } },
		{ location: 'ssh://host.example/https://x.git.d', state: { version: '4' } },
		{ location: 'https://host.example/branch', state: { branch: 'main' } }
	];
	assert.deepEqual(Advisories.swiftPackages(JSON.stringify({ pins })), [
		['host.example/one/two', '1.2.3'],
		['ssh://host.example/https://x.git.d', '4']
	]);
}

function thePinsAreThoseOfTheRepository() {
	const pins = Advisories.pinnedDependencies();
	const keys = pins.map(({ ecosystem, name, version }) => `${ecosystem} ${name} ${version}`);
	assert.equal(new Set(keys).size, keys.length, 'each dependency once');
	assert.ok(
		pins.some(({ files }) => files.length > 1),
		'with every file that pins it'
	);
	const named = (name) => pins.find((pin) => pin.name === name);
	const data = (name) => JSON.parse(fs.readFileSync(path.join(repoPaths.REPO_ROOT, name), 'utf8'));
	const go = repoPaths.rel('ai', 'data', 'managed_ollama_runtime.json');
	assert.deepEqual(named('stdlib'), {
		ecosystem: 'Go',
		name: 'stdlib',
		version: data(go).go_version.replace(/^go/, ''),
		files: [go]
	});
	assert.match(named('stdlib').version, /^\d/);
	const python = data(repoPaths.rel('ai', 'data', 'managed_python_release.json'));
	const [{ major, minor, patch }] = Object.values(python.downloads);
	assert.equal(named('python').version, `${major}.${minor}.${patch}`);
	assert.equal(named('python').ecosystem, 'Bitnami');
	assert.equal(named('uv').version, python.uv_release);
	const ollama = data(repoPaths.rel('ai', 'data', 'ollama_release.json'));
	assert.equal(named(`${identifiers.hosts.github}/ollama/ollama`).version, ollama.version);
	for (const [name, ecosystem] of [
		['sqlite', 'Bitnami'],
		['Microsoft.Web.WebView2', 'NuGet']
	]) {
		assert.equal(named(name).ecosystem, ecosystem);
		assert.match(named(name).version, /^\d+(\.\d+)+$/, name);
	}
	assert.equal(named(`${identifiers.hosts.github}/ollama/ollama`).ecosystem, 'Go');
	assert.equal(named('uv').ecosystem, 'PyPI');
	const locked = pins.filter(({ files }) => files.some((file) => file.endsWith('uv.lock')));
	assert.ok(locked.length > 0 && locked.every(({ ecosystem }) => ecosystem === 'PyPI'));
}

/** The registry each kind of file names, and only the workflows among the YAML files. */
function eachFileIsReadForItsRegistry() {
	const reads = [];
	const real = fs.readFileSync;
	fs.readFileSync = (file, ...more) => {
		reads.push(path.relative(repoPaths.REPO_ROOT, String(file)).split(path.sep).join('/'));
		return real(file, ...more);
	};
	let pins;
	try {
		pins = Advisories.pinnedDependencies();
	} finally {
		fs.readFileSync = real;
	}
	for (const [ending, ecosystem] of [
		['package-lock.json', 'npm'],
		['vendor-manifest.json', 'npm'],
		['.yml', 'PyPI']
	]) {
		const held = pins.filter(({ files }) => files.some((file) => file.endsWith(ending)));
		assert.ok(held.length > 0, ending);
		assert.deepEqual([...new Set(held.map((pin) => pin.ecosystem))], [ecosystem], ending);
	}
	const workflows = reads.filter((file) => file.endsWith('.yml'));
	assert.ok(workflows.length > 0);
	const github = repoPaths.rel('github') + '/';
	assert.deepEqual(
		workflows.filter((file) => !file.startsWith(github)),
		[]
	);
}

/** A shipped binary without a version in its resources cannot be checked. */
function aBinaryWithoutItsVersionIsRefused() {
	const real = fs.readFileSync;
	fs.readFileSync = (file, ...more) =>
		String(file).endsWith('sqlite3.dll') ? Buffer.from('no version') : real(file, ...more);
	try {
		assert.throws(() => Advisories.pinnedDependencies(), /sqlite3\.dll carries no product version/);
	} finally {
		fs.readFileSync = real;
	}
}

/** Answers osv.dev from a table, and keeps what was asked. */
async function asked(pins, answers) {
	const calls = [];
	const real = global.fetch;
	global.fetch = async (url, { method, body }) => {
		const route = url.replace('https://api.osv.dev/v1/', '');
		calls.push({ route, method, body: body && JSON.parse(body) });
		const answer = typeof answers === 'function' ? answers(route, body) : answers[route];
		if (typeof answer === 'number') return { ok: false, status: answer };
		return { ok: true, json: async () => answer };
	};
	try {
		return { found: await Advisories.advisoriesOf(pins), calls };
	} finally {
		global.fetch = real;
	}
}

const pin = (name, version, ecosystem = 'PyPI') => ({ ecosystem, name, version, files: ['lock'] });
const range = (name, ...events) => ({ package: { name }, ranges: [{ events }] });

async function theAnswersBecomeRecords() {
	const pins = [pin('a', '1.0'), pin('gone', '1.0'), pin('lib', '1.5', 'Go')];
	const { found, calls } = await asked(pins, {
		querybatch: {
			results: [
				{ vulns: [{ id: 'PY-1' }, { id: 'PY-2' }] },
				{},
				{ vulns: [{ id: 'GO-1' }, { id: 'GO-2' }] }
			]
		},
		'vulns/PY-1': {
			affected: [
				range('a', { introduced: '0' }, { fixed: '2.0' }),
				range('other', { fixed: '9' }),
				{ ranges: [] },
				{ package: { name: 'a' } }
			]
		},
		'vulns/PY-2': { withdrawn: '2026-01-01', aliases: ['GHSA-w'] },
		'vulns/GO-1': { aliases: ['CVE-1', 'GHSA-x'] },
		'vulns/GHSA-x': { affected: [range('lib', { last_affected: '1.4' })] },
		'vulns/GO-2': {}
	});
	assert.deepEqual(found, [
		{ ...pins[0], id: 'PY-1', fixed: ['2.0'], lastAffected: [] },
		{ ...pins[2], id: 'GO-2', fixed: [], lastAffected: [] }
	]);
	assert.deepEqual(calls[0], {
		route: 'querybatch',
		method: 'POST',
		body: {
			queries: pins.map(({ ecosystem, name, version }) => ({
				package: { ecosystem, name },
				version
			}))
		}
	});
	assert.deepEqual(
		calls.slice(1).map(({ route, method, body }) => [route, method, body]),
		['PY-1', 'PY-2', 'GO-1', 'GHSA-x', 'GO-2'].map((id) => [`vulns/${id}`, 'GET', undefined])
	);
}

async function anAnswerItCannotTrustFails() {
	const pins = [pin('a', '1.0')];
	await assert.rejects(asked(pins, { querybatch: 503 }), /osv\.dev answered 503 to querybatch/);
	await assert.rejects(asked(pins, { querybatch: { results: [] } }), /left queries unanswered/);
	await assert.rejects(
		asked(pins, { querybatch: { results: [{ next_page_token: 't' }] } }),
		/Too many advisories for a/
	);
	assert.deepEqual((await asked([], {})).calls, [], 'nothing pinned, nothing asked');
	const full = Array.from({ length: 1000 }, (_, i) => pin(`p${i}`, '1'));
	const whole = await asked(full, (route, body) => ({
		results: JSON.parse(body).queries.map(() => ({}))
	}));
	assert.equal(whole.calls.length, 1);
	// A batch takes a thousand queries, and the rest go in the next.
	const many = Array.from({ length: 1001 }, (_, i) => pin(`p${i}`, '1'));
	const { calls } = await asked(many, (route, body) => ({
		results: JSON.parse(body).queries.map(() => ({}))
	}));
	assert.deepEqual(
		calls.map(({ body }) => body.queries.length),
		[1000, 1]
	);
}

function theVerdictNamesWhatToDo() {
	const one = { ...pin('a', '1'), files: ['x', 'y'], id: 'I', fixed: ['2', '3'] };
	const entry = { id: 'I', ecosystem: 'PyPI', package: 'a' };
	assert.deepEqual(Advisories.judge([one], []), ['I: a 1 (x, y), fixed in 2, 3']);
	assert.deepEqual(Advisories.judge([one], [entry]), [
		'I: a 1 (x, y) is accepted, but 2, 3 fixes it: update'
	]);
	// An entry explains its own package of its own ecosystem, and nothing else.
	const open = { ...one, fixed: [] };
	for (const other of [{ id: 'J' }, { ecosystem: 'npm' }, { package: 'b' }]) {
		const problems = Advisories.judge([open], [{ ...entry, ...other }]);
		assert.equal(problems.length, 2, JSON.stringify(other));
	}
}

/** Writes the preload that stands for osv.dev: each ecosystem and name it is given is touched. */
function plantOsv(file, touched, status = 200) {
	fs.writeFileSync(
		file,
		`const touched = ${JSON.stringify(touched)};
global.fetch = async (url, { body }) => ({
	ok: ${status === 200},
	status: ${status},
	json: async () => {
		if (!url.endsWith('querybatch')) return {};
		const done = new Set();
		return {
			results: JSON.parse(body).queries.map(({ package: { ecosystem, name } }) => {
				const vulns = touched.filter(
					(one) => one.ecosystem === ecosystem && one.package === name && !done.has(one.id)
				);
				vulns.forEach((one) => done.add(one.id));
				return { vulns };
			})
		};
	}
});
`
	);
}

/** The command on the real pins, its osv.dev answering from a preload. */
function theCommandFailsOnWhatNobodyExplained() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'advisories-'));
	try {
		const stub = path.join(work, 'fetch.cjs');
		const run = (touched, status) => {
			plantOsv(stub, touched, status);
			return spawnSync(process.execPath, ['--require', stub, SCRIPT], { encoding: 'utf8' });
		};
		const register = JSON.parse(fs.readFileSync(Advisories.REGISTER, 'utf8')).advisories;
		const explained = run(register);
		assert.equal(explained.status, 0, explained.stderr);
		assert.match(
			explained.stdout,
			new RegExp(
				`^\\[OK\\] \\d+ pinned dependencies, ${register.length} accepted advisory without a fix\\.\\n$`
			)
		);
		const uv = { id: 'X-1', ecosystem: 'PyPI', package: 'uv' };
		const red = run([...register, uv]);
		assert.equal(red.status, 1, red.stderr);
		assert.match(red.stderr, /^\[FAIL\] X-1: uv .*, no fixed release\n$/);
		assert.equal(red.stdout, '');
		const down = run([], 502);
		assert.equal(down.status, 1);
		assert.match(down.stderr, /osv\.dev answered 502 to querybatch/);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

process.exitCode = 1;
(async () => {
	eachLockGivesItsRegistryPackages();
	thePinsAreThoseOfTheRepository();
	eachFileIsReadForItsRegistry();
	aBinaryWithoutItsVersionIsRefused();
	theVerdictNamesWhatToDo();
	await theAnswersBecomeRecords();
	await anAnswerItCannotTrustFails();
	theCommandFailsOnWhatNobodyExplained();
	assertSilentImport(SCRIPT);
	console.log('PASS advisory check: what it reads, what it asks and what fails it');
	process.exitCode = 0;
})().catch((error) => {
	console.error(error);
});
