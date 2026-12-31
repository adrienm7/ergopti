// tools/test/outside_lots/releases/runs/nix_package_moments.test.cjs

/**
 * ==============================================================================
 * MODULE: Nix Package Moments Test
 * DESCRIPTION:
 * When the Nix run stops matters as much as why: the place it names, what it leaves in
 * its folder and what it still listens to are the ones of that moment, and no package is
 * called admitted once the time is over.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
	ROOT,
	atTheEnd,
	linked,
	linux,
	moving,
	program,
	whenTouched
} = require('../../support/native_run_world.cjs');
const {
	COMMAND,
	DERIVATION,
	INPUTS,
	OUT,
	RUNNER,
	accepted,
	admit,
	observed,
	refuses,
	spool
} = require('../../support/nix_package_world.cjs');

const LIMIT = 1800000000000n;
const REFUSAL = { message: 'Nix native admission refused' };
const made = ({ temporary }) =>
	fs.readdirSync(temporary).filter((name) => name.startsWith('ergopti-nix-native-'));

/** Runs a case in a folder of its own. */
async function inFolder(act) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-nix-moments-'));
	try {
		await act((name) => path.join(folder, name), folder);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

linux('a run whose time is over before it starts makes no folder', () =>
	atTheEnd(async (late) => {
		const { bigint } = process.hrtime;
		process.hrtime.bigint = () => {
			late(LIMIT);
			return bigint();
		};
		await refuses('source-admission', { act: (inside) => assert.deepEqual(made(inside), []) });
	})
);

linux('a package looked at last as the time ends is not admitted', () =>
	atTheEnd((late) =>
		whenTouched(
			'readFileSync',
			(place) => place.endsWith(`/bin/${COMMAND}`),
			(time) => time === 2 && late(LIMIT),
			() =>
				refuses(
					'final-source-and-closure',
					{
						act: (inside) =>
							assert.equal(fs.existsSync(path.join(inside.work(), 'ADMISSION.json')), false)
					},
					accepted('final-source-and-closure')
				)
		)
	)
);

linux('an admission written as the time ends is not said', () =>
	atTheEnd((late) =>
		whenTouched(
			'writeFileSync',
			(place) => place.endsWith('ADMISSION.json'),
			() => late(LIMIT),
			() =>
				refuses(
					'receipt-publication',
					{},
					observed('final-source-and-closure', 'clock_or_cancel_fence')
				)
		)
	)
);

linux('the place of the last program is told, whatever happened to it', async () => {
	await refuses(
		'cli-version',
		{
			changes: {
				version() {
					throw new Error('the owner itself failed');
				}
			}
		},
		observed('cli-version', 'owned_phase', {
			status: 'unknown',
			signal: 'unknown',
			owner: 'unknown'
		})
	);
	// The list of another file than the one that was created.
	await refuses(
		'checkout',
		{
			changes: {
				inventory(phase) {
					const { stdout } = spool(phase);
					const receipt = JSON.parse(stdout);
					return { stdout: `${JSON.stringify({ ...receipt, ino: `${receipt.ino}1` })}\n` };
				}
			}
		},
		observed('checkout', 'execution_source_fence')
	);
});

linux('what the run leaves is private, and as far as it went', async () => {
	const { status } = await admit(
		{ prepare: ({ temporary }) => fs.chmodSync(temporary, 0o2700) },
		(inside) => assert.equal(fs.statSync(inside.work()).mode & 0o7777, 0o700)
	);
	assert.equal(status, 0);
	await moving(INPUTS[0], (other) =>
		refuses('execution-source', {
			prepare: ({ temporary }) => void (other.file = path.join(temporary, 'none')),
			act: (inside) =>
				assert.deepEqual(fs.readdirSync(path.join(inside.work(), 'execution-source')), [])
		})
	);
	await refuses('local-store', {
		prepare({ place }) {
			for (const name of ['/nix/store', '/nix/var/nix']) {
				fs.rmSync(place(name), { recursive: true });
				fs.writeFileSync(place(name), '', { mode: 0o755 });
			}
		}
	});
});

linux('a stop is still heard while a program is held', () =>
	refuses(
		'cli-version',
		{
			changes: { version: (_phase, inside) => void (inside.retained = true) },
			act() {
				for (const name of ['SIGTERM', 'SIGINT'])
					assert.ok(process.listeners(name).some((one) => one.name === 'cancel'));
			}
		},
		observed('cli-version', 'result_or_physical_debt_gate', { retained: true })
	)
);

linux('a device, a link or the mark alone is told apart from a program', () =>
	inFolder((_at, folder) => {
		const { cleanEnvironment, nativeExecutableHash } = require(RUNNER);
		assert.throws(
			() => cleanEnvironment({ SSL_CERT_FILE: '/dev/null' }, '/h', '/c', '/t'),
			REFUSAL
		);
		const file = program(folder, 'nix', '');
		assert.match(nativeExecutableHash(file), /^[0-9a-f]{64}$/);
		linked(file);
		assert.throws(() => nativeExecutableHash(file), REFUSAL);
		assert.throws(() => nativeExecutableHash(folder), REFUSAL);
	})
);

linux('the receipt of the list has a bound, and its phase a fence on both sides', () =>
	inFolder(async (at) => {
		const { gitInventory, gitInventoryReceipt, outputReceipt } = require(RUNNER);
		const uid = String(process.getuid());
		const receipt = (length) => {
			const value = { schema: 1, dev: '1', ino: '0', uid, mode: 0o600, nlink: 1 };
			const missing = length - JSON.stringify(value).length - 1;
			return { ...value, dev: '1'.repeat(1 + missing) };
		};
		const told = (stdout) => gitInventoryReceipt({ status: 0, signal: null, stdout, stderr: '' });
		const text = (length) => `${JSON.stringify(receipt(length))}\n`;
		assert.equal(text(1024).length, 1024);
		assert.deepEqual(told(text(1024)), receipt(1024));
		for (const length of [1025, 2000]) assert.throws(() => told(text(length)), REFUSAL);
		let started = 0;
		const over = () => {
			throw new Error('over');
		};
		const phase = async () => void (started += 1);
		await assert.rejects(gitInventory(phase, ROOT, 'helper', at('list'), over), {
			message: 'over'
		});
		assert.equal(started, 0);
		const outputs = { '': 'x', out: OUT };
		assert.throws(() => outputReceipt([{ drvPath: DERIVATION, outputs }]), REFUSAL);
	})
);
