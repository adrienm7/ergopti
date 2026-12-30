// tools/test/outside_lots/releases/runs/managed_http_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Managed HTTP Run Test
 * DESCRIPTION:
 * Every download of an update on Linux goes through this client. Its native run
 * proves it behind real proxies, with two curl; this goes through the whole run
 * with a double in place of the process owner, which answers for each program:
 * what is asked, what is kept, and that nothing else than the proofs gives credit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const {
	ROOT,
	atTheEnd,
	changingOnce,
	linked,
	moving,
	program,
	sha256
} = require('../../support/native_run_world.cjs');

const RUNNER = require.resolve('../../../run-linux-managed-http-native.cjs');
const HEAD = 'a'.repeat(40);
const PID = 4242;
const FACTS = {
	expected_manifest: '1'.repeat(64),
	expected_inventory_sha256: '2'.repeat(64),
	expected_native_sha256: '3'.repeat(64),
	expected_dependency_commit: HEAD,
	expected_dependency_phase: 'working-tree-snapshot'
};
const OWNER = 'tools/build/stage-linux-network-runtime.py';
const BASH_HELPER = 'tools/lib/host/git_bash.py';
const WORKER = 'tools/test/run-linux-managed-http-phase.py';
const OWNED = [OWNER, BASH_HELPER, WORKER, 'tools/__init__.py'];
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
			const core = path.join(output, 'dependencies/apps/ergoptia/src/linux/tests/hardware/core');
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
	delete require.cache[RUNNER];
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
		assert.equal(inside.runner.hasRetainedPhases(), false);
		for (const name of ['SIGTERM', 'SIGINT'])
			assert.ok(!process.listeners(name).some((one) => one.name === 'cancel'));
		return { status, said: inside.said, failed: inside.failed };
	} finally {
		childProcess.spawn = spawn;
		os.tmpdir = tmpdir;
		require.cache[RUNNER] = kept;
		if (!kept) delete require.cache[RUNNER];
		fs.rmSync(temporary, { recursive: true, force: true });
	}
}

const linux = (name, act) => test(name, { skip: process.platform !== 'linux' }, act);
const FIRST_LINE =
	'[OK] Linux managed HTTP retained output: 18 actual native controls passed; 0 skipped.';
const SAID = [
	FIRST_LINE,
	'[OK] Linux managed HTTP public transport: 31 actual native controls passed; 0 skipped.',
	`Linux managed HTTP source: ${HEAD}; inventory ${'2'.repeat(64)}; native ${'3'.repeat(64)}.`
];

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

linux('a green run proves the client with both curl, and keeps its proofs', async () => {
	const outcome = await qualify({}, ({ at, started, modern, legacy }) => {
		assert.deepEqual(started.map(stepOf), [
			...['modern', 'legacy', 'snapshot', 'flags', 'compile', 'output18', 'public30']
		]);
		const snapshot = at('snapshot');
		const driver = path.join(snapshot, 'dependencies/apps/ergoptia/src/linux');
		const core = path.join(driver, 'tests/hardware/core');
		assert.deepEqual(
			started.map(({ command, args }) => [command, args]),
			[
				[at('bin/curl'), ['--version']],
				[legacy, ['--version']],
				[
					'python3',
					[
						...['-B', path.join(ROOT, 'tools/test/prepare-linux-managed-http-snapshot.py')],
						...['--repository', ROOT, '--output', snapshot, '--expected-head', HEAD]
					]
				],
				['pkg-config', ['--cflags', '--libs', 'gio-2.0', 'gmodule-2.0']],
				[
					'cc',
					[
						...['-fPIC', '-shared', '-Wall', '-Wextra', '-Werror'],
						...[path.join(core, 'managed_http_gio_error.c'), '-o'],
						at('modules/libergopti-native-error.so'),
						...['-pthread', '-I/usr/include/gio', '-lgio-2.0']
					]
				],
				[
					'python3',
					[
						...['-B', path.join(core, 'run_native_subreaper.py'), 'luajit'],
						path.join(driver, 'tests/hardware/run_http_output_target_native_entry.lua'),
						driver
					]
				],
				[
					'python3',
					[
						...['-B', path.join(core, 'run_managed_http_native.py')],
						...['--composition', snapshot],
						...['--repository', path.join(snapshot, 'dependencies')],
						...['--dependency-inventory', path.join(snapshot, 'DEPENDENCY-FILES.json')],
						...['--expected-manifest', FACTS.expected_manifest],
						...['--expected-inventory-sha256', FACTS.expected_inventory_sha256],
						...['--expected-native-sha256', FACTS.expected_native_sha256],
						...['--expected-dependency-commit', HEAD],
						...['--expected-dependency-phase', 'working-tree-snapshot'],
						...['--control', path.join(core, 'run_managed_http_native.lua')],
						...['--error-module', at('modules')],
						...['--legacy-curl-path', legacy, '-f', '-v']
					]
				]
			]
		);
		const budgets = { snapshot: 150, output18: 60, public30: 900 };
		const fixtures = { output18: SUBREAPER, public30: PUBLIC };
		const base = {
			PATH: `${at('bin')}:/usr/bin`,
			KEPT: 'yes',
			LC_ALL: 'C.UTF-8',
			PYTHONDONTWRITEBYTECODE: '1',
			HTTPS_PROXY: 'private',
			http_proxy: 'private',
			LUA_PATH: undefined
		};
		const common = path.join(driver, '../common');
		const lua = `${driver}/?.lua;${driver}/?/init.lua;${common}/?.lua;${common}/?/init.lua`;
		started.forEach((phase, index) => {
			const step = stepOf(phase);
			const label = String(index + 1).padStart(2, '0');
			assert.equal(phase.by, 'python3');
			assert.deepEqual(phase.owner.slice(0, 11), [
				...['-B', at('build-owner', WORKER), '--owner', at('build-owner', OWNER)],
				...['--owner-sha256', digestOf(path.join(ROOT, OWNER)), '--kind', phase.kind],
				...['--receipt', at(`${label}.owner`), '--budget']
			]);
			const fixture = fixtures[step];
			assert.deepEqual(
				phase.owner.slice(12),
				fixture ? ['--fixture-sha256', sha256(Buffer.from(fixture))] : []
			);
			const allowed = budgets[step] ?? 30;
			assert.ok(phase.budget <= allowed && phase.budget > allowed - 5, `${step} ${phase.budget}`);
			assert.deepEqual([phase.cwd, phase.stdio[0]], [at(), 'ignore']);
			assert.deepEqual(phase.modes, [0o700, 0o600, 0o600]);
			assert.deepEqual([at(`${label}.stdout`), at(`${label}.stderr`)].map(fs.existsSync), [
				true,
				true
			]);
			const wanted = { ...base, ...(index > 2 && { LUA_PATH: lua }) };
			if (step === 'output18')
				Object.assign(wanted, {
					HTTPS_PROXY: undefined,
					http_proxy: undefined,
					NO_PROXY: '*',
					no_proxy: '*'
				});
			for (const [name, value] of Object.entries(wanted))
				assert.equal(phase.env[name], value, `${step} ${name}`);
			assert.equal('LD_LIBRARY_PATH' in phase.env, false);
			assert.equal('PKG_CONFIG_SYSROOT_DIR' in phase.env, false);
			assert.equal('NO_PROXY' in phase.env, step === 'output18');
		});
		assert.equal(digestOf(at('bin/curl')), digestOf(modern));
		for (const name of ['', 'bin', 'modules', 'bin/curl', 'build-owner/tools/test'])
			assert.equal(fs.statSync(at(name)).mode & 0o777, 0o700, name);
		for (const name of ['QUALIFICATION.json', ...OWNED.map((file) => `build-owner/${file}`)])
			assert.equal(fs.statSync(at(name)).mode & 0o777, 0o600, name);
		const of = (file) => digestOf(path.join(ROOT, file));
		const kept = {
			status: 'passed',
			output_native: 18,
			public_native: 31,
			skipped: 0,
			owner_kernel_sha256: of(OWNER),
			phase_worker_sha256: of(WORKER),
			bash_helper_sha256: of(BASH_HELPER),
			dependency_commit: HEAD,
			inventory_sha256: FACTS.expected_inventory_sha256,
			manifest_sha256: FACTS.expected_manifest,
			native_sha256: FACTS.expected_native_sha256
		};
		assert.equal(
			fs.readFileSync(at('QUALIFICATION.json'), 'utf8'),
			`${JSON.stringify(kept, null, 2)}\n`
		);
	});
	assert.deepEqual(outcome, { status: 0, said: SAID, failed: [] });
});

linux('the old curl has its libraries, the compiler its root, Lua its modules', async () => {
	const given = {
		environment: {
			LD_LIBRARY_PATH: '/before',
			PATH: '',
			ERGOPTI_NATIVE_LUA_CPATH: '/modules/?.so',
			ERGOPTI_MANAGED_NATIVE_GIO_SYSROOT: ROOT
		},
		prepare: ({ environment, libraries }) =>
			(environment.ERGOPTI_MANAGED_NATIVE_LEGACY_LIBRARY_PATH = libraries)
	};
	const { status } = await qualify(given, ({ at, started, libraries }) => {
		const all = (name) => started.map(({ env }) => env[name]);
		const before = '/before';
		assert.deepEqual(all('LD_LIBRARY_PATH'), [
			...[before, `${libraries}:${before}`, before, before, before, before, before]
		]);
		assert.deepEqual(all('PKG_CONFIG_SYSROOT_DIR'), [
			...[undefined, undefined, undefined, ROOT, ROOT, undefined, undefined]
		]);
		assert.deepEqual(all('LUA_CPATH'), Array(7).fill('/modules/?.so'));
		assert.deepEqual(all('PATH'), Array(7).fill(`${at('bin')}:/usr/bin:/bin`));
		assert.deepEqual(started.at(-1).args.slice(-2), ['--legacy-curl-library-path', libraries]);
	});
	assert.equal(status, 0);
	const alone = await qualify({ ...given, environment: {} }, ({ started, libraries }) =>
		assert.equal(started[1].env.LD_LIBRARY_PATH, libraries)
	);
	assert.equal(alone.status, 0);
	const odd = (value) => ({
		environment: { ERGOPTI_MANAGED_NATIVE_LEGACY_LIBRARY_PATH: value },
		act: ({ started }) => assert.equal(started.length, 1)
	});
	for (const value of ['relative', '/tmp:/tmp', '/tmp\n', '/tmp\r', '/tmp\0', RUNNER])
		await refuses('prerequisites', odd(value));
	const root = (value) => ({
		environment: { ERGOPTI_MANAGED_NATIVE_GIO_SYSROOT: value },
		act: ({ started }) => assert.equal(started.length, 3)
	});
	for (const value of ['tools', '/tmp\n', '/tmp\r', '/tmp\0', RUNNER, 7])
		await refuses('gio-native-build', root(value));
	assert.equal((await qualify(root(''), () => {})).status, 0);
});

linux('both curl are the given programs, of the versions they stand for', async () => {
	const act = ({ started }) => assert.equal(started.length, 0);
	const name = (which, field) => `ERGOPTI_MANAGED_NATIVE_${which.toUpperCase()}_${field}`;
	for (const which of ['modern', 'legacy']) {
		const other = (spoil) => ({
			act,
			prepare(inside) {
				const file = inside[which];
				spoil(file, inside);
				if (fs.existsSync(file) && fs.lstatSync(file).isFile())
					inside.environment[name(which, 'SHA256')] = digestOf(file);
			}
		});
		for (const spoil of [
			(file) => fs.writeFileSync(file, 'text'),
			(file) => fs.chmodSync(file, 0o644),
			(file) => fs.rmSync(file),
			(file) => {
				fs.renameSync(file, `${file}-real`);
				fs.symlinkSync(`${file}-real`, file);
			},
			(file, { environment }) => {
				fs.renameSync(file, `${file}-real`);
				environment[name(which, 'CURL')] = `${file}-real`;
			}
		])
			await refuses('prerequisites', other(spoil));
		for (const [field, value] of [
			['CURL', undefined],
			['CURL', 'curl'],
			['SHA256', undefined],
			['SHA256', '0'.repeat(64)],
			['SHA256', '0'.repeat(65)]
		])
			await refuses('prerequisites', { act, environment: { [name(which, field)]: value } });
		for (const odd of ['\n', '\r'])
			await refuses('prerequisites', {
				act,
				prepare({ temporary, environment }) {
					const folder = path.join(temporary, `odd${odd}`);
					environment[name(which, 'CURL')] = program(folder, 'curl', which);
				}
			});
	}
	for (const head of [undefined, `${HEAD}0`, `x${HEAD}`])
		await refuses('prerequisites', {
			act,
			environment: { ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: head }
		});
	const versions = (step, stdout) => answered(step, { stdout });
	for (const [step, good] of [
		['modern', [['8.7.0'], ['8.10.1'], ['9.0.0']]],
		['legacy', [['7.76.0'], ['7.88.1'], ['8.6.9']]]
	])
		for (const [version] of good)
			assert.equal((await qualify(versions(step, curl(version)))).status, 0, version);
	for (const [step, stdout] of [
		['modern', curl('8.6.9', '8.7.0')],
		['modern', curl('8.7.0', '8.6.9')],
		['modern', curl('7.88.1')],
		['legacy', curl('7.75.0', '7.76.0')],
		['legacy', curl('7.76.0', '7.75.0')],
		['legacy', curl('6.99.0')],
		['legacy', curl('8.7.0', '8.6.0')],
		['legacy', curl('8.6.0', '8.7.0')],
		['modern', `a ${curl('8.14.1')}`],
		['modern', 'curl 8.14.1\nlibcurl/8.14.1\n'],
		['modern', 'curl 8.14.1 xlibcurl/8.14.1\n']
	])
		await refuses('prerequisites', versions(step, stdout));
	for (const step of ['modern', 'legacy']) {
		const stdout = curl(step === 'modern' ? '8.14.1' : '7.88.1');
		await refuses('prerequisites', answered(step, { stdout, stderr: 'x' }));
		await refuses('prerequisites', answered(step, { stdout, status: 1 }));
	}
});

linux('the snapshot is the one of the commit', async () => {
	const admission =
		(change) =>
		({ args }) =>
			fs.writeFileSync(
				path.join(args[args.indexOf('--output') + 1], 'ADMISSION.json'),
				JSON.stringify({ ...FACTS, ...change })
			);
	const snapshot = (change) => ({
		changes: { snapshot: (phase) => void admission(change)(phase) }
	});
	for (const key of ['expected_manifest', 'expected_inventory_sha256', 'expected_native_sha256'])
		for (const value of [undefined, '1'.repeat(65), `x${'1'.repeat(64)}`])
			await refuses('source-snapshot', snapshot({ [key]: value }));
	await refuses('source-snapshot', snapshot({ expected_dependency_commit: 'b'.repeat(40) }));
	await refuses('source-snapshot', snapshot({ expected_dependency_phase: 'commit' }));
	await refuses('source-snapshot', snapshot({ more: 'x'.repeat(1024 * 1024) }));
	for (const answer of [{ status: 1 }, { stderr: 'x' }])
		await refuses('source-snapshot', answered('snapshot', answer));
});

linux('the error module is built with flags that are flags', async () => {
	const act = ({ started }) => assert.equal(started.length, 4);
	for (const answer of [
		...['', '-I/a;b', '$(x)', '-I/usr -I"/a"'].map((stdout) => ({ stdout })),
		{ stdout: '-lgio', status: 1 },
		{ stdout: '-lgio', stderr: 'x' }
	])
		await refuses('gio-native-build', { ...answered('flags', answer), act });
	for (const answer of [{ status: 1 }, { stdout: 'x' }, { stderr: 'x' }])
		await refuses('gio-native-build', answered('compile', answer));
	await refuses('gio-native-build', {
		changes: { compile: ({ args }) => fs.rmSync(args[args.indexOf('-o') + 1]) }
	});
});

linux('only the eighteen output checks, all passed, give credit', async () => {
	const good = outputs();
	const more = (line) => good.replace('Native subreaper: ', `${line}\nNative subreaper: `);
	const [first, second, ...others] = OUTPUTS;
	const closed = (closure) => ({ stdout: outputs({ closure }) });
	for (const answer of [
		{ stdout: good, status: 1 },
		{ stdout: good, stderr: 'x' },
		{ stdout: outputs({ cases: OUTPUTS.slice(1) }) },
		{ stdout: outputs({ cases: [second, first, ...others] }) },
		{ stdout: outputs({ cases: [first, first, ...others] }) },
		{ stdout: outputs({ cases: [...OUTPUTS, 'more'] }) },
		{ stdout: more('native HTTP parent output: 18 passed, 0 failures, 18 checks') },
		{ stdout: more('Native subreaper: 2 adopted descendants physically reaped') },
		{ stdout: more('Native subreaper closure: {"adopted":2,"pending":0,"rescue":0}') },
		{ stdout: more('another line') },
		{ stdout: good.replace('0 failures', '1 failures') },
		{ stdout: good.replace('physically reaped', 'physically reaped?') },
		{ stdout: good.replace('Native subreaper: 2', 'a Native subreaper: 2') },
		{ stdout: outputs({ reaped: 3 }) },
		{ stdout: good.replace('{"adopted"', '{adopted') },
		closed({ adopted: 2, pending: 1, rescue: 0 }),
		closed({ adopted: 2, pending: 0, rescue: 1 }),
		closed({ adopted: '2', pending: 0, rescue: 0 }),
		closed({ adopted: 2, pending: 0, rescue: 0, more: 0 }),
		closed(null)
	])
		await refuses('output18', answered('output18', answer));
	for (const stdout of [
		outputs({ reaped: 0, closure: { rescue: 0, pending: 0, adopted: 0 } }),
		good.replaceAll('\n', '\r\n')
	])
		assert.equal((await qualify(answered('output18', { stdout }))).status, 0);
});

linux('only the thirty-one public cases, all passed, give credit', async () => {
	const old = publics().replace(/(Controls)\.test_\w+/g, '$1');
	for (const stderr of [old, publics().replaceAll('\n', '\r\n')])
		assert.equal((await qualify(answered('public30', { stderr }))).status, 0);
	const [[name, group], ...others] = PROVED;
	const all = `(${PROVED.map(([one]) => `${one}=ok`).join(', ')})`;
	const progress = (finished, running = 'none') =>
		`  public cases finished ${finished}; running: ${running}`;
	const good = publics();
	const last = PROVED.at(-1);
	for (const [answer, told] of [
		[{ stderr: good, status: 1 }, progress(`31/31 ${all}`)],
		[{ stderr: good, stdout: 'x' }, progress(`31/31 ${all}`)],
		[{ stderr: good.replace('31 tests', '30 tests') }, progress(`31/31 ${all}`)],
		[{ stderr: good.replace('\nOK\n', '\nOK (skipped=1)\n') }, progress(`31/31 ${all}`)],
		[{ stderr: `${good}OK\n` }, progress(`31/31 ${all}`)],
		[{ stderr: `${good}Ran 31 tests in 1s\n` }, progress(`31/31 ${all}`)],
		[{ stderr: `${good}a warning\n` }, progress(`31/31 ${all}`)],
		[{ stderr: good.replace(RULE, `${RULE}x`) }, progress(`31/31 ${all}`)],
		[{ stderr: good.replace(RULE, `x${RULE}`) }, progress(`31/31 ${all}`)],
		[{ stderr: publics([[name, 'PerHopControls'], ...others]) }, progress(`31/31 ${all}`)],
		[
			{ stderr: publics([...PROVED.slice(0, -1), [last[0], 'NativePublicControls']]) },
			progress(`31/31 ${all}`)
		],
		[
			{ stderr: publics(others) },
			progress(`30/31 (${others.map(([one]) => `${one}=ok`).join(', ')})`)
		],
		[
			{ stderr: publics([...PROVED, PROVED[0]]) },
			progress(`32/31 ${all.slice(0, -1)}, ${name}=ok)`)
		],
		[{ stderr: publics([...PROVED, ['test_other', group]]) }, progress(`31/31 ${all}`)],
		[
			{
				stderr: good.replace(
					`${name} (__main__.${group}.${name}) ... ok`,
					`${name} (__main__.${group}.${name}) ... FAIL`
				)
			},
			progress(`31/31 ${all.replace(`${name}=ok`, `${name}=not-ok`)}`)
		],
		[{ status: 1 }, progress('0/31')],
		[
			{
				status: 1,
				stderr: `${name} (__main__.${group}) ... ok\n${others[0][0]} (__main__.${group}) ... `
			},
			progress(`1/31 (${name}=ok)`, others[0][0])
		],
		[{ status: 1, stderr: 'x'.repeat(1024 * 1024 + 1) }, '  public case progress unavailable']
	])
		await refuses('public30', answered('public30', answer), [told]);
});

linux('a program is over when its owner said so, in its own words', async () => {
	const receipt = (change) => answered('modern', { stdout: curl('8.14.1'), receipt: change });
	for (const change of [
		{ schema: 2 },
		{ phase: 'public30' },
		{ pid: PID + 1 },
		{ state: 'open' },
		{ cancelled: true },
		{ cancelled: 0 },
		{ status: 1 },
		{ more: 1 },
		{ state: undefined }
	])
		await refuses('prerequisites', receipt(change));
	for (const spoil of [
		(file) => fs.chmodSync(file, 0o640),
		(file) => fs.linkSync(file, `${file}-too`),
		(file) => fs.rmSync(file),
		(file) => fs.writeFileSync(file, fs.readFileSync(file, 'utf8').padEnd(1025)),
		(file) => {
			fs.renameSync(file, `${file}-real`);
			fs.symlinkSync(`${file}-real`, file);
		}
	])
		await refuses('prerequisites', answered('modern', { stdout: curl('8.14.1'), spoil }));
	const wide = (file) => fs.writeFileSync(file, fs.readFileSync(file, 'utf8').padEnd(1024));
	assert.equal(
		(await qualify(answered('modern', { stdout: curl('8.14.1'), spoil: wide }))).status,
		0
	);
});

linux('a stop ends the run at once', async () => {
	for (const name of ['SIGTERM', 'SIGINT'])
		await refuses('prerequisites', {
			changes: { modern: () => void process.emit(name) },
			act: ({ started }) => assert.equal(started.length, 1)
		});
	await refuses('public30', { changes: { public30: () => void process.emit('SIGTERM') } }, [
		`  public cases finished 31/31 (${PROVED.map(([name]) => `${name}=ok`).join(', ')}); running: none`
	]);
	for (const [step, phase] of [
		['modern', 'prerequisites'],
		['flags', 'gio-native-build']
	])
		await atTheEnd((late) =>
			refuses(phase, {
				changes: { [step]: () => void late(1800000000000n) },
				act: ({ started }) => assert.equal(stepOf(started.at(-1)), step)
			})
		);
});

test('another system defers the qualification', async () => {
	const { platform } = process;
	const said = [];
	Object.defineProperty(process, 'platform', { value: 'darwin' });
	try {
		assert.equal(await require(RUNNER).run({ log: (line) => said.push(line) }), 0);
	} finally {
		Object.defineProperty(process, 'platform', { value: platform });
	}
	assert.deepEqual(said, ['[DEFERRED] Managed HTTP native qualification requires its Linux lane.']);
});

linux('the command ends as its run does', () => {
	const env = { ...process.env, ERGOPTI_MANAGED_NATIVE_MODERN_CURL: '' };
	const { status, stdout, stderr } = childProcess.spawnSync(process.execPath, [RUNNER], {
		encoding: 'utf8',
		env
	});
	assert.deepEqual(
		[status, stdout, stderr],
		[
			1,
			'',
			'[FAIL] Linux managed HTTP native prerequisites: admission or completed cleanup receipt refused.\n'
		]
	);
});

linux('a source of the run is a plain file, that does not move', async () => {
	const file = OWNED[3];
	const act = ({ started }) => assert.equal(started.length, 0);
	await moving(file, (other) =>
		refuses('prerequisites', {
			act,
			prepare({ temporary }) {
				other.file = path.join(temporary, 'link');
				fs.symlinkSync(path.join(ROOT, file), other.file);
			}
		})
	);
	await changingOnce(file, () => refuses('prerequisites', { act }));
	// The library that was built, and the proofs, are the ones of the run.
	await refuses('gio-native-build', {
		changes: { compile: ({ args }) => void linked(args[args.indexOf('-o') + 1]) }
	});
	const progress = `  public cases finished 31/31 (${PROVED.map(([name]) => `${name}=ok`).join(', ')}); running: none`;
	await refuses(
		'public30',
		{
			changes: {
				public30: ({ cwd }) => void fs.writeFileSync(path.join(cwd, 'QUALIFICATION.json'), '')
			}
		},
		[progress],
		SAID.slice(0, 2)
	);
});

linux('no other place than a folder is taken for the libraries or the compiler', async () => {
	// Such a folder exists, and is still refused for its name.
	for (const [name, phase] of [
		['LEGACY_LIBRARY_PATH', 'prerequisites'],
		['GIO_SYSROOT', 'gio-native-build']
	])
		for (const odd of ['\n', '\r', ...(name === 'GIO_SYSROOT' ? [] : [':'])])
			await refuses(phase, {
				prepare({ temporary, environment }) {
					const folder = path.join(temporary, `odd${odd}`);
					fs.mkdirSync(folder);
					environment[`ERGOPTI_MANAGED_NATIVE_${name}`] = folder;
				}
			});
});

// ==========================================
// ======= The owner of one program =========
// ==========================================

/** Owns one program that a double plays, at a time the case sets. */
async function own(given = {}) {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-owned-phase-'));
	const world = { work, time: 0n, killed: [], closed: [] };
	const child = Object.assign(new EventEmitter(), {
		pid: PID,
		exitCode: null,
		signalCode: null,
		kill(signal) {
			world.killed.push(signal);
			return given.kill ? given.kill() : true;
		}
	});
	world.child = child;
	world.receipt = path.join(work, 'one.owner');
	/** The program ends: its owner says so, then it closes. */
	world.end = (status = 0, change = {}) => {
		const kept = {
			schema: 1,
			phase: 'command',
			pid: PID,
			state: 'closed',
			cancelled: false,
			status
		};
		fs.writeFileSync(
			path.join(world.receipt, 'closed.json'),
			JSON.stringify({ ...kept, ...change }),
			{
				mode: 0o600
			}
		);
		child.exitCode = status;
		child.emit('close', status, null);
	};
	const { ownPhase, requestActiveCancellation, hasRetainedPhases } = require(RUNNER);
	Object.assign(world, { requestActiveCancellation, hasRetainedPhases });
	const answer = ownPhase({
		command: 'program',
		args: ['word'],
		env: {},
		cwd: work,
		work,
		label: 'one',
		worker: 'worker',
		owner: 'owner',
		ownerSha: 'sha',
		kind: 'command',
		budgetMs: 1000,
		gateDeadline: 10n ** 15n,
		clock: () => world.time,
		graceMs: 60000,
		spawnChild: (command, vector, options) => {
			world.sinks = options.stdio.slice(1);
			world.vector = vector;
			if (given.refuses) throw new Error('no');
			return child;
		},
		...given.phase
	});
	const { closeSync } = fs;
	try {
		await given.act?.(world, answer);
		return { ...(await answer), world };
	} finally {
		fs.closeSync = closeSync;
		assert.equal(hasRetainedPhases(), given.held === true, 'what is held is told');
		fs.rmSync(work, { recursive: true, force: true });
	}
}
const ended = (more) => ({ status: 0, signal: null, error: null, stdout: '', stderr: '', ...more });
const told = ({ world, ...answer }) => answer;
/** Lets the watcher of the owner look again. */
const watched = () => new Promise((resolve) => setTimeout(resolve, 60));

linux('a program has the time of its budget, and of what is left of the run', async () => {
	const seconds = async (budgetMs, gateDeadline, time = 0n) => {
		const { world } = await own({
			phase: { budgetMs, gateDeadline, clock: () => time },
			act({ child, end }) {
				child.emit('spawn');
				end();
			}
		});
		return world.vector[world.vector.indexOf('--budget') + 1];
	};
	const far = 10n ** 15n;
	assert.equal(await seconds(1000, far), '1');
	assert.equal(await seconds(1000, 500000000n), '0.5');
	assert.equal(await seconds(3600000, far), '1800');
	const none = await own({ phase: { budgetMs: 0 } });
	assert.deepEqual(told(none), ended({ status: null, error: 'acquisition_refused' }));
	assert.equal(none.world.vector, undefined, 'nothing is started without time');
	const late = await own({
		act(world) {
			world.child.emit('spawn');
			world.time = 1000000000n;
			world.end();
		}
	});
	assert.deepEqual(told(late), ended({ error: 'deadline' }));
});

linux('a program out of time, or that says too much, is asked once to stop', async () => {
	const late = await own({
		async act(world) {
			world.child.emit('spawn');
			world.time = 999999999n;
			await watched();
			assert.deepEqual(world.killed, []);
			world.time = 1000000000n;
			await watched();
			world.time = 0n;
			world.end(1, { cancelled: true });
		}
	});
	assert.deepEqual(
		[told(late), late.world.killed],
		[ended({ status: 1, error: 'deadline' }), ['SIGTERM']]
	);
	const bound = 1024 * 1024;
	const long = await own({
		async act(world) {
			world.child.emit('spawn');
			fs.writeSync(world.sinks[0], 'x'.repeat(bound));
			await watched();
			assert.deepEqual(world.killed, [], 'the last size that is read');
			fs.writeSync(world.sinks[0], 'x');
			await watched();
			world.end(1);
		}
	});
	assert.equal(long.error, 'capture_bound');
	assert.deepEqual([long.stdout, long.world.killed], ['', ['SIGTERM']]);
	const full = await own({
		act(world) {
			world.child.emit('spawn');
			fs.writeSync(world.sinks[1], 'y'.repeat(bound));
			world.end();
		}
	});
	assert.deepEqual([full.error, full.stderr.length], [null, bound]);
	const { fstatSync } = fs;
	const blind = await own({
		async act(world) {
			world.child.emit('spawn');
			fs.fstatSync = () => {
				throw new Error('blind');
			};
			await watched();
			fs.fstatSync = fstatSync;
			world.end(1);
		}
	});
	assert.equal(blind.error, 'capture_observation_refused');
});

linux('a stop waits for a program that starts, and never asks one that ended', async () => {
	const early = await own({
		act(world) {
			world.requestActiveCancellation();
			assert.deepEqual(world.killed, [], 'it has no number yet');
			world.child.emit('spawn');
			world.requestActiveCancellation();
			world.end(1);
		}
	});
	assert.deepEqual([early.error, early.world.killed], ['caller_cancelled', ['SIGTERM']]);
	for (const [field, value] of [
		['exitCode', 0],
		['signalCode', 'SIGKILL']
	]) {
		const over = await own({
			act(world) {
				world.child.emit('spawn');
				world.child[field] = value;
				world.requestActiveCancellation();
				world.end();
			}
		});
		assert.deepEqual([over.error, over.world.killed], ['caller_cancelled', []]);
	}
	for (const kill of [
		() => false,
		() => {
			throw new Error('gone');
		}
	]) {
		// The first reason is the one that is told.
		const refused = await own({
			kill,
			act(world) {
				world.child.emit('spawn');
				world.requestActiveCancellation();
				world.end(1);
			}
		});
		assert.deepEqual([refused.error, refused.world.killed.length], ['caller_cancelled', 1]);
	}
});

linux('a program that does not start, or is not said closed, is a failure', async () => {
	const absent = await own({
		act({ child }) {
			child.pid = undefined;
			child.emit('error', new Error('ENOENT'));
			child.emit('close', -2, null);
		}
	});
	assert.deepEqual(told(absent), ended({ status: -2, error: 'spawn_refused' }));
	const refused = await own({ refuses: true });
	assert.deepEqual(told(refused), ended({ status: null, error: 'acquisition_refused' }));
	const silent = await own({
		act({ child }) {
			child.emit('spawn');
			child.emit('close', 0, null);
		}
	});
	assert.deepEqual(told(silent), ended({ error: 'closure_receipt_refused' }));
	const other = await own({
		act({ child, end }) {
			child.emit('spawn');
			end(0, { pid: PID + 1 });
		}
	});
	assert.deepEqual(told(other), ended({ error: 'native_closure_unknown' }));
	const twice = await own({
		act({ child, end }) {
			child.emit('spawn');
			end();
			child.emit('close', 1, 'SIGKILL');
		}
	});
	assert.deepEqual(told(twice), ended());
});

test('a receipt is the whole one of this program', () => {
	const { phaseReceipt } = require(RUNNER);
	const good = {
		schema: 1,
		phase: 'command',
		pid: 1,
		state: 'closed',
		cancelled: false,
		status: 0
	};
	const read = (change, pid = 1, status = 0) =>
		Boolean(phaseReceipt({ ...good, ...change }, pid, 'command', status));
	assert.equal(read(), true);
	assert.equal(read({ status: 1 }, 1, 1), true);
	assert.equal(read({ status: 1, cancelled: true }, 1, 1), true);
	for (const [change, pid, status] of [
		[{ pid: 0 }, 0],
		[{ pid: -1 }, -1],
		[{ pid: 1.5 }, 1.5],
		[{ status: 2 }, 1, 2],
		[{ status: '0' }, 1, '0'],
		[{ status: 1 }],
		[{ cancelled: true }]
	])
		assert.equal(read(change, pid, status), false, JSON.stringify(change));
	for (const odd of [null, undefined, 'x']) assert.ok(!phaseReceipt(odd, 1, 'command', 0));
});
