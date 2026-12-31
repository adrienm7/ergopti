// tools/test/outside_lots/releases/runs/nix_package_refusals.test.cjs

/**
 * ==============================================================================
 * MODULE: Nix Package Refusals Test
 * DESCRIPTION:
 * When the Nix package is refused, the lane says where and why in fixed words, and
 * nothing of what is private. This holds those words, a stop, the end of the time,
 * what is held or already there, and the command itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { atTheEnd, changingOnce, linux } = require('../../support/native_run_world.cjs');
const repoPaths = require('../../../../lib/repo-paths.cjs');
const {
	HEAD,
	INPUTS,
	REFUSED,
	RUNNER,
	SUMMARY,
	accepted,
	answered,
	observed,
	refuses,
	spool
} = require('../../support/nix_package_world.cjs');

const GATE = 'result_or_physical_debt_gate';

/** What Nix writes when a build fails, by the kind it is told as. */
function buildFailures() {
	const drv = "'/nix/store/x.drv'";
	return {
		evaluation: [
			" \terror: attribute 'luv' missing; more",
			"error: undefined variable 'luv'",
			'error: cannot coerce a set to a string'
		],
		'nixpkgs-requirements': [
			'\t This version of Nixpkgs requires an implementation of Nix with the following features: x'
		],
		fetch: [
			"error: unable to download 'https://private'",
			"\terror: failed to fetch 'x' again",
			"error: unable to fetch 'x'"
		],
		builder: [
			`error: builder for ${drv} failed with exit code 1`,
			`  error: builder for ${drv} failed with exit code 127; last lines`
		],
		dependency: [
			`error: 1 dependencies of derivation ${drv} failed to build`,
			`\terror: 123456 dependencies of derivation ${drv} failed to build; more`
		],
		'disk-space': [
			'error: No space left on device',
			' error: writing to file: No space left on device; more'
		],
		unknown: [
			'',
			"an error: attribute 'luv' missing",
			"error: attribute 'luv' missing here",
			'the This version of Nixpkgs requires an implementation of Nix with the following features:',
			"an error: unable to fetch 'x'",
			`error: builder for ${drv} failed with exit code 0`,
			`error: builder for ${drv} failed with exit code 1a`,
			`error: 0 dependencies of derivation ${drv} failed to build`,
			`error: 1 dependencies of derivation ${drv} failed to build it`,
			'error: No space left on device sda'
		],
		unavailable: ['\0', '\u001b[31m', '\ufffd', 'a\rb', 'x'.repeat(1024 * 1024 + 1), 7]
	};
}

linux('a program that fails is told by fixed words only', async () => {
	for (const [answer, facts] of [
		[{ status: 1 }, { status: 1 }],
		[{ status: 255 }, { status: 255 }],
		[{ status: 256 }, { status: 'unknown' }],
		[{ status: -1 }, { status: 'unknown' }],
		[
			{ status: null, signal: 'SIGHUP' },
			{ status: 'unknown', signal: 'other' }
		],
		[
			{ status: undefined, signal: 'private' },
			{ status: 'unknown', signal: 'other' }
		],
		[
			{ status: 1, signal: undefined },
			{ status: 1, signal: 'unknown' }
		],
		[
			{ status: 1, error: undefined },
			{ status: 1, owner: 'unknown' }
		],
		[{ error: 'private' }, { owner: 'other' }],
		...['SIGTERM', 'SIGKILL', 'SIGINT', 'SIGABRT', 'SIGSEGV'].map((signal) => [
			{ status: null, signal },
			{ status: 'unknown', signal }
		]),
		...[
			...['owned_cleanup_pending', 'deadline', 'caller_cancelled', 'cancel_refused'],
			...['capture_bound', 'capture_observation_refused', 'spawn_refused', 'acquisition_refused'],
			...['native_closure_unknown', 'sink_closure_unknown']
		].map((error) => [{ error }, { owner: error }])
	])
		await refuses('cli-version', answered('version', answer), observed('cli-version', GATE, facts));
});

linux('a build that fails is classed, and none of its words is told', async () => {
	const told = (kinds) => [
		`NIX_NATIVE_BUILD_ERROR_KINDS kinds=${kinds}`,
		`::error title=Nix native build classification::NIX_NATIVE_BUILD_ERROR_KINDS kinds=${kinds}`
	];
	const failed = (stderr, more) => answered('build', { status: 1, stderr, ...more });
	const gate = (facts) => observed('native-build', GATE, { status: 1, ...facts });
	const lines = buildFailures();
	for (const [kind, texts] of Object.entries(lines))
		for (const text of texts) {
			const body = typeof text === 'string' && !/[\0\r]/.test(text) ? `before\n${text}` : text;
			await refuses('native-build', failed(body), [...gate(), ...told(kind)]);
		}
	await refuses('native-build', failed('x'.repeat(1024 * 1024)), [...gate(), ...told('unknown')]);
	await refuses(
		'native-build',
		failed(`${lines.evaluation[1]}\n${lines.fetch[2]}\n${lines['disk-space'][0]}\n`),
		[...gate(), ...told('evaluation,fetch,disk-space')]
	);
	await refuses('native-build', failed('x', { status: 255 }), [
		...gate({ status: 255 }),
		...told('unknown')
	]);
	// A build stopped from outside says nothing of the package.
	for (const [more, facts] of [
		[{ signal: 'SIGKILL' }, { signal: 'SIGKILL' }],
		[{ error: 'deadline' }, { owner: 'deadline' }],
		[
			{ status: 0, error: 'deadline' },
			{ status: 0, owner: 'deadline' }
		],
		[{ status: 256 }, { status: 'unknown' }],
		[{ status: 1.5 }, { status: 'unknown' }]
	])
		await refuses('native-build', failed('x', more), gate(facts));
	await refuses(
		'native-build',
		{ changes: { build: (_phase, inside) => void (inside.retained = true) } },
		observed('native-build', GATE, { retained: true })
	);
});

linux('a stop ends the run at once', async () => {
	for (const name of ['SIGTERM', 'SIGINT'])
		await refuses(
			'checkout',
			{
				changes: { head: () => void process.emit(name) },
				act(inside) {
					assert.deepEqual([inside.stopped, inside.started.length], [1, 1]);
					assert.ok(!process.listeners(name).some((one) => one.name === 'cancel'));
				}
			},
			observed('checkout', 'clock_or_cancel_fence')
		);
	await atTheEnd((late) =>
		refuses(
			'checkout',
			{ changes: { head: () => void late(1800000000000n) } },
			observed('checkout', 'clock_or_cancel_fence')
		)
	);
});

test('another system gives no credit', async () => {
	const { platform } = process;
	const failed = [];
	Object.defineProperty(process, 'platform', { value: 'darwin' });
	try {
		assert.equal(await require(RUNNER).run({ error: (line) => failed.push(line) }), 1);
	} finally {
		Object.defineProperty(process, 'platform', { value: platform });
	}
	assert.deepEqual(failed, ['[FAIL] Genuine Nix native admission requires Linux; no credit.']);
});

linux('the command counts a receipt, or runs alone', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-nix-evidence-'));
	const at = (name) => path.join(folder, name);
	const env = { ...process.env, ERGOPTI_NIX_EXPECTED_HEAD: '', GITHUB_SHA: '' };
	const command = (...words) => {
		const answer = spawnSync(process.execPath, [RUNNER, ...words], { encoding: 'utf8', env });
		return [answer.status, answer.stdout, answer.stderr];
	};
	try {
		const receipt = `Nix native source: ${HEAD}\n${SUMMARY}\n`;
		fs.writeFileSync(at('good'), receipt);
		fs.writeFileSync(at('long'), receipt.padEnd(4097));
		fs.symlinkSync(at('good'), at('link'));
		assert.deepEqual(command('--evidence', at('good'), HEAD), [0, '7\n', '']);
		const refused = [1, '', '[FAIL] Nix native evidence refused.\n'];
		for (const [name, head] of [
			['good', 'b'.repeat(40)],
			['long', HEAD],
			['link', HEAD],
			['none', HEAD]
		])
			assert.deepEqual(command('--evidence', at(name), head), refused, name);
		const wrong = [1, '', '[FAIL] Nix native arguments refused.\n'];
		for (const words of [
			['--evidence', at('good')],
			['--evidence', at('good'), HEAD, 'more'],
			['--other', at('good'), HEAD],
			['x']
		])
			assert.deepEqual(command(...words), wrong, words.join(' '));
		assert.deepEqual(command(), [
			1,
			'',
			`${REFUSED}\n::error::Nix native admission failed at checkpoint=source-admission; no native credit.\n`
		]);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

linux('what is held or already there gives no credit', async () => {
	const inventory = (phase, inside) => {
		inside.retained = true;
		return spool(phase);
	};
	await refuses(
		'checkout',
		{ changes: { inventory } },
		observed('checkout', GATE, { retained: true })
	);
	for (const [step, name, checkpoint, last] of [
		['inventory', 'SOURCE.json', 'checkout', observed('checkout', 'execution_source_fence')],
		['runtime', 'ADMISSION.json', 'receipt-publication', accepted('final-source-and-closure')]
	])
		await refuses(
			checkpoint,
			{
				changes: {
					[step](phase, inside) {
						fs.writeFileSync(path.join(inside.work(), name), '');
						return undefined;
					}
				}
			},
			last
		);
	await changingOnce(INPUTS[3], () =>
		refuses('execution-source', { act: ({ started }) => assert.equal(started.length, 0) })
	);
	// The store must also let us in.
	const { accessSync } = fs;
	fs.accessSync = (name, ...rest) => {
		if (String(name).endsWith('nix/store')) throw new Error('closed');
		return accessSync(name, ...rest);
	};
	try {
		await refuses('local-store');
	} finally {
		fs.accessSync = accessSync;
	}
});

linux('the pin that is read is one of a published release', async () => {
	const pin = path.join(repoPaths.abs('tools.build'), 'nix/nixpkgs-pin.json');
	const { readFileSync } = fs;
	fs.readFileSync = (name, ...rest) =>
		name === pin ? Buffer.from('{}') : readFileSync(name, ...rest);
	try {
		await refuses('nixpkgs-pin', {}, accepted('cli-version'));
	} finally {
		fs.readFileSync = readFileSync;
	}
});
