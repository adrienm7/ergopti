// tests/runner.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Runner Of The Checks
 * DESCRIPTION:
 * Every way a check can fail is a red of the run, told before the next one starts and
 * written where a killed run leaves it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const net = require('node:net');
const path = require('node:path');
const { test } = require('node:test');
const { planted, runPlanted } = require('./helpers/planted_checks.cjs');

const GREEN = planted('green', '');
const RED = planted('red', 'console.log("said"); console.error("why"); process.exitCode = 3');
const isPosix = process.platform !== 'win32';

/** The result rows of a run, by check. */
const endsOf = (rows) =>
	Object.fromEntries(
		rows
			.filter((row) => row.type === 'result')
			.map((row) => [row.check_id, [row.status, row.exit_code, row.signal, row.error_code]])
	);

test('the journal tells the run, each check and the end', async (t) => {
	const before = performance.now();
	const { isGreen, rows, folder } = await runPlanted(t, [GREEN, RED]);
	const elapsed = performance.now() - before;
	assert.equal(isGreen, false);
	const [first, second] = rows.filter((row) => row.type === 'result').map((row) => row.duration_ms);
	const total = rows.at(-1).duration_ms;
	assert.ok(first > 0 && second > 0 && total >= first + second);
	assert.ok(total <= elapsed, 'the run alone is counted');
	const name = (id, ordinal) => ({
		ordinal,
		check_id: id,
		global_ordinal: 7,
		name: `planted ${id}`
	});
	const end = (status, code) => ({ status, exit_code: code, signal: null, error_code: null });
	assert.deepEqual(rows, [
		{
			type: 'suite',
			schema_version: 1,
			suite: 'planted',
			planned_count: 2,
			jobs: 1,
			platform: process.platform,
			architecture: process.arch,
			node_version: process.version
		},
		{ type: 'start', ...name('green', 1) },
		{
			type: 'result',
			...name('green', 1),
			reproduce: 'run green',
			...end('PASS', 0),
			duration_ms: first
		},
		{ type: 'start', ...name('red', 2) },
		{
			type: 'result',
			...name('red', 2),
			reproduce: 'run red',
			...end('FAIL', 3),
			duration_ms: second
		},
		{
			type: 'complete',
			executed_count: 2,
			passed: 1,
			failed: 1,
			child_duration_ms: Math.round((first + second) * 1000) / 1000,
			duration_ms: total
		}
	]);
	for (const duration of [first, second, total])
		assert.equal(duration, Math.round(duration * 1000) / 1000, 'no finer than a microsecond');
	const mode = fs.statSync(path.join(folder, 'timings.ndjson')).mode & 0o777;
	if (isPosix) assert.equal(mode, 0o600);
});

test('one at a time, each check is told before and after, a red at once', async (t) => {
	const told = [];
	const lines = [];
	const { folder } = await runPlanted(t, [RED, GREEN], {
		onRed: ({ check }) => told.push([check.id, lines.length]),
		say: (line) => lines.push(line.replace(/\d+\.\d{3} ms/, '<ms>'))
	});
	const kept = path.join(folder, 'failures', 'red');
	assert.deepEqual(lines.slice(0, 22), [
		'',
		'Planted checks',
		'==================================================',
		`Timing journal: ${path.join(folder, 'timings.ndjson')}`,
		'',
		'  RUNNING 1/2 — planted red',
		'  FAIL 1/2 — planted red',
		'    duration: <ms> (1/2)',
		'  ✗ planted red',
		'    reproduce: run red',
		'    process: status=3 signal=none error=none',
		'    stdout:',
		'    said',
		'',
		'    stderr:',
		'    why',
		'',
		`    Captured failure output: ${kept}`,
		'    Retained returned UTF-8 text or thrown spawn diagnostics only; maxBuffer=1048576 bytes. Uncaptured or child-truncated output is unknown.',
		'  RUNNING 2/2 — planted green',
		'  PASS 2/2 — planted green',
		'    duration: <ms> (2/2)'
	]);
	assert.deepEqual(told, [['red', 8]], 'told before its lines');
});

test('the whole output of a red is kept, its receipt beside it', async (t) => {
	const { folder } = await runPlanted(t, [
		GREEN,
		planted('red', 'console.log("é🙂"); process.exit(2)')
	]);
	assert.deepEqual(fs.readdirSync(path.join(folder, 'failures')), ['red'], 'a green keeps nothing');
	const kept = path.join(folder, 'failures', 'red');
	const read = (name) => fs.readFileSync(path.join(kept, name), 'utf8');
	assert.deepEqual([read('stdout.txt'), read('stderr.txt')], ['é🙂\n', '']);
	assert.ok(read('receipt.json').endsWith('}\n'));
	assert.deepEqual(JSON.parse(read('receipt.json')), {
		schema_version: 1,
		ordinal: 2,
		check_id: 'red',
		global_ordinal: 7,
		name: 'planted red',
		reproduce: 'run red',
		status: 'FAIL',
		exit_code: 2,
		signal: null,
		error_code: null,
		capture: {
			encoding: 'utf8',
			max_buffer_bytes: 1048576,
			spawn_error: false,
			spawn_threw: false,
			child_output_completeness: 'unknown',
			stdout: { file: 'stdout.txt', captured_utf8_bytes: 7 },
			stderr: { file: 'stderr.txt', captured_utf8_bytes: 0 }
		}
	});
	if (isPosix) {
		assert.equal(fs.statSync(kept).mode & 0o777, 0o700);
		assert.equal(fs.statSync(path.join(kept, 'stdout.txt')).mode & 0o777, 0o600);
	}
});

test('a check that is killed, floods or cannot start is red', async (t) => {
	const absent = { cmd: '$NODE_EXECUTABLE', args: ['-e', 'a\0b'] };
	const { rows, folder, lines } = await runPlanted(t, [
		planted('killed', 'process.kill(process.pid, "SIGKILL"); setTimeout(() => {}, 60000)'),
		planted('floods', 'process.stdout.write("x".repeat(3 * 1024 * 1024))'),
		planted('refused', '', absent),
		planted('unknown', '', { cmd: 'python' })
	]);
	const ends = endsOf(rows);
	if (isPosix) assert.deepEqual(ends.killed, ['FAIL', null, 'SIGKILL', null]);
	assert.equal(ends.killed[0], 'FAIL');
	assert.deepEqual([ends.floods[0], ends.floods[3]], ['FAIL', 'ERR_CHILD_PROCESS_STDIO_MAXBUFFER']);
	assert.deepEqual(ends.refused, ['FAIL', null, null, 'ERR_INVALID_ARG_VALUE']);
	assert.deepEqual(ends.unknown, ['FAIL', null, null, null]);
	const captureOf = (id) => {
		const receipt = path.join(folder, 'failures', id, 'receipt.json');
		const { capture } = JSON.parse(fs.readFileSync(receipt));
		return [capture.spawn_error, capture.spawn_threw];
	};
	assert.deepEqual(['killed', 'floods', 'refused', 'unknown'].map(captureOf), [
		[false, false],
		[true, false],
		[true, true],
		[true, true]
	]);
	const flood = fs.statSync(path.join(folder, 'failures', 'floods', 'stdout.txt')).size;
	assert.equal(flood, 1024 * 1024, 'the bound is the one the receipt states');
	const said = path.join(folder, 'failures', 'refused', 'stdout.txt');
	assert.equal(fs.readFileSync(said, 'utf8'), '');
	assert.ok(lines.some((line) => line.includes('unsupported command: python')));
});

test('a check gets the folder, the environment and an input that ends', async (t) => {
	process.env.PLANTED_VALUE = 'given';
	t.after(() => delete process.env.PLANTED_VALUE);
	const source = `process.stdin.resume().on('end', () => {
		require('node:fs').writeFileSync('seen.txt', String(process.env.PLANTED_VALUE));
	})`;
	const seen = ({ folder }) => fs.readFileSync(path.join(folder, 'seen.txt'), 'utf8');
	assert.equal(seen(await runPlanted(t, [planted('reads', source)])), 'given');
	const guard = {
		environment: ({ id }) => ({ ...process.env, PLANTED_VALUE: `for ${id}` }),
		refusalOf: () => null
	};
	assert.equal(seen(await runPlanted(t, [planted('reads', source)], { guard })), 'for reads');
});

test('an input the check has already closed is no failure', async (t) => {
	const { end } = net.Socket.prototype;
	let refused = 0;
	const closed = t.mock.method(net.Socket.prototype, 'end', function (...args) {
		// The outputs of the check end through this function too.
		if (this.readable || refused > 0) return Reflect.apply(end, this, args);
		refused++;
		return this.emit('error', new Error('EPIPE'));
	});
	const { isGreen } = await runPlanted(t, [GREEN]);
	closed.mock.restore();
	assert.equal(refused, 1);
	assert.equal(isGreen, true);
});

test('a check that passed but read more than its record is red, for that reason', async (t) => {
	const asked = [];
	const guard = {
		environment: () => process.env,
		refusalOf({ id }) {
			asked.push(id);
			return id === 'reads' ? 'it reads unseen.txt' : null;
		}
	};
	const { rows, lines } = await runPlanted(t, [GREEN, planted('reads', ''), RED], { guard });
	assert.deepEqual(endsOf(rows).reads, ['FAIL', 0, null, null]);
	assert.equal(endsOf(rows).green[0], 'PASS');
	assert.ok(lines.includes('    it reads unseen.txt'));
	assert.deepEqual(asked, ['green', 'reads'], 'a red has its own reason');
});

test('several at once: longest first, the exclusive ones alone at the end', async (t) => {
	const busy = `const fs = require('node:fs');
		fs.writeFileSync('busy-' + process.pid, '');
		setTimeout(() => fs.rmSync('busy-' + process.pid), 300);`;
	const alone = `process.exit(require('node:fs').readdirSync('.').some((name) => name.startsWith('busy')) ? 1 : 0)`;
	const seconds = { short: 1, long: 9, middle: 5, alone: 99, also: 1 };
	const { isGreen, rows, lines } = await runPlanted(
		t,
		[
			planted(
				'alone',
				`fs.writeFileSync('busy-alone', ''); setTimeout(() => fs.rmSync('busy-alone'), 200)`,
				{
					exclusive: true
				}
			),
			planted('short', busy),
			planted('long', busy),
			planted('middle', busy),
			planted('also', alone, { exclusive: true })
		],
		{ jobs: 2, secondsOf: ({ id }) => seconds[id] }
	);
	assert.equal(isGreen, true);
	const started = rows.filter((row) => row.type === 'start').map((row) => row.check_id);
	assert.deepEqual(started, ['long', 'middle', 'short', 'alone', 'also']);
	assert.equal(rows[2].type, 'start', 'two run together');
	assert.equal(rows[0].jobs, 2);
	assert.equal(lines.filter((line) => line.includes('RUNNING')).length, 0);
});

test('the run ends on its summary, and shows the lines that matter of a green', async (t) => {
	const marked = planted(
		'marked',
		'console.log("noise\\nSKIPPED: a case\\nMEASURED: 3 (bound 9)")'
	);
	const { lines } = await runPlanted(t, [marked]);
	const at = lines.indexOf('  PASS 1/1 — planted marked');
	assert.deepEqual(lines.slice(at + 1, at + 3), [
		'    SKIPPED: a case',
		'    MEASURED: 3 (bound 9)'
	]);
	assert.equal(lines.includes('    noise'), false);
	assert.deepEqual(lines.slice(-2), ['✅  All 1 check(s) passed.', '']);
});

test('the end of the journal counts the greens and the reds', async (t) => {
	const { rows } = await runPlanted(t, [GREEN, RED, planted('other', '')]);
	const { executed_count: ran, passed, failed } = rows.at(-1);
	assert.deepEqual([ran, passed, failed], [3, 2, 1]);
});

test('one at a time keeps the order of the list', async (t) => {
	const checks = [planted('one', '', { exclusive: true }), planted('two', '')];
	const { rows } = await runPlanted(t, checks, { secondsOf: ({ id }) => id.length });
	assert.deepEqual(
		rows.map((row) => row.check_id ?? row.type),
		['suite', 'one', 'one', 'two', 'two', 'complete']
	);
});

test('a row that cannot be written stops the run before the next check', async (t) => {
	for (const [refused, left] of [
		[2, ['suite']],
		[3, ['suite', 'start']],
		[4, ['suite', 'start', 'result']],
		[6, ['suite', 'start', 'result', 'start', 'result']]
	]) {
		let written = 0;
		const append = fs.appendFileSync;
		const mock = t.mock.method(fs, 'appendFileSync', (...args) => {
			if (++written === refused) throw new Error('disk full');
			append(...args);
		});
		const { error, rows, lines } = await runPlanted(t, [GREEN, GREEN]);
		mock.mock.restore();
		assert.equal(error.message, 'disk full');
		assert.deepEqual(
			rows.map((row) => row.type),
			left
		);
		assert.equal(lines.filter((line) => /passed|FAILED/.test(line)).length, 0, 'no verdict');
	}
});

test('an output that cannot be kept stops the run, and leaves no receipt', async (t) => {
	for (const refused of [1, 2, 3]) {
		let written = 0;
		const write = fs.writeFileSync;
		const mock = t.mock.method(fs, 'writeFileSync', (...args) => {
			// Appending a row goes through this function too.
			if (args[2].flag === 'wx' && ++written === refused) throw new Error('disk full');
			write(...args);
		});
		const { error, rows, folder, lines } = await runPlanted(t, [RED, GREEN]);
		mock.mock.restore();
		assert.equal(error.message, 'disk full');
		assert.equal(rows.at(-1).status, 'FAIL');
		assert.ok(lines.includes('    why'), 'the red was told first');
		const kept = fs.readdirSync(path.join(folder, 'failures', 'red'));
		assert.deepEqual(kept.sort(), ['stderr.txt', 'stdout.txt'].slice(3 - refused).sort());
	}
});

test('an output already kept is never replaced', async (t) => {
	const { error } = await runPlanted(t, [RED, RED]);
	assert.equal(error.code, 'EEXIST');
});

test('without another place, the lines go to the console', async (t) => {
	const said = t.mock.method(console, 'log', () => {});
	await runPlanted(t, [GREEN], { say: undefined });
	assert.ok(said.mock.calls.some(({ arguments: [line] }) => line === 'Planted checks'));
});
