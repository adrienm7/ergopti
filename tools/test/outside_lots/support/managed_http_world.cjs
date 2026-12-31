// tools/test/outside_lots/support/managed_http_world.cjs

/**
 * ==============================================================================
 * MODULE: World Of The Managed HTTP Run
 * DESCRIPTION:
 * What each program of the native run of the HTTP client answers when it passed,
 * and the owner that plays them: a case changes one answer and sees the run stop. A
 * case that leaves a program held says so.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { program, repo, sha256 } = require('./native_run_world.cjs');

const RUNNER = require.resolve('../../run-linux-managed-http-native.cjs');

const HEAD = 'a'.repeat(40);

const PID = 4242;

const FACTS = {
	expected_manifest: '1'.repeat(64),
	expected_inventory_sha256: '2'.repeat(64),
	expected_native_sha256: '3'.repeat(64),
	expected_dependency_commit: HEAD,
	expected_dependency_phase: 'working-tree-snapshot'
};

const digestOf = (file) => sha256(fs.readFileSync(file));

const SUBREAPER = 'print("subreaper")\n';

const PUBLIC = 'print("public")\n';

const OUTPUTS = [
	'actual HTTP output has exactly one retained anonymous regular inode',
	'retained writable output is CLOEXEC before curl dispatch',
	'actual owned curl pipeline dispatches without pathname output',
	'actual curl group and all native handles acknowledge physical settlement',
	'actual local HTTP status publishes one successful bounded result',
	'one truthful native terminal waits filesystem acknowledgments',
	'multiple real parent filesystem writes enforce one outstanding bounded chunk',
	'actual EOF and owned child retirement retain every body byte',
	'actual retained file equals independent NUL-bearing HTTP corpus',
	'delivered actual bytes refuse relay truncation',
	'actual output and original deadline close acknowledgments retire parent lease',
	'actual owned output descriptor was physically removed',
	'actual loopback/core/writer resources drain their loop',
	'cleanup has no unacknowledged native filesystem write',
	'cleanup retains no owned curl/group/handle debt',
	'cleanup acknowledges exact parent output/deadline retirement',
	'cleanup independently observes exact descriptor removal',
	'native anonymous output leaves no directory debt: nil'
	// The proof writes this word the British way.
].map((label) => label.replace('acknowledgments', ['acknowledge', 'ments'].join('')));

/** What the output proof says when each of its eighteen checks passed. */
function outputs({
	cases = OUTPUTS,
	reaped = 2,
	closure = { adopted: 2, pending: 0, rescue: 0 }
} = {}) {
	return `${[
		...cases.map((name) => `PASS ${name}`),
		'native HTTP parent output: 18 passed, 0 failures, 18 checks',
		`Native subreaper: ${reaped} adopted descendants physically reaped`,
		`Native subreaper closure: ${JSON.stringify(closure)}`
	].join('\n')}\n`;
}

const FIRST = [
	'gnome_proxy_reaches_public_get_owned',
	'public_post_and_stream_reach_desktop_proxy',
	'public_download_uses_system_proxy_and_owned_destination',
	'origin403_remains_http_unknown_source',
	'connect407_and403_have_distinct_native_receipts',
	'loopback_fast_path_bypasses_pac',
	'valid_pac_direct_remains_usable',
	'pac_ordered_relay_waits_and_reaches_second_proxy',
	'cancellation_fences_slow_native_pac_and_retires_owned_children',
	'dummy_capability_does_not_disable_plain_network',
	'dummy_proxy_credentials_remain_outside_native_argv_and_reports',
	'environment_http_proxy_precedes_system_with_no_lookup',
	'explicit_direct_disables_inherited_proxy',
	'selected_system_proxy_preserves_no_proxy',
	'native_supported_gio_error_refuses_without_network_fallback',
	'parent_budget_spans_native_lookup_and_physical_retirement',
	'older_native_curl_does_not_request_or_publish_new_metric',
	'metric_positive_requires_supported_paired_native_receipt',
	'pac_dead_relay_then_direct_reaches_origin'
];

const HOPS = [
	'same_origin_relative_path_query_selects_new_proxy',
	'cross_origin_strips_all_canonical_credentials',
	'query_only_location_changes_native_pac_choice',
	'forged_body_footer_remains_exact_final_body',
	'trusted_https_downgrade_refuses_before_second_lookup',
	'untrusted_https_retains_certificate_failure',
	'cycle_refuses_before_repeated_native_lookup',
	'hop_limit_refuses_before_fiftysecond_acquisition',
	'official_older_curl_follows_fresh_pac_without_new_metric',
	'second_pac_uses_remaining_original_deadline',
	'cancel_at_second_lookup_suppresses_terminal_and_retires',
	'redirect_url_and_credentials_stay_outside_native_argv'
];

const PROVED = [
	...FIRST.map((name) => [`test_actual_${name}`, 'NativePublicControls']),
	...HOPS.map((name) => [`test_actual_${name}`, 'PerHopControls'])
];

const RULE = '-'.repeat(70);

/** What unittest says when each public case passed. */
function publics(cases = PROVED) {
	return [
		...cases.map(([name, group]) => `${name} (__main__.${group}.${name}) ... ok`),
		...['', RULE, 'Ran 31 tests in 12.345s', '', 'OK', '']
	].join('\n');
}

const curl = (version, library = version) =>
	`curl ${version} (x86_64) libcurl/${library} OpenSSL/3\n`;

/** The step of the run a started program is. */
function stepOf({ command, args, kind }) {
	if (kind !== 'command') return kind;
	const name = path.basename(command);
	if (name === 'curl') return command.includes('/bin/') ? 'modern' : 'legacy';
	return { python3: 'snapshot', 'pkg-config': 'flags', cc: 'compile' }[name] ?? args[0];
}

/** What each program lays down and answers; `changes` replaces or completes a step. */
function programs(changes = {}) {
	const steps = {
		modern: () => ({ stdout: curl('8.14.1') }),
		legacy: () => ({ stdout: curl('7.88.1') }),
		snapshot({ args }) {
			const output = args[args.indexOf('--output') + 1];
			const core = path.join(output, 'dependencies', repo('{ergoptia.linux}/tests/hardware/core'));
			fs.mkdirSync(core, { recursive: true });
			fs.writeFileSync(path.join(core, 'run_native_subreaper.py'), SUBREAPER);
			fs.writeFileSync(path.join(core, 'run_managed_http_native.py'), PUBLIC);
			fs.writeFileSync(path.join(output, 'ADMISSION.json'), JSON.stringify(FACTS));
		},
		flags: () => ({ stdout: '-pthread -I/usr/include/gio  -lgio-2.0\n' }),
		compile: ({ args }) => void fs.writeFileSync(args[args.indexOf('-o') + 1], 'library'),
		output18: () => ({ stdout: outputs() }),
		public30: () => ({ stderr: publics() })
	};
	return (phase, inside) => {
		const step = stepOf(phase);
		const answer = steps[step](phase, inside);
		return changes[step] ? (changes[step](phase, inside, answer) ?? answer) : answer;
	};
}

/** Stands for the process owner: it starts nothing, and closes with a receipt. */
function owned(inside, answer) {
	return (command, vector, options) => {
		const end = vector.indexOf('--');
		const told = (name) => vector[vector.indexOf(name) + 1];
		const phase = {
			command: vector[end + 1],
			args: vector.slice(end + 2),
			kind: told('--kind'),
			owner: vector.slice(0, end),
			by: command,
			budget: Number(told('--budget')),
			receipt: told('--receipt'),
			...options
		};
		inside.started.push(phase);
		phase.modes = [
			fs.statSync(phase.receipt).mode & 0o777,
			...options.stdio.slice(1).map((sink) => fs.fstatSync(sink).mode & 0o777)
		];
		const child = Object.assign(new EventEmitter(), { pid: PID, exitCode: null, signalCode: null });
		child.kill = () => true;
		const given = answer(phase, inside) ?? {};
		const { status = 0, signal = null, stdout = '', stderr = '', cancelled = false } = given;
		fs.writeSync(options.stdio[1], stdout);
		fs.writeSync(options.stdio[2], stderr);
		const kept = { schema: 1, phase: phase.kind, pid: PID, state: 'closed', cancelled, status };
		const closed = path.join(phase.receipt, 'closed.json');
		fs.writeFileSync(closed, JSON.stringify({ ...kept, ...given.receipt }), { mode: 0o600 });
		given.spoil?.(closed);
		setImmediate(() => {
			child.emit('spawn');
			child.emit('close', status, signal);
		});
		return child;
	};
}

/** Runs the whole qualification in a temporary folder of its own. */
async function qualify(given = {}, act = () => {}) {
	const { changes, environment = {}, options = {}, prepare = () => {} } = given;
	const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-managed-world-'));
	const { spawn } = childProcess;
	const { tmpdir } = os;
	const inside = { temporary, started: [], said: [], failed: [] };
	const kept = require.cache[RUNNER];
	const { setInterval } = global;
	const listeners = ['SIGTERM', 'SIGINT'].map((name) => [name, process.listeners(name)]);
	const watchers = [];
	delete require.cache[RUNNER];
	global.setInterval = (...words) => {
		watchers.push(setInterval(...words));
		return watchers.at(-1);
	};
	childProcess.spawn = owned(inside, programs(changes));
	os.tmpdir = () => temporary;
	try {
		Object.assign(inside, {
			modern: program(path.join(temporary, 'given'), 'curl', 'modern'),
			legacy: program(path.join(temporary, 'old'), 'curl', 'legacy'),
			libraries: path.join(temporary, 'old-libraries')
		});
		fs.mkdirSync(inside.libraries);
		inside.environment = {
			PATH: '/usr/bin',
			LUA_PATH: '/nowhere',
			HTTPS_PROXY: 'private',
			http_proxy: 'private',
			KEPT: 'yes',
			ERGOPTI_MANAGED_NATIVE_MODERN_CURL: inside.modern,
			ERGOPTI_MANAGED_NATIVE_MODERN_SHA256: digestOf(inside.modern),
			ERGOPTI_MANAGED_NATIVE_LEGACY_CURL: inside.legacy,
			ERGOPTI_MANAGED_NATIVE_LEGACY_SHA256: digestOf(inside.legacy),
			ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: HEAD,
			...environment
		};
		await prepare(inside);
		inside.runner = require(RUNNER);
		const status = await inside.runner.run({
			environment: inside.environment,
			log: (line) => inside.said.push(line),
			error: (line) => inside.failed.push(line),
			...options
		});
		/** A file of the folder the run made for itself. */
		inside.at = (...names) =>
			path.join(
				temporary,
				fs.readdirSync(temporary).find((name) => name.startsWith('ergopti-managed-native-')),
				...names
			);
		await act(inside);
		const held = given.held === true;
		assert.equal(inside.runner.hasRetainedPhases(), held);
		for (const [name] of listeners)
			assert.equal(
				process.listeners(name).some((one) => one.name === 'cancel'),
				held
			);
		return { status, said: inside.said, failed: inside.failed };
	} finally {
		// What a case leaves held would keep this process alive.
		global.setInterval = setInterval;
		watchers.forEach(clearInterval);
		for (const [name, before] of listeners)
			for (const listener of process.listeners(name))
				if (!before.includes(listener)) process.removeListener(name, listener);
		childProcess.spawn = spawn;
		os.tmpdir = tmpdir;
		require.cache[RUNNER] = kept;
		if (!kept) delete require.cache[RUNNER];
		fs.rmSync(temporary, { recursive: true, force: true });
	}
}

const FIRST_LINE =
	'[OK] Linux managed HTTP retained output: 18 actual native controls passed; 0 skipped.';

/** The run stops in this phase. */
async function refuses(phase, given, more = [], said = phase === 'public30' ? [FIRST_LINE] : []) {
	assert.deepEqual(await qualify(given, given.act), {
		status: 1,
		said,
		failed: [
			`[FAIL] Linux managed HTTP native ${phase}: admission or completed cleanup receipt refused.`,
			...more
		]
	});
}

const answered = (step, answer) => ({ changes: { [step]: () => answer } });

const told = ({ world, ...answer }) => answer;

module.exports = {
	FACTS,
	FIRST_LINE,
	HEAD,
	OUTPUTS,
	PID,
	PROVED,
	PUBLIC,
	RULE,
	RUNNER,
	SUBREAPER,
	answered,
	curl,
	digestOf,
	outputs,
	publics,
	qualify,
	refuses,
	stepOf,
	told
};
