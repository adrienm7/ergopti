// tools/test/outside_lots/releases/runs/managed_http_receipts.test.cjs

/**
 * ==============================================================================
 * MODULE: Managed HTTP Receipts Test
 * DESCRIPTION:
 * The native run of the HTTP client counts only complete proofs: the exact words of
 * its eighteen output checks and thirty-one public cases, each closed by its owner,
 * and never one that was stopped or came too late.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { atTheEnd, linux } = require('../../support/native_run_world.cjs');
const {
	OUTPUTS,
	PID,
	PROVED,
	RULE,
	answered,
	curl,
	outputs,
	publics,
	qualify,
	refuses,
	stepOf,
	told
} = require('../../support/managed_http_world.cjs');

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

linux('a stop or the end of the time between two programs starts no other', async () => {
	const { readFileSync } = fs;
	/** Something happens while the run reads what the snapshot wrote. */
	const between = async (happens) => {
		fs.readFileSync = (name, ...rest) => {
			if (String(name).endsWith('ADMISSION.json')) happens();
			return readFileSync(name, ...rest);
		};
		try {
			await refuses('gio-native-build', {
				act: ({ started }) => assert.equal(stepOf(started.at(-1)), 'snapshot')
			});
		} finally {
			fs.readFileSync = readFileSync;
		}
	};
	await between(() => process.emit('SIGTERM'));
	await atTheEnd((late) => between(() => late(1800000000000n)));
	// The last word is said, and the run is stopped before its proof is written.
	const last = async (happens) => {
		const said = [];
		const { status } = await qualify(
			{
				options: {
					log(line) {
						said.push(line);
						if (/public transport/.test(line)) happens();
					}
				}
			},
			({ at }) => assert.equal(fs.existsSync(at('QUALIFICATION.json')), false)
		);
		assert.deepEqual([status, said.length], [1, 2]);
	};
	await last(() => process.emit('SIGINT'));
	await atTheEnd((late) => last(() => late(1800000000000n)));
});
