// tools/test/test-linux-http-stream-registration.cjs

/**
 * ==============================================================================
 * MODULE: Native Linux HTTP Streaming Gate Registration
 * DESCRIPTION:
 * Reads actual npm/planner/CI owners and mutation-tests missing declarations.
 * Native output counts must be recorded rather than manufactured; unavailable
 * Linux prerequisites fail, and foreign hosts explicitly defer this proof.
 * ==============================================================================
 */

'use strict';
const { loadInventory } = require('./lib/js-feature-inventory.cjs');
const { MANIFEST_DEPENDENCIES } = require('./lib/manifest-fixture.cjs');
const { PLANNER_DEPENDENCIES, seedFeatureFolders } = require('./lib/planner-fixture.cjs');
const LinuxE2E = require('./fixtures/linux-e2e-shards.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');
/** Admit exactly one literal Node owner, retaining the declared command token. */
function ownsCheck(inventory, file, command = 'node') {
	const checks = inventory.checks.filter((check) => check.args.includes(file));
	return (
		checks.length === 1 &&
		checks[0].cmd === command &&
		checks[0].args.length === 1 &&
		checks[0].args[0] === file &&
		!checks[0].platforms
	);
}

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { matching } = require('../lib/path_pattern.cjs');
const Pipeline = require('./ci-pipeline.cjs');
const { run } = require('./run-linux-http-stream-receipts.cjs');

const ROOT = path.resolve(__dirname, '../..');
const NATIVE = repoPaths.expand('{tools.test}/run-linux-http-stream-receipts.cjs');
const CONTRACT = repoPaths.expand('{tools.test}/test-linux-http-stream-registration.cjs');
const SOURCES = [
	repoPaths.expand('{ergoptia.shared}/core/network/engine/proxy_policy_core.lua'),
	repoPaths.expand('{ergoptia.shared}/core/network/data/proxy_policy.json'),
	repoPaths.expand('{ergoptia.linux}/core/network/adapters/curl_http_client.lua'),
	repoPaths.expand('{ergoptia.linux}/core/network/adapters/system_proxy.lua'),
	repoPaths.expand('{ergoptia.linux}/core/network/engine/curl_identity.lua'),
	repoPaths.expand('{ergoptia.linux}/core/network/engine/http_body_pipe.lua'),
	repoPaths.expand('{ergoptia.linux}/core/network/engine/managed_http.lua'),
	repoPaths.expand('{ergoptia.linux}/core/network/engine/managed_http_deadline.lua'),
	repoPaths.expand('{ergoptia.linux}/core/timing/engine/native_timer.lua'),
	repoPaths.expand('{ergoptia.linux}/core/network/engine/proxy_policy.lua'),
	repoPaths.expand('{ergoptia.linux}/core/network/adapters/system_proxy_probe.lua'),
	repoPaths.expand('{ergoptia.linux}/core/network/adapters/native_proxy_runtime.lua'),
	repoPaths.expand('{ergoptia.linux}/_generated/native_runtime.lua'),
	repoPaths.expand('{ergoptia.linux}/core/network/adapters/http_client.lua'),
	repoPaths.expand('{ergoptia.linux}/ai/engine/api/api_ollama.lua'),
	repoPaths.expand('{ergoptia.linux}/ai/engine/ollama/local_model_probe.lua'),
	repoPaths.expand('{ergoptia.linux}/ai/engine/ollama/local_model_offer.lua'),
	repoPaths.expand('{ergoptia.linux}/tests/support/core/network/http_client_curl_fixture.lua'),
	repoPaths.expand(
		'{ergoptia.linux}/tests/unit/core/network/adapters/test_http_client_curl_captured_owned_source.lua'
	),
	repoPaths.expand(
		'{ergoptia.linux}/tests/unit/core/network/adapters/test_http_client_curl_file_digest_asynchronous.lua'
	),
	repoPaths.expand(
		'{ergoptia.linux}/tests/unit/core/network/adapters/test_http_client_curl_native_post_redirect.lua'
	),
	repoPaths.expand(
		'{ergoptia.linux}/tests/unit/core/network/adapters/test_http_client_curl_native_private_managed.lua'
	),
	repoPaths.expand(
		'{ergoptia.linux}/tests/unit/core/network/adapters/test_http_client_curl_asynchronous_ownership.lua'
	),
	repoPaths.expand('{ergoptia.linux}/tests/hardware/run_http_stream_receipts.lua'),
	repoPaths.expand('{ergoptia.linux}/tests/hardware/core/run_local_api_auth.lua'),
	repoPaths.expand('{ergoptia.linux}/ai/engine/api/api_remote.lua'),
	repoPaths.expand('{ergoptia.linux}/ai/engine/settings/api_entries.lua'),
	repoPaths.expand('{ergoptia.linux}/ai/engine/local_servers/catalogue.lua'),
	repoPaths.rel('ai', 'engine/local_servers/auth.lua'),
	repoPaths.rel('ai', 'data/local_servers.json'),
	repoPaths.rel('ai', 'engine/ollama/local_model_policy.lua')
];

/** Verifies the actual declarations of one checkout without running its suites. */
function validate(root) {
	const read = (relative) => readSpelled(path.join(root, relative));
	const scripts = JSON.parse(read('package.json')).scripts;
	assert.equal(scripts['test:linux:http-stream'], `node ./${NATIVE}`, 'native npm declaration');
	assert.equal(
		scripts['test:linux-http-stream-registration'],
		`node ./${CONTRACT}`,
		'static npm declaration'
	);
	const plannerPath = path.join(root, repoPaths.expand('{tools.test}/verify-change.cjs'));
	delete require.cache[require.resolve(plannerPath)];
	const planner = require(plannerPath);
	assert.equal(
		planner.GATE_COMMANDS['linux-http-stream']?.npm,
		'test:linux:http-stream',
		'native planner command'
	);
	for (const source of SOURCES)
		assert(
			planner.selectGates([source]).has('linux-http-stream'),
			`${source}: native planner selection`
		);

	const pipeline = Pipeline.open(root);
	const job = pipeline.job('e2e-linux');
	const step = Pipeline.step(job, 'Qualify native HTTP streaming receipts');
	assert.equal(
		Pipeline.stepField(step, 'if'),
		LinuxE2E.condition('Qualify native HTTP streaming receipts', '${{ !cancelled() }}')
	);
	assert.equal(
		Pipeline.stepField(step, 'continue-on-error'),
		null,
		'native CI errors cannot be forgiven'
	);
	const command = Pipeline.stepField(step, 'run');
	assert.match(command, /set -euo pipefail/);
	assert.doesNotMatch(command, /ubuntu_apt\.py/, 'the install has its own step');
	assert.match(
		Pipeline.stepField(
			Pipeline.step(job, 'Install prerequisites for Qualify native HTTP streaming receipts'),
			'run'
		),
		matching`sudo python3 "\$GITHUB_WORKSPACE/{tools.ci}/runner/ubuntu_apt\.py" -y --no-install-recommends curl lua-luv`
	);
	assert.match(
		command,
		/npm run test:linux:http-stream \| tee "\$RUNNER_TEMP\/linux-http-stream\.log"/
	);
	assert.doesNotMatch(command, /\|\| true|continue-on-error|exit 0/);
	const record = Pipeline.stepField(Pipeline.step(job, 'Record mandatory E2E evidence'), 'run');
	assert.match(
		record,
		/http_stream_assertions=\$\(sed -n 's\/\^PASS native HTTP streaming receipts:/
	);
	assert.match(record, /\$RUNNER_TEMP\/linux-http-stream\.log/);
	assert.match(record, /--subject "http-stream-receipts=\$http_stream_assertions"/);
	const manifest = JSON.parse(read(repoPaths.expand('{github}/linux-ci-coverage.json')));
	assert.equal(manifest.jobs['e2e-linux'].classification, 'mandatory');
	assert.equal(
		manifest.jobs['e2e-linux'].subjects['http-stream-receipts'],
		55,
		'native executed assertion floor'
	);
	assert(ownsCheck(loadInventory(root), CONTRACT), 'static gate must join the actual JS suite');
	assert(
		read(repoPaths.expand('{tools.test}/test-npm-aliases-match-the-suite.cjs')).includes(
			`'${NATIVE}',`
		),
		'native execution has an explicit separate owner'
	);
}

/** Runs the registration and failure-contract tests with private file mutations. */
function main() {
	validate(ROOT);
	for (const platform of ['darwin', 'win32']) {
		const lines = [];
		assert.equal(
			run({
				platform,
				spawn: () => assert.fail('foreign host cannot run Linux proof'),
				log: (line) => lines.push(line)
			}),
			0
		);
		assert(
			lines.some((line) => line.includes('[DEFERRED]')),
			'foreign host must identify deferred proof'
		);
		assert(
			!lines.some((line) => line.includes('[OK]')),
			'deferred proof cannot claim native success'
		);
	}
	for (const result of [
		{ status: 2 },
		{ status: null, signal: 'SIGTERM' },
		{ error: new Error('missing native prerequisites') }
	])
		assert.notEqual(
			run({ platform: 'linux', spawn: () => result, error: () => {}, log: () => {} }),
			0,
			'Linux native refusal cannot skip'
		);
	const invocations = [];
	let invocation;
	assert.equal(
		run({
			platform: 'linux',
			spawn: (...args) => {
				invocations.push(args);
				invocation = args;
				return { status: 0 };
			},
			log: () => {}
		}),
		0
	);
	assert.equal(invocation[0], 'luajit');
	assert.deepEqual(
		invocations.map((args) => args[1]),
		[
			['tests/hardware/run_http_stream_receipts.lua'],
			['tests/hardware/core/run_local_api_auth.lua']
		],
		'both actual owners are mandatory and ordered'
	);
	for (const failedIndex of [0, 1]) {
		let calls = 0;
		assert.equal(
			run({
				platform: 'linux',
				spawn: () => ({ status: calls++ === failedIndex ? 17 : 0 }),
				log: () => {},
				error: () => {}
			}),
			17,
			'either child failure retains its real exit'
		);
		assert.equal(
			calls,
			2,
			'a first child refusal cannot silently skip the second mandatory fixture'
		);
	}
	assert.equal(invocation[2].cwd, repoPaths.abs('ergoptia.linux'));
	assert.equal(invocation[2].stdio, 'inherit');
	assert(invocation[2].env.LUA_PATH.includes('../common/?.lua'));
	if (process.env.ERGOPTI_NATIVE_LUA_CPATH)
		assert.equal(
			invocation[2].env.LUA_CPATH,
			process.env.ERGOPTI_NATIVE_LUA_CPATH,
			'native fixture uses its provisioned Lua ABI'
		);

	const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-http-registration-'));
	try {
		for (const relative of [
			'package.json',
			repoPaths.expand('{github}/linux-ci-coverage.json'),
			repoPaths.expand('{tools.test}/verify-change.cjs'),
			...MANIFEST_DEPENDENCIES,
			...PLANNER_DEPENDENCIES,
			repoPaths.expand('{tools.test}/lib/host-toolchain.cjs'),
			repoPaths.expand('{tools.test}/validate-ahk-suite-manifest.cjs'),
			repoPaths.expand('{tools.test}/validate-ahk-e2e-manifest.cjs'),
			repoPaths.expand('{ergoptia.shared}/tests/corpus/hotstrings/matcher.cases.json'),
			repoPaths.expand('{tools.test}/test-ahk-test-coverage.cjs'),
			repoPaths.rel('tools.lib', 'android-app.cjs'),
			repoPaths.rel('tools.lib', 'ios-app.cjs'),
			repoPaths.expand('{tools.lib}/drivers/script-source.cjs'),
			repoPaths.expand('{tools.lint}/format.cjs'),
			repoPaths.expand('{tools.test}/run-js-suite.cjs'),
			repoPaths.expand('{tools.test}/test-npm-aliases-match-the-suite.cjs')
		]) {
			const target = path.join(fixture, relative);
			fs.mkdirSync(path.dirname(target), { recursive: true });
			fs.copyFileSync(path.join(ROOT, relative), target);
		}

		seedFeatureFolders(fixture);
		fs.cpSync(
			repoPaths.abs('tools.test', 'features'),
			path.join(fixture, repoPaths.expand('{tools.test}/features')),
			{
				recursive: true
			}
		);
		fs.cpSync(
			repoPaths.abs('github.workflows'),
			path.join(fixture, repoPaths.expand('{github.workflows}')),
			{
				recursive: true
			}
		);
		// The pipeline loader inlines the composite actions the workflows run.
		const actionsRel = require('../lib/repo-paths.cjs').rel('github', 'actions');
		fs.cpSync(path.join(ROOT, actionsRel), path.join(fixture, actionsRel), {
			recursive: true
		});
		validate(fixture);
		const mutations = [
			[
				'package.json',
				(source) => {
					const data = JSON.parse(source);
					delete data.scripts['test:linux:http-stream'];
					return JSON.stringify(data);
				},
				/native npm declaration/
			],
			[
				repoPaths.expand('{tools.test}/verify-change.cjs'),
				(source) =>
					source.replace(/\s*'linux-http-stream': \{ npm: 'test:linux:http-stream' \},/, ''),
				/native planner command/
			],
			[
				repoPaths.expand('{tools.test}/verify-change.cjs'),
				(source) => source.replace("gate: 'linux-http-stream'", "gate: 'removed-native-proof'"),
				/native planner selection/
			],
			[
				repoPaths.expand('{github.workflows}/ci-linux.yml'),
				(source) =>
					source.replace('Qualify native HTTP streaming receipts', 'Removed native HTTP proof'),
				/Qualify native HTTP streaming receipts/
			],
			[
				repoPaths.expand('{github.workflows}/ci-linux.yml'),
				(source) =>
					source.replace('npm run test:linux:http-stream | tee', 'echo omitted-native-proof | tee'),
				/test:linux:http-stream/
			],
			[
				repoPaths.expand('{github.workflows}/ci-linux.yml'),
				(source) =>
					source.replace(
						'--subject "http-stream-receipts=$http_stream_assertions"',
						'--subject "http-stream-receipts=55"'
					),
				/http-stream-receipts/
			],
			[
				repoPaths.expand('{github}/linux-ci-coverage.json'),
				(source) => {
					const data = JSON.parse(source);
					delete data.jobs['e2e-linux'].subjects['http-stream-receipts'];
					return JSON.stringify(data);
				},
				/native executed assertion floor/
			],
			[
				repoPaths.expand('{tools.test}/features/release-ci/suite.json'),
				(source) => {
					const data = repoPaths.expandData(JSON.parse(source));
					const checks = data.checks.filter((check) => check.args[0] === CONTRACT);
					assert.equal(checks.length, 1, 'mutation reaches the actual feature owner');
					checks[0].args = ['removed-registration-contract'];
					return JSON.stringify(data);
				},
				/actual JS suite/
			]
		];
		for (const [relative, mutate, reason] of mutations) {
			const target = path.join(fixture, relative);
			const before = fs.readFileSync(target, 'utf8');
			const after = mutate(before);
			assert.notEqual(after, before, `${relative}: mutation must reach the actual declaration`);
			try {
				fs.writeFileSync(target, after);
				assert.throws(() => validate(fixture), reason);
			} finally {
				fs.writeFileSync(target, before);
			}
		}
	} finally {
		fs.rmSync(fixture, { recursive: true, force: true });
	}
	console.log(
		'[OK] Native Linux HTTP receipts retain npm/planner/CI owners and reject eight missing or fabricated declarations.'
	);
}

if (require.main === module) main();
module.exports = { validate };
