// tools/test/mutation/tools/bench-ahk/ahk-reload-report.test.js

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Report Tests
 * DESCRIPTION:
 * dev/ahk-reload-report.cjs on written reports and logs: the gaps of each
 * reload, the served state, the phases, timelines, waits, steps and stalls.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import Report from '../../../../dev/ahk/ahk-reload-report.cjs';

const PLAIN = 115;
const SERVED = 233;
const lines = (...all) => all.join('\n');

test('each reload counts its unserved time, raw, lost, unfocused and asked', () => {
	const report = lines(
		'p 90',
		`c 100 ${PLAIN}`,
		'p 180',
		`c 200 ${SERVED}`,
		'r 210 wall',
		'p 220',
		`c 230 ${PLAIN}`,
		'p 240',
		'b 250',
		`p 260`,
		`c 500 ${SERVED}`,
		`p 600`,
		`c 610 ${SERVED}`,
		'r 700 wall',
		'd 710 previous instance',
		'x 720 other',
		'p 730',
		`c 800 ${SERVED}`,
		'b 810',
		'b 820',
		'm 830 LShift,',
		''
	);
	assert.deepEqual(Report.readGaps(report), [
		// served at 200, next served 500: 300. p x4, c x3 → lost 1.
		{ unserved_ms: 300, raw: 1, lost: 1, unfocused: 1, asked: false },
		{ unserved_ms: 190, raw: 0, lost: 0, unfocused: 2, asked: true }
	]);
});

test('CR LF lines, padding and blank lines do not change the figures', () => {
	const report = `c 1 ${PLAIN}\r\n  r 5 w  \r\n   \r\nc 9 ${SERVED}\r\np 10\r\nc 40 ${PLAIN}\r\n`;
	assert.deepEqual(Report.readGaps(report), [
		{ unserved_ms: 9, raw: 1, lost: 0, unfocused: 0, asked: false }
	]);
});

test('a line is of the kind of its whole first word, never of its first letter', () => {
	assert.deepEqual(Report.readGaps('r 1 w\npp 2\npress 3'), [
		{ unserved_ms: 0, raw: 0, lost: 0, unfocused: 0, asked: false }
	]);
});

test('a report without a reload has no entry, and without a character no plain one', () => {
	assert.deepEqual(Report.readGaps(`c 1 ${PLAIN}\np 2`), []);
	assert.deepEqual(Report.readGaps('r 1 w\np 2'), [
		{ unserved_ms: 0, raw: 0, lost: 1, unfocused: 0, asked: false }
	]);
});

test('the plain character is the first « c » line, read at the start of a line', () => {
	// A line that merely mentions « c 1 5 » is not a character.
	const report = lines('x 3 abc 1 233', `c 1 ${PLAIN}`, 'r 2 w', `c 7 ${SERVED}`);
	assert.equal(Report.readGaps(report)[0].raw, 0);
	const second = lines(`c 1 ${PLAIN}`, 'r 2 w', `c 7 ${PLAIN}`);
	assert.deepEqual(Report.readGaps(second)[0], {
		unserved_ms: 0,
		raw: 1,
		lost: 0,
		unfocused: 0,
		asked: false
	});
});

test('the driver serves at the end when one of the last five characters is transformed', () => {
	const typed = (...codes) => codes.map((code, at) => `c ${at} ${code}`).join('\n');
	assert.equal(Report.servesAtTheEnd(typed(1, 2, 1, 1, 1, 1)), true);
	assert.equal(Report.servesAtTheEnd(typed(1, 2, 1, 1, 1, 1, 1)), false);
	assert.equal(Report.servesAtTheEnd(typed(1, 1)), false);
	assert.equal(Report.servesAtTheEnd(''), false);
	// Only whole « c » lines are characters.
	assert.equal(Report.servesAtTheEnd(`${typed(1, 1)}\nx 3 c 4 9\nc 5 9 tail`), false);
});

const at = (time, text) => `2026-12-24 10:00:${time} ${text}`;

test('the phases split a reload into the exit and the boot', () => {
	const served = 'Keys served again after a reload, 400 ms after the previous driver ended.';
	const log = [
		at('00:000', `[INFO] ${served}`),
		`\uFEFF${at('01:000', '[INFO] Exit requested: reason=Reload')}`,
		at('01:050', '[INFO] Exit requested: reason=Menu'),
		at('01:060', '[INFO] Exit requested: reason=Reloading'),
		at('02:500', `[INFO] ${served}`),
		at('02:600', `[INFO] ${served}`),
		at('05:000', '[INFO] Exit requested: reason=Single (x)'),
		at('05:900', '[INFO] Keys served again now, 50 ms after the previous driver ended.'),
		at('06:000', '[INFO] Exit requested: reason=Reload'),
		at('06:100', '[INFO] Keys served again now, 50 ms after the previous driver ended. trailing')
	].join('\r\n');
	assert.deepEqual(Report.readPhases(log), [
		{ exit_ms: 1100, boot_ms: 400 },
		{ exit_ms: 850, boot_ms: 50 }
	]);
});

test('a phase reads the milliseconds of the time stamp and several digits of the boot', () => {
	const log = [
		at('01:007', '] Exit requested: reason=Reload'),
		at('03:020', '] Keys served again x 1234 ms after the previous driver ended.')
	].join('\n');
	assert.deepEqual(Report.readPhases(log), [{ exit_ms: 779, boot_ms: 1234 }]);
});

test('a reload is described around its longest wait, transformed characters in capitals', () => {
	const report = lines(
		`c 1 ${PLAIN}`,
		'r 1000 w',
		'p 1001',
		`c 1002 ${PLAIN}`,
		'r 2000 w',
		'p 2010',
		'  ',
		`c 2020 ${PLAIN}`,
		'p 2300',
		`c 2310 ${SERVED}`,
		''
	);
	assert.equal(Report.describeReload(report, 1), 'p10 c20 p300 C310');
	assert.equal(Report.describeReload(report, 0), 'p1 c2');
});

test('the timeline keeps 24 events on each side of the longest wait', () => {
	const ticks = [];
	for (let event = 1; event <= 80; event++) ticks.push(event <= 40 ? event : event + 500);
	const report = lines('r 0 w', ...ticks.map((tick) => `p ${tick}`));
	const shown = Report.describeReload(report, 0).split(' ');
	// The wait is before the 41st event, index 40: from 16 to 63.
	assert.equal(shown.length, 48);
	assert.equal(shown[0], 'p17');
	assert.equal(shown.at(-1), 'p564');
	// Near the start, the slice begins at the first event.
	const early = lines('r 0 w', 'p 1', ...ticks.map((tick) => `p ${tick + 1000}`));
	const first = Report.describeReload(early, 0).split(' ');
	assert.equal(first[0], 'p1');
	assert.equal(first.length, 25);
});

test('the slowest press is paired in order and dated from the request', () => {
	const report = lines(
		`c 1 ${PLAIN}`,
		'r 100 2026-12-24T09:00:00.000Z',
		'r 1000 2026-12-24T10:00:00.000Z',
		'c 1001 115',
		'p 1010',
		'p 1100',
		`c 1020 ${PLAIN}`,
		`c 1400 ${SERVED}`,
		'p 1500',
		`c 1520 ${SERVED}`,
		'b 1600',
		'p 1700'
	);
	const log = [
		at('00:069', 'before'),
		at('00:070', 'first'),
		at('00:250', 'inside'),
		at('00:430', 'last'),
		at('00:431', 'after'),
		'no stamp'
	].join('\r\n');
	assert.deepEqual(Report.slowestPress(report, log, 1), {
		wait_ms: 300,
		at_ms: 100,
		lines: [at('00:070', 'first'), at('00:250', 'inside'), at('00:430', 'last')]
	});
});

test('without a pair the slowest press is nothing at the request', () => {
	const report = 'r 50 2026-12-24T10:00:00.000Z\np 60';
	const log = [at('00:000', 'a'), at('00:031', 'b')].join('\n');
	assert.deepEqual(Report.slowestPress(report, log, 0), {
		wait_ms: 0,
		at_ms: 0,
		lines: [at('00:000', 'a')]
	});
});

test('of two equal waits the first is kept, and a tab-padded line is read', () => {
	const report = lines('r 0 2026-12-24T10:00:00.000Z', ' p 10 ', ' c 30 1 ', 'p 100', 'c 120 1');
	assert.deepEqual(Report.slowestPress(report, '', 0), { wait_ms: 20, at_ms: 10, lines: [] });
});

test('the steps of a reload keep life-cycle lines, problems and both sides of a silence', () => {
	const log = [
		at('00:000', 'ignored [ERROR] before any request'),
		at('00:010', '[INFO] Reload requested by menu'),
		at('00:020', 'quiet'),
		at('00:030', '[ERROR] boom'),
		at('00:040', 'quiet two'),
		at('00:050', '[WARNING] hm'),
		at('00:060', '[INFO] [Lifecycle] step'),
		at('00:070', 'quiet three'),
		at('00:080', 'before silence'),
		at('00:180', 'after silence'),
		at('00:279', 'no silence'),
		at('00:290', '[INFO] Keys served again x'),
		at('00:600', '[ERROR] after the end'),
		'[ERROR] unstamped',
		at('02:000', '[INFO] Reload requested by tray'),
		at('02:001', '[INFO] Reload requested by tray again'),
		at('02:002', '[INFO] [Lifecycle] kept'),
		at('02:003', '] Keys served again y'),
		at('03:000', '] Reload requested by nobody served')
	].join('\r\n');
	const reloads = Report.reloadSteps(log);
	assert.equal(reloads.length, 2);
	assert.deepEqual(reloads[0], [
		at('00:030', '[ERROR] boom'),
		at('00:050', '[WARNING] hm'),
		at('00:060', '[INFO] [Lifecycle] step'),
		at('00:080', 'before silence'),
		at('00:180', 'after silence'),
		// 310 ms pass before the next line, so the served line closes a silence.
		at('00:290', '[INFO] Keys served again x')
	]);
	assert.deepEqual(reloads[1], [
		at('02:002', '[INFO] [Lifecycle] kept'),
		at('02:003', '] Keys served again y')
	]);
});

test('the steps are read in the order of time, whatever the order of the file', () => {
	const log = [
		at('00:300', '] Keys served again x'),
		at('00:100', '] Reload requested by menu'),
		at('00:200', '[ERROR] middle')
	].join('\n');
	assert.deepEqual(Report.reloadSteps(log), [
		[
			at('00:100', '] Reload requested by menu'),
			at('00:200', '[ERROR] middle'),
			at('00:300', '] Keys served again x')
		]
	]);
});

test('the first and last lines of a log have no silence around them', () => {
	const only = at('00:000', '] Reload requested by x, Keys served again');
	const log = [only, at('00:001', '] Keys served again z')].join('\n');
	assert.deepEqual(Report.reloadSteps(log), [[]]);
});

test('each stall shows the second before it, the alarm last', () => {
	const alarm = at('02:000', 'Keyboard hook stall 300 ms');
	const second = at('09:000', 'Keyboard hook stall again');
	const log = [
		at('00:999', 'too old'),
		at('01:000', 'oldest kept'),
		alarm,
		at('02:000', 'same instant'),
		at('02:001', 'later'),
		'Keyboard hook stall without a time',
		second
	].join('\r\n');
	assert.deepEqual(Report.beforeStalls(log), [
		[at('01:000', 'oldest kept'), at('02:000', 'same instant'), alarm],
		[second]
	]);
	assert.deepEqual(Report.beforeStalls(at('00:000', 'calm')), []);
});

test('only a whole « c tick code » line names the plain character', () => {
	// Neither a trailing word nor a leading one makes a character line.
	const report = lines('c 10 999 tail', 'xc 11 888', `c 12 ${PLAIN}`, 'r 20 w', `c 30 ${PLAIN}`);
	assert.equal(Report.readGaps(report)[0].raw, 1);
	const timeline = lines('c 10 999 tail', 'xc 11 888', `c 12 ${PLAIN}`, 'r 20 w', `c 30 ${PLAIN}`);
	assert.equal(Report.describeReload(timeline, 0), 'c10');
	assert.equal(Report.servesAtTheEnd(lines('c 100 115', 'c 200 115', 'c 300 233')), true);
	assert.equal(Report.servesAtTheEnd(lines('c 100 115', 'c 200 115')), false);
});

test('the keys of an unfinished run say whether the driver still served them', () => {
	const told = (...report) => Report.describeKeys(lines(...report));
	assert.equal(
		told('p 90', 'c 100 115', 'p 200', 'c 230 233', 'p 1000', 'c 1010 115'),
		'Keys: 3 pressed, 3 received; the driver transformed its last one 770 ms before the last press.'
	);
	assert.equal(
		told('c 100 115', 'p 200', 'c 230 115'),
		'Keys: 1 pressed, 2 received; the driver transformed none.'
	);
	assert.equal(told(''), 'Keys: 0 pressed, 0 received; the driver transformed none.');
});

test('« r » starts a reload only at the start of a line, and lines may be padded', () => {
	const report = [
		'c 1 115',
		'r 100 2026-12-24T10:00:00.000Z',
		'x 101 a bar thing',
		' p 110 ',
		'c 400 233',
		''
	].join('\r\n');
	assert.equal(Report.describeReload(report, 0), 'x1 p10 C300');
	assert.deepEqual(Report.slowestPress(report, at('00:010', 'there'), 0), {
		wait_ms: 290,
		at_ms: 10,
		lines: [at('00:010', 'there')]
	});
});

test('a date further on in a line, or a line without one, is no time stamp', () => {
	const log = [
		'see 2026-12-24 10:00:00:500 Keyboard hook stall',
		at('00:100', '] Reload requested by menu'),
		'[ERROR] unstamped',
		at('00:110', '[ERROR] stamped'),
		at('00:120', '] Keys served again z'),
		at('00:130', 'Keyboard hook stall')
	].join('\n');
	assert.deepEqual(Report.reloadSteps(log), [[at('00:110', '[ERROR] stamped')]]);
	assert.deepEqual(Report.beforeStalls(log), [
		[
			at('00:100', '] Reload requested by menu'),
			at('00:110', '[ERROR] stamped'),
			at('00:120', '] Keys served again z'),
			at('00:130', 'Keyboard hook stall')
		]
	]);
});

test('a letter on its way when a reload is asked does not make up for a lost one', () => {
	const report = lines(
		`c 0 ${PLAIN}`,
		'p 10',
		'r 20',
		`c 30 ${SERVED}`,
		'p 40',
		'p 50',
		`c 60 ${SERVED}`
	);
	assert.deepEqual(
		Report.readGaps(report).map(({ lost }) => lost),
		[1]
	);
});

test('a press that comes out after the next reload is lost by neither', () => {
	const report = lines('r 0', 'p 10', 'r 20', `c 30 ${SERVED}`);
	assert.deepEqual(
		Report.readGaps(report).map(({ lost }) => lost),
		[0, 0]
	);
});

test('a reload the bench asked for leaves every request and hand-off', () => {
	const log = lines(
		at('00:000', '[Life] Reload requested by _ReloadBenchTick.'),
		at('01:000', '[Life] Keys served again.'),
		at('02:000', '[Life] Exit requested.'),
		at('03:000', '[Other] started.'),
		'[Life] Reload requested by a line without a time.'
	);
	assert.deepEqual(Report.unexpectedReloads(log), log.split('\n').slice(0, 3));
});

test('a reload nobody asked for is shown with what was logged around it', () => {
	const log = lines(
		at('00:000', '[Life] far before.'),
		at('04:100', '[Life] just before.'),
		at('05:000', '[Life] Reload requested by Watcher.'),
		at('05:900', '[Life] just after.'),
		at('09:000', '[Life] Keys served again.')
	);
	assert.deepEqual(Report.unexpectedReloads(log), log.split('\n').slice(1, 4));
});

test('a line near any of the foreign requests is kept, up to the stall window', () => {
	const log = lines(
		at('00:000', '] Reload requested by menu'),
		at('01:000', 'one second after the first'),
		at('01:001', 'too late'),
		at('09:000', '] Reload requested by tray')
	);
	assert.deepEqual(Report.unexpectedReloads(log), [
		at('00:000', '] Reload requested by menu'),
		at('01:000', 'one second after the first'),
		at('09:000', '] Reload requested by tray')
	]);
});

test('padded press lines still count towards the lost presses', () => {
	const report = lines(
		`c 0 ${PLAIN}`,
		'  p 10',
		'r 20',
		`c 30 ${SERVED}`,
		'  p 40',
		'  p 50',
		`c 60 ${SERVED}`
	);
	assert.deepEqual(
		Report.readGaps(report).map(({ lost }) => lost),
		[1]
	);
});
