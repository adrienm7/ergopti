// tools/test/mutation/tools/bench-ahk/ahk-reload-trace.test.js

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Key Trace Tests
 * DESCRIPTION:
 * dev/ahk-reload-trace.cjs on reports written by hand and on a private copy of a
 * few files: which press was lost, what is shown around it, and the lines added
 * to the traced driver.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import loader from '../lib/load.cjs';

const api = loader.load('dev/ahk/ahk-reload-trace.cjs').exports;

/** A report from « p10 c20 » words. */
const report = (words) =>
	words
		.split(' ')
		.map((word) => `${word[0]} ${word.slice(1)}${word[0] === 'c' ? ' 233' : ''}`)
		.join('\n');
const lost = (words) => [...api.lostPresses(report(words))];

test('a press with no character of its own is the lost one', () => {
	assert.deepEqual(lost('p10 c20 p30 c40'), []);
	assert.deepEqual(lost('p10 c20 p30'), [30]);
	assert.deepEqual(lost('p10 p30 c40'), [10]);
	assert.deepEqual(lost('p10 c20 p30 p2000 c2010'), [30]);
	assert.deepEqual(lost('p10 p20 p3000 c3010'), [10, 20]);
});

test('a press that gave two characters does not make up for a lost one', () => {
	assert.deepEqual(lost('p10 c11 c12 p2000 p4000 c4010'), [2000]);
});

test('a character a little late still belongs to its press', () => {
	assert.deepEqual(lost('p10 p20 p30 c700 c710 c720'), []);
});

test('blank lines and other events are not presses', () => {
	assert.deepEqual([...api.lostPresses('r 1\n\n  p 10\nb 15\nc 20 233\n')], []);
});

test('a report that cannot be paired is refused', () => {
	assert.throws(() => api.lostPresses(report(Array(41).fill('c5').join(' '))), {
		message: 'The presses and the characters of this report do not match.'
	});
	assert.deepEqual(lost(Array(40).fill('c5').join(' ')), []);
});

test('each loss shows what both sides did within 250 ms, in order', () => {
	const trace = [
		'2760 7 too late',
		'2250 7 key taken here',
		'',
		'1749 7 too early',
		'1750 7 hooks go'
	].join('\n');
	const shown = api.describeLosses(report('p2000 c2251 p3000 c3010'), trace);
	assert.equal(api.describeLosses(report('p10 c20'), trace).length, 0);
	assert.deepEqual([...shown], []);
	assert.deepEqual(
		[...api.describeLosses(report('p2000 p3000 c3010'), trace)],
		[
			'-250 ms  driver 7 hooks go\n0 ms  typist p\n250 ms  driver 7 key taken here\n760 ms  driver 7 too late'
		]
	);
});

test('the constants a caller reads', () => {
	assert.equal(api.SLOW_KEY_MS, 100);
});

test('the traced driver writes one line per event, in the ledger of the run', () => {
	const code = api.traceFunctions();
	assert.match(
		code,
		/^_ReloadTrace\(What\) \{\n\tstatic Trace := FileOpen\(.*\n\tTrace\.Write\(A_TickCount \. " " \. ProcessExist\(\)/
	);
	assert.ok(
		code.includes('EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER") . ".keys" . ProcessExist(), "a")')
	);
	assert.ok(code.includes('\n_ReloadTraceQueued() {\n'));
	assert.ok(code.includes('"UInt", 0x400, "UInt", 0x401, "UInt", 0)'));
	assert.ok(code.endsWith('NumGet(Msg, 32, "UInt"))\n}\n'));
});

const SERVER = 'layouts/engine/layout.ahk';
const SERVED = '\tif !GameKeys_TryHold(ScanCode, KeyChar)\n';
const FILES = {
	[SERVER]: `a\n${SERVED}b\n`,
	'layouts/engine/keylayout/game_keys.ahk': 'a\n\tSendEvent(Keys)\nb\n',
	'core/lifecycle/engine/shutdown/key_release.ahk':
		'\treturn RemoveFn.Call()\n\tRestoreFn.Call()\n\tState["waits"] += 1\n',
	'core/lifecycle/engine/reload/handover.ahk': '\tSignaled := PLC_SetEventHandle(x)\n'
};

/** A private copy holding the statements the trace goes before. */
function copy(t, files = FILES) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'reload-trace-test-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [name, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
		fs.writeFileSync(path.join(root, name), text);
	}
	return root;
}

const read = (root, name) => fs.readFileSync(path.join(root, name), 'utf8');

test('each traced statement gets its line just before it', (t) => {
	const root = copy(t);
	api.traceKeys(root);
	assert.deepEqual(
		Object.keys(FILES).map((name) => read(root, name)),
		[
			`a\n\t_ReloadTrace("key taken")\n${SERVED}b\n`,
			'a\n\t_ReloadTrace("typed " . Keys)\n\tSendEvent(Keys)\nb\n',
			'\t_ReloadTrace("hooks go")\n\treturn RemoveFn.Call()\n' +
				'\t_ReloadTrace("hooks come back")\n\tRestoreFn.Call()\n' +
				'\t_ReloadTrace(_ReloadTraceQueued())\n\tState["waits"] += 1\n',
			'\t_ReloadTrace("keys released")\n\tSignaled := PLC_SetEventHandle(x)\n'
		]
	);
});

test('a slow key waits before it is served', (t) => {
	const root = copy(t);
	api.slowKeys(root);
	assert.equal(
		read(root, SERVER),
		`a\n\tSlowKeyFrom := A_TickCount\n\twhile A_TickCount - SlowKeyFrom < 100\n\t\tcontinue\n${SERVED}b\n`
	);
});

test('a statement missing or present twice is refused', (t) => {
	for (const text of ['a\n', `${SERVED}${SERVED}`]) {
		const root = copy(t, { [SERVER]: text });
		assert.throws(() => api.slowKeys(root), {
			message:
				`${path.join(root, SERVER)} no longer holds « if !GameKeys_TryHold(ScanCode, KeyChar) » once; ` +
				'this seam must follow.'
		});
		assert.equal(read(root, SERVER), text);
	}
});

test('the traces of every driver of one ledger are read together, and no other file', (t) => {
	const root = copy(t, {
		ledger: 'x',
		'ledger.keys7': 'a\n',
		'ledger.keys9': 'b\n',
		'ledger.end': 'done',
		'other.keys7': 'no\n'
	});
	assert.equal(api.readTrace(path.join(root, 'ledger')), 'a\nb\n');
});

test('padded report and trace lines are read like the others', () => {
	assert.deepEqual([...api.lostPresses('  p 10\n  p 30')], [10, 30]);
	const [shown] = api.describeLosses('  p 2000\np 3000\n  c 3010 233', '  1750 7 hooks go');
	assert.equal(shown, '-250 ms  driver 7 hooks go\n0 ms  typist p');
});

test('a character in the same millisecond as its press belongs to it', () => {
	assert.deepEqual(lost('p10 c10'), []);
});

test('the fields of a typist line stay apart', () => {
	const [shown] = api.describeLosses(report('p2000 p3000 c3010'), '');
	assert.equal(shown, '0 ms  typist p');
	const [next] = api.describeLosses(report('p2000 c2001 p2100 p9000 c9010'), '');
	assert.match(next, /^-99 ms {2}typist c 233$/m);
});

test('more lost presses than a pairing can follow are refused', () => {
	assert.throws(() => api.lostPresses(report(Array(41).fill('p5').join(' '))), {
		message: 'The presses and the characters of this report do not match.'
	});
});

test('a character worth as much as two unpaired events stays paired', () => {
	assert.deepEqual(lost('p0 c1600'), []);
	assert.deepEqual(lost('p0 c1601'), [0]);
});

test('a long report with every press answered loses none', () => {
	const words = Array.from({ length: 21 }, (_, index) => `p${index * 1000} c${index * 1000 + 5}`);
	assert.deepEqual(lost(words.join(' ')), []);
});
