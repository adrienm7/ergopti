// tools/test/outside_lots/releases/records/unit_failure_notices.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Unit Failure Notices Test
 * DESCRIPTION:
 * When the Linux tests fail, their log is turned into one notice for each failed
 * case. This feeds that reader logs as the runner writes them, then the same
 * logs cut, doubled or contradicted, which it must refuse rather than report a
 * part of the failures.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');

const TOOL = require.resolve('../../../linux-unit-failure-excerpt.cjs');
const { annotations, failures } = require(TOOL);
const RULE = '='.repeat(40);
const TITLE = '::notice title=linux-lua failed case::';
const quoted = (name) => `'${name.replaceAll("'", "'\\''")}'`;

/** One failure as the runner writes it; without a name, its module did not load. */
const record = (name, detail, replay = ` --module=core --only ${quoted(name)}`) =>
	`  - ${name} : ${detail}\n    replay: luajit tests/run.lua${replay}\n`;
/** The reporter's last line. */
const receipt = (passed, failed) =>
	`[report:linux-lua] \u001b[31mFAIL\u001b[0m — ${passed} passed, ${failed} failed (exit 1, format lua).\n`;
/** A whole log: what the tests said, the counts, the records and the receipt. */
function log(records, more = {}) {
	const { before = 'some output\n', passed = 12, failed = records.length, last } = more;
	return Buffer.from(
		`${before}OVERALL RESULTS:\nTotal modules: 3\nPassed tests:  ${passed}\nFailed tests:  ${failed}\n${RULE}\n\nFailures:\n${records.join('')}${last ?? receipt(passed, failed)}`
	);
}
const refused = (bytes, message) => assert.throws(() => failures(bytes), { message });

test('each failed case is told once, whole, in the order of the runner', () => {
	const bytes = log([
		record("it's one", 'expected 1, got 2'),
		record('two : parts', 'first\nsecond\n  third'),
		record('core.network', 'cannot load', ' --module=core_network'),
		record('core.text', 'a : b', '')
	]);
	assert.deepEqual(failures(bytes), [
		{ name: "it's one", detail: 'expected 1, got 2' },
		{ name: 'two : parts', detail: 'first\nsecond\n  third' },
		{ name: 'core.network', detail: 'cannot load' },
		{ name: 'core.text', detail: 'a : b' }
	]);
	assert.equal(
		annotations(log([record('one', '100%\nyes'), record('two', 'no')])),
		`${TITLE}one%0A100%25%0Ayes\n${TITLE}two%0Ano\n`
	);
	// What follows the receipt is not read, nor is what the tests printed.
	const noise = Buffer.concat([
		Buffer.from([0xff, 10]),
		log([record('one', 'no')], { before: '  - fake : line\n' }),
		Buffer.from([0xff, 10])
	]);
	assert.deepEqual(failures(noise), [{ name: 'one', detail: 'no' }]);
	const windows = Buffer.from(
		log([record('one', 'a\nb')])
			.toString()
			.replaceAll('\n', '\r\n')
	);
	assert.deepEqual(failures(windows), [{ name: 'one', detail: 'a\nb' }]);
	const wide = log([record('one', 'no')], { passed: 12345, last: receipt('12\u202f345', '1') });
	assert.equal(failures(wide).length, 1);
	assert.equal(
		failures(log([record('one', 'no')], { passed: 12345, last: receipt('12 345', 1) })).length,
		1
	);
});

test('a control byte is shown, never sent', () => {
	const text = '\u0000\u0008\u000b\u001b\u001f\u007f\ta\rb';
	assert.equal(
		annotations(log([record('one', text)])),
		`${TITLE}one%0A\\x00\\x08\\x0b\\x1b\\x1f\\x7f\ta\\x0db\n`
	);
});

test('a log that is cut, doubled or contradicted is refused', () => {
	const one = [record('one', 'no')];
	const good = log(one).toString();
	const changed = (from, to) => Buffer.from(good.replace(from, to));
	refused(Buffer.alloc(0), 'unit log is unfinished');
	refused(Buffer.from(good.trimEnd()), 'unit log is unfinished');
	const footer = 'expected one complete failed unit footer';
	refused(Buffer.from('nothing\n'), footer);
	refused(Buffer.from('\n'), footer);
	const counts = good.slice(good.indexOf('OVERALL'), good.indexOf(RULE) + RULE.length + 1);
	refused(Buffer.from(counts), 'completed reporter failure receipt is missing or inconsistent');
	refused(Buffer.from(good + good), footer);
	refused(
		Buffer.from('OVERALL RESULTS:\nTotal modules: 3\nPassed tests:  1\nFailed tests:  1\n'),
		'selected unit footer is incomplete'
	);
	for (const [from, to] of [
		['Total modules: 3', 'Total modules: 0'],
		['Total modules: 3', 'Total modules: 03'],
		['Passed tests:  12', 'Passed tests: 12'],
		['Passed tests:  12', 'Passed tests:  x'],
		['Failed tests:  1', 'Failed tests:  0'],
		['OVERALL RESULTS:', 'OVERALL RESULTS: x'],
		[RULE, `${RULE}x`]
	])
		refused(changed(from, to), footer);
	const reporter = 'completed reporter failure receipt is missing or inconsistent';
	for (const last of [
		'',
		receipt(12, 1).replace('\u001b[31m', ''),
		receipt(12, 1).replace('exit 1', 'exit 2'),
		`${receipt(12, 1).trimEnd()}x\n`,
		receipt(13, 1),
		receipt(12, 2),
		receipt('', 1)
	])
		refused(log(one, { last }), reporter);
	refused(log(one, { failed: 2 }), 'failure records disagree with the failed test count');
	refused(changed(/ {4}replay: .*\n/, ''), 'a failure record has no replay command');
	for (const replay of [' --module=Core', ' --other', ' --only', " --only 'one' more --x", 'x'])
		assert.throws(() => failures(log([record('one', 'no', replay)])));
	refused(log([record('one', 'no', ' --module=Core')]), 'replay command is not the runner replay');
	refused(log([record('one', 'no', ' --only one')]), 'replay case name is not one quoted word');
	refused(
		log([record('one', 'no', " --only 'one' 'two'")]),
		'replay case name is not one quoted word'
	);
	refused(log([record('one', 'no', " --only 'other'")]), 'failure record and replay name disagree');
	for (const [name, detail, replay] of [
		['one', ' ', undefined],
		['one', '\n \n', undefined],
		['', 'no', '']
	])
		refused(log([record(name, detail, replay)]), 'failure record has no assertion');
	refused(
		log(['  - core.text\n    replay: luajit tests/run.lua\n']),
		'failure record has no assertion'
	);
	assert.equal(failures(log([record('x', 'no', '')]))[0].name, 'x');
	const bytes = log(['  - one : \u00e9\n    replay: luajit tests/run.lua\n']);
	bytes[bytes.indexOf(0xc3)] = 0xff;
	refused(bytes, 'unit log is not valid UTF-8');
});

test('a log has a size that is read', () => {
	const limit = 32 * 1024 * 1024;
	const end = log([record('one', 'no')], { before: '' });
	const sized = (size) =>
		Buffer.concat([Buffer.alloc(size - end.length - 1, 120), Buffer.from('\n'), end]);
	assert.equal(failures(sized(limit)).length, 1);
	refused(sized(limit + 1), 'unit log exceeds the read budget');
});

test('a notice is cut at its limit, and says so', () => {
	const limit = 8 * 1024;
	const message = (name, detail) =>
		annotations(log([record(name, detail)])).slice(TITLE.length, -1);
	const full = 'x'.repeat(limit - 'one%0A'.length);
	assert.equal(message('one', full), `one%0A${full}`);
	for (const letter of ['x', '\u00e9', '%', '\u{1f600}']) {
		const detail = letter.repeat(9000);
		const told = message('one', detail);
		const size = Buffer.byteLength(told);
		const [, shown, count, total] =
			/^one%0A(.*)%0A\[assertion truncated: (\d+) of (\d+) bytes shown; the failed unit log artifact keeps it whole\]$/.exec(
				told
			);
		const text = shown.replaceAll('%25', '%');
		assert.equal(Buffer.byteLength(text), Number(count));
		assert.equal(Number(total), Buffer.byteLength(detail));
		assert.ok(detail.startsWith(text));
		const next = Buffer.byteLength(letter === '%' ? '%25' : letter);
		assert.ok(size <= limit && size + next + 1 > limit, `${letter}: ${size}`);
	}
	refused(Buffer.from('x\n'), 'expected one complete failed unit footer');
	assert.throws(() => annotations(log([record('n'.repeat(limit), 'no')])), {
		message: 'failed case name exceeds the annotation budget'
	});
});

test('the command reads one plain log', { skip: process.platform === 'win32' }, () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-notices-'));
	const at = (name) => path.join(folder, name);
	const command = (...words) => {
		const { status, stdout, stderr } = spawnSync(process.execPath, [TOOL, ...words], {
			encoding: 'utf8'
		});
		return [status, stdout, stderr];
	};
	const refusal = (reason) => [2, '', `Failed unit assertion annotation refused: ${reason}.\n`];
	try {
		fs.writeFileSync(at('log'), log([record('one', 'no')]));
		assert.deepEqual(command(at('log')), [0, `${TITLE}one%0Ano\n`, '']);
		fs.symlinkSync(at('log'), at('link'));
		const closed = refusal('unit log could not be opened or arguments were refused');
		for (const words of [[], [''], [at('log'), 'more'], [at('none')], [at('link')]])
			assert.deepEqual(command(...words), closed, words.join(' '));
		fs.writeFileSync(at('big'), '');
		fs.truncateSync(at('big'), 32 * 1024 * 1024 + 1);
		for (const name of ['', 'big'])
			assert.deepEqual(command(at(name)), refusal('unit log is not a regular bounded file'));
		fs.truncateSync(at('big'), 32 * 1024 * 1024);
		assert.deepEqual(command(at('big')), refusal('unit log is unfinished'));
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test(
	'the log is given back before the command ends',
	{ skip: process.platform !== 'linux' },
	() => {
		const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-notices-'));
		const at = (name) => path.join(folder, name);
		try {
			fs.writeFileSync(at('log'), log([record('one', 'no')]));
			// Tells, as the process ends, whether one of its descriptors is still the log.
			fs.writeFileSync(
				at('watch.cjs'),
				`const fs = require('node:fs');
process.on('exit', () => {
	const own = '/proc/self/fd';
	const open = fs.readdirSync(own).map((name) => {
		try { return fs.readlinkSync(own + '/' + name); } catch { return ''; }
	});
	process.stderr.write(String(open.includes(fs.realpathSync(${JSON.stringify(at('log'))}))));
});
`
			);
			const { status, stderr } = spawnSync(
				process.execPath,
				['--require', at('watch.cjs'), TOOL, at('log')],
				{ encoding: 'utf8' }
			);
			assert.deepEqual([status, stderr], [0, 'false']);
		} finally {
			fs.rmSync(folder, { recursive: true, force: true });
		}
	}
);

test('the record right after the counts is read, and a cut one starts at its start', () => {
	const text = log([record('one', 'no')])
		.toString()
		.replace('\n\nFailures:\n', '\n');
	assert.deepEqual(failures(Buffer.from(text)), [{ name: 'one', detail: 'no' }]);
	const limit = 8 * 1024;
	const detail = `(${'x'.repeat(9000)}`;
	const said = (name) => annotations(log([record(name, detail)])).slice(TITLE.length, -1);
	assert.match(said('one'), /^one%0A\(x/);
	// A name that leaves room for none of it, then for its first character.
	const note = (count) =>
		`%0A[assertion truncated: ${count} of 9001 bytes shown; the failed unit log artifact keeps it whole]`;
	for (const count of [0, 1]) {
		const end = `%0A${detail.slice(0, count)}${note(count)}`;
		const name = 'n'.repeat(limit - end.length);
		assert.equal(said(name), name + end);
	}
});
