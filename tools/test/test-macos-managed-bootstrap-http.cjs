// tools/test/test-macos-managed-bootstrap-http.cjs

/** Receive actual pinned bootstrap publication and redirect controls. */
'use strict';

const { expand: repoPath } = require('#paths');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { pythonExecutable } = require('../lib/host/python.cjs');

// Generated authority checks are portable, including Windows.
function receiveNativeHTTPFailureStages() {
	// {tools.test}/test-native-http-failure-stages.cjs
	// Independent closed protocol inventory and deterministic span repair.
	'use strict';
	const assert = require('node:assert/strict');
	const fs = require('node:fs');
	const path = require('node:path');
	const ROOT = path.resolve(__dirname, '../..');
	const {
		render,
		rewrite,
		OUTPUTS
	} = require('../codegen/network/codegen-native-http-failure-stages.cjs');
	const authority = fs.readFileSync(
		path.join(ROOT, repoPath('{ergoptia.shared}/core/network/data/native_http_failure_stages.json'))
	);
	const expected = [
		['policyLoad', 'native_policy_load', ['unavailable']],
		['selectionBound', 'native_selection_bound', ['unavailable']],
		['proxyLookup', 'native_proxy_lookup', ['unavailable']],
		['proxyBudget', 'native_proxy_budget', ['unavailable']],
		['proxyCandidates', 'native_proxy_candidates', ['unavailable']],
		['pacDownload', 'native_pac_download', ['unavailable']],
		['pacEvaluation', 'native_pac_evaluation', ['unavailable']],
		['proxyRoutes', 'native_proxy_routes', ['unavailable']],
		['wpadDiscovery', 'native_wpad_discovery', ['unavailable']],
		['proxyDictionary', 'native_proxy_dictionary', ['proxy']],
		['routeEmpty', 'native_route_empty', ['unavailable']],
		['certificateLoad', 'native_certificate_load', ['certificate']],
		['lookupDeadline', 'native_lookup_deadline', ['deadline']],
		['dispatchDeadline', 'native_dispatch_deadline', ['deadline']],
		[
			'sessionTerminal',
			'native_session_terminal',
			[
				'deadline',
				'cancelled',
				'offline',
				'certificate',
				'proxy',
				'connect',
				'unavailable',
				'protocol',
				'content_encoding'
			]
		]
	];
	let checks = 0;
	function check(name, callback) {
		callback();
		checks += 1;
		process.stdout.write(`PASS ${name}\n`);
	}
	check('one independent nine-stage vocabulary with exact reason pairs', () => {
		const rows = JSON.parse(authority).stages;
		assert.deepEqual(
			rows.map((row) => [row.symbol, row.code, row.reasons]),
			expected
		);
	});
	const rendered = render(authority);
	for (const [name, relative] of Object.entries(OUTPUTS)) {
		const actual = fs.readFileSync(path.join(ROOT, relative), 'utf8');
		check(`${name} actual generated span is current`, () => {
			assert.equal(rewrite(actual, name, rendered[name]), actual);
		});
		check(`${name} damaged stage repairs deterministically without changing owner body`, () => {
			const damaged = actual.replace('native_policy_load', 'native_unapproved_private_stage');
			assert.notEqual(damaged, actual);
			assert.equal(rewrite(damaged, name, rendered[name]), actual);
		});
		check(`${name} missing duplicated or reversed generation boundaries refuse`, () => {
			assert.throws(() =>
				rewrite('original source without generated stages', name, rendered[name])
			);
			const comment = name === 'python' ? '#' : '//';
			const begin = `${comment} BEGIN GENERATED NATIVE HTTP FAILURE STAGES\n`;
			const end = `${comment} END GENERATED NATIVE HTTP FAILURE STAGES\n`;
			assert.throws(() => rewrite(begin + actual, name, rendered[name]));
			assert.throws(() => rewrite(end + begin, name, rendered[name]));
		});
	}
	const mutate = (callback) => {
		const value = JSON.parse(authority);
		callback(value);
		return Buffer.from(JSON.stringify(value));
	};
	for (const [name, payload] of [
		[
			'duplicate top-level field',
			Buffer.from(
				authority
					.toString()
					.replace('"schema_version": 1', '"schema_version": 1, "schema_version": 1')
			)
		],
		[
			'escaped duplicate field',
			Buffer.from(
				authority
					.toString()
					.replace('"schema_version": 1', '"schema_version": 1, "schema_versi\\u006fn": 1')
			)
		],
		['non-UTF8 input', Buffer.from([0xff])],
		['repeated stage', mutate((value) => value.stages.push(value.stages[0]))],
		[
			'successful reason in failed vocabulary',
			mutate((value) => (value.stages[0].reasons = ['complete']))
		],
		['non-string symbol', mutate((value) => (value.stages[0].symbol = true))],
		['unknown row field', mutate((value) => (value.stages[0].rawException = 'private-secret'))],
		[
			'repeated reason',
			mutate((value) => (value.stages[0].reasons = ['unavailable', 'unavailable']))
		]
	])
		check(`closed authority rejects ${name}`, () => assert.throws(() => render(payload)));
	process.stdout.write(`${checks} passed, 0 failed\n`);
}
receiveNativeHTTPFailureStages();

if (process.platform === 'win32') {
	console.log(
		'[DEFERRED] POSIX exclusive bootstrap publication runs in Core / js on Ubuntu and native macOS CI; not executed on Windows.'
	);
	process.exit(0);
}
const result = spawnSync(
	pythonExecutable(),
	[repoPath('{tools.test}/macos_managed_bootstrap_http_test.py')],
	{
		cwd: path.resolve(__dirname, '../..'),
		encoding: 'utf8',
		timeout: HANG_BOUND_MS
	}
);
assert.equal(result.error, undefined, 'the bootstrap receiver must start');
assert.equal(result.signal, null, 'the bootstrap receiver must close within its bound');
assert.equal(result.status, 0, result.stderr || result.stdout);
assert.match(result.stderr, /Ran 34 tests in/);
assert.match(result.stderr, /\bOK\b/);
assert.doesNotMatch(result.stderr, /skipped=/);
process.stdout.write(result.stdout);
process.stdout.write(result.stderr);

const coldReceipt = spawnSync(
	pythonExecutable(),
	[repoPath('{tools}/diagnostics/macos/launch/tests/macos_cold_bootstrap_test.py')],
	{ cwd: path.resolve(__dirname, '../..'), encoding: 'utf8', timeout: HANG_BOUND_MS }
);
assert.equal(coldReceipt.error, undefined, 'the independent cold receipt receiver must start');
assert.equal(coldReceipt.signal, null, 'the independent cold receipt receiver must retire');
assert.equal(coldReceipt.status, 0, coldReceipt.stderr || coldReceipt.stdout);
assert.match(coldReceipt.stderr, /Ran 13 tests in/);
assert.match(coldReceipt.stderr, /\bOK\b/);
assert.doesNotMatch(coldReceipt.stderr, /skipped=/);
process.stdout.write(coldReceipt.stdout);
process.stdout.write(coldReceipt.stderr);

// (retired-stock-cold-ollama-lane) The stock installer's cold lane is retired: no
// product path calls ollama_deps_checker.install_for_selection() since
// bc09e4584c, so no CI receiver may drive it and prove a path users never take.
for (const name of fs.readdirSync(path.resolve(__dirname, '../diagnostics'), {
	recursive: true
})) {
	if (!/\.(lua|py)$/.test(name)) continue;
	const text = fs.readFileSync(path.resolve(__dirname, '../diagnostics', name), 'utf8');
	assert(
		!(/ollama_deps_checker/.test(text) && /\.install_for_selection\(/.test(text)),
		`${repoPath('{tools}')}/diagnostics/${name} drives the stock Ollama installer no product path calls`
	);
}

// The receiver gains a case with each new network field check: the count is
// read from its own test methods, so a case that stops running still fails.
const FAILURE_STAGES_TEST = repoPath('{tools.test}/macos_native_http_failure_stage_test.py');
const failureStageCases = (
	fs
		.readFileSync(path.resolve(__dirname, '../..', FAILURE_STAGES_TEST), 'utf8')
		.match(/^ {4}def test_\w+\(self\):/gm) || []
).length;
assert.ok(failureStageCases > 0, `${FAILURE_STAGES_TEST} declares no test method`);
const failureStages = spawnSync(pythonExecutable(), [FAILURE_STAGES_TEST], {
	cwd: path.resolve(__dirname, '../..'),
	encoding: 'utf8',
	timeout: HANG_BOUND_MS
});
assert.equal(failureStages.error, undefined, 'the failed-frame stage receiver must start');
assert.equal(failureStages.signal, null, 'the failed-frame stage receiver must retire');
assert.equal(failureStages.status, 0, failureStages.stderr || failureStages.stdout);
assert.match(failureStages.stderr, new RegExp(`Ran ${failureStageCases} tests? in`));
assert.match(failureStages.stderr, /\bOK\b/);
assert.doesNotMatch(failureStages.stderr, /skipped=/);
process.stdout.write(failureStages.stdout);
process.stdout.write(failureStages.stderr);

// MLX has separate owners from the reserved Ollama bootstrap. Execute both
// unchanged production function bodies with real filesystem/process signals.
const mlxWorkspaces = spawnSync(
	pythonExecutable(),
	[repoPath('{tools.test}/macos_mlx_bootstrap_workspace_test.py')],
	{ cwd: path.resolve(__dirname, '../..'), encoding: 'utf8', timeout: HANG_BOUND_MS }
);
assert.equal(mlxWorkspaces.error, undefined, 'the MLX workspace receiver must start');
assert.equal(mlxWorkspaces.signal, null, 'the MLX workspace receiver must retire');
assert.equal(mlxWorkspaces.status, 0, mlxWorkspaces.stderr || mlxWorkspaces.stdout);
assert.match(mlxWorkspaces.stderr, /Ran 5 tests in/);
assert.match(mlxWorkspaces.stderr, /\bOK\b/);
assert.doesNotMatch(mlxWorkspaces.stderr, /skipped=/);
const expectedWorkspaceCases = [
	'uv block 15',
	'uv group_block 15',
	'python group_block 15',
	'uv block 2',
	'uv block 1',
	'python block 15',
	'python block 2',
	'python block 1',
	'uv success 0',
	'uv failure 0',
	'python success 0',
	'python failure 0',
	'python install_failure 0',
	'uv foreign 0',
	'python foreign 0'
].sort();
const actualWorkspaceCases = [
	...mlxWorkspaces.stdout.matchAll(
		/^PASS MLX workspace owner=(uv|python) mode=(\w+) signal=(\d+)$/gm
	)
]
	.map((match) => `${match[1]} ${match[2]} ${match[3]}`)
	.sort();
assert.deepEqual(actualWorkspaceCases, expectedWorkspaceCases);
process.stdout.write(mlxWorkspaces.stdout);
process.stdout.write(mlxWorkspaces.stderr);

const networkWorkspace = spawnSync(
	pythonExecutable(),
	[repoPath('{tools.test}/macos_network_check_workspace_test.py')],
	{ cwd: path.resolve(__dirname, '../..'), encoding: 'utf8', timeout: HANG_BOUND_MS }
);
assert.equal(networkWorkspace.error, undefined);
assert.equal(networkWorkspace.signal, null);
assert.equal(networkWorkspace.status, 0, networkWorkspace.stderr || networkWorkspace.stdout);
assert.match(networkWorkspace.stderr, /Ran 2 tests in/);
assert.match(networkWorkspace.stderr, /\bOK\b/);

// The field run's blob probe against the fake registry, which answers a blob
// HEAD itself and sends its GET to storage with a 307, as the real registry
// does (field run 2026-11-03: blob_range fail http_307 before the probe
// followed it). The transport is a plain HTTP client that follows nothing, as
// the native one; only the planned hosts are pointed at the loopback registry.
const BLOB_PROBE = String.raw`
import importlib.util, sys, urllib.error, urllib.request
port = sys.argv[1]
spec = importlib.util.spec_from_file_location(
    "network_check", "${repoPath('{ergoptia.macos}')}/ai/engine/bootstrap/managed_network_check.py")
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)
class Refuse(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *arguments):
        return None
opener = urllib.request.build_opener(Refuse)
class Response:
    def __init__(self, answer):
        self.answer, self.status = answer, answer.status
        self.headers = list(answer.headers.items())
    def read(self, maximum=None):
        return self.answer.read(maximum or 65536)
    def __enter__(self):
        return self
    def __exit__(self, *_):
        self.answer.close()
        return False
class Bootstrap:
    @staticmethod
    def _direct_route(url):
        return True
    @staticmethod
    def _native_request(url, headers, method, **_):
        try:
            return Response(opener.open(urllib.request.Request(url, headers=dict(headers), method=method), timeout=10))
        except urllib.error.HTTPError as answer:
            return Response(answer)
helper.load_bootstrap = lambda: Bootstrap
helper.ollama_planned_hosts = lambda: ("http://127.0.0.1:" + port, {"127.0.0.1"})
helper.main_blob("tiny:0.5b")
`;

(async () => {
	const { spawn } = require('node:child_process');
	const { startFakeOllamaRegistry } = require('./lib/fake-network.cjs');
	const registry = await startFakeOllamaRegistry({
		config: {
			mediaType: 'application/vnd.docker.container.image.v1+json',
			bytes: Buffer.from('{}')
		},
		layers: [{ mediaType: 'application/vnd.ollama.image.model', bytes: Buffer.from('layer') }]
	});
	try {
		const child = spawn(pythonExecutable(), ['-c', BLOB_PROBE, String(registry.port)], {
			cwd: path.resolve(__dirname, '../..')
		});
		let stdout = '';
		let stderr = '';
		child.stdout.on('data', (chunk) => (stdout += chunk));
		child.stderr.on('data', (chunk) => (stderr += chunk));
		const status = await new Promise((resolve) => child.on('close', resolve));
		assert.equal(status, 0, stderr);
		assert.deepEqual(stdout.trim().split(/\r?\n/), [
			'step blob_manifest pass http_200',
			'step blob_host pass registry_served',
			// The fake storage answers the whole blob: what a relay ignoring Range does.
			'step blob_range info ignored'
		]);
		const ranged = registry.requests.filter((row) => row.method === 'GET' && row.range);
		assert.deepEqual(
			ranged.map((row) => [row.path.replace(/sha256:[0-9a-f]{64}/, 'DIGEST'), row.range]),
			[
				['/v2/library/tiny/blobs/DIGEST', 'bytes=1-2'],
				['/storage/DIGEST', 'bytes=1-2']
			]
		);
		process.stdout.write('ok - the blob range probe follows the registry redirect to storage\n');
	} finally {
		await registry.close();
	}
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
