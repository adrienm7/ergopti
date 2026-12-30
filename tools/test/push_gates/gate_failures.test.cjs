// tools/test/push_gates/gate_failures.test.cjs

/**
 * ==============================================================================
 * MODULE: Failures A Gate Names Units
 * DESCRIPTION:
 * Holds how a red whole gate is compared with its base: a failure left out here is a
 * failure of the change nobody hears of.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { failuresOf, hear, judgeWhole } = require('../lib/gate-failures.cjs');

const LINT = 'Android lint refuses:';

test('a sentence without a list, or with one up to the end, is read as it stands', () => {
	const of = (text) => failuresOf('android', text);
	assert.deepEqual(of(`${LINT}\n  a: x\n  b: y`).names, ['a: x', 'b: y']);
	assert.deepEqual(of(`${LINT}\n  a: x\n\n  b: y`).names, ['a: x']);
	assert.deepEqual(of(`${LINT}\n  a: x\n    at f (x.js:1)\n  b`).names, ['a: x']);
	assert.deepEqual(of(LINT), { names: [], hidden: 'its output names no failure' });
	assert.deepEqual(of(`${LINT}\n\n  after a gap`).names, []);
	assert.deepEqual(of(`${LINT}\n  old\n\n${LINT}\n  new`).names, ['new'], 'the last one counts');
});

test('a gate no reader knows, even by the name of an object method, names nothing', () => {
	const nothing = { names: [], hidden: 'its output names no failure' };
	assert.deepEqual(failuresOf('toString', 'FAILED a'), nothing);
	assert.deepEqual(failuresOf('js', 'FAILED a'), nothing);
	assert.deepEqual(failuresOf('android', undefined), nothing);
});

test('the lines of a Windows run are read like the others', () => {
	const text = '[warn] a.js\r\n[warn] b.js\r\nFormatting differs: run npm run format.\r\n';
	assert.deepEqual(failuresOf('format', text), { names: ['a.js', 'b.js'], hidden: null });
	assert.deepEqual(failuresOf('format', `\x1b[33m${text}`).names, ['a.js', 'b.js']);
	const python = 'FAIL: a\r\nFAILED (failures=1)\r\n1/3 XKB Python suite(s) failed.\r\n';
	assert.deepEqual(failuresOf('xkb-python', python), { names: ['FAIL: a'], hidden: null });
	const list = `${LINT}\r\n  a\r\n  b\r\n\r\n  c\r\n`;
	assert.deepEqual(failuresOf('android', list).names, ['a', 'b']);
});

test('a red compared whole says what the base has and what it has not', () => {
	const text = '[warn] a.js\n[warn] b.js\nFormatting differs: run npm run format.\n';
	const empty = { environment: [], passedAlone: [] };
	assert.deepEqual(
		judgeWhole('format', text, (names) => {
			assert.deepEqual(names, ['a.js', 'b.js']);
			return ['b.js', 'c.js'];
		}),
		{ ...empty, preExisting: ['b.js'], blocking: ['a.js'] }
	);
	assert.deepEqual(judgeWhole('format', '[warn] a.js\n[warn] b.js\n', assert.fail), {
		...empty,
		preExisting: [],
		blocking: [
			'format, not compared with the base because the run did not reach its end; a.js; b.js'
		]
	});
});

test('a gate that is read is heard through a file, shown, closed and removed', (t) => {
	const shown = [];
	t.mock.method(process.stdout, 'write', (text) => shown.push(text));
	const log = t.mock.method(console, 'log', () => {});
	const close = t.mock.method(fs, 'closeSync');
	const remove = t.mock.method(fs, 'rmSync');
	let file = null;
	const heard = hear('format', ([input, out, errors]) => {
		assert.deepEqual([input, out], ['inherit', errors]);
		fs.writeSync(out, 'said é');
		return { status: 1, signal: null };
	});
	assert.deepEqual(heard, { status: 1, signal: null, said: 'said é' });
	assert.deepEqual(shown, ['said é']);
	assert.equal(close.mock.callCount(), 1);
	const [folder] = remove.mock.calls[0].arguments;
	assert.match(path.basename(folder), /^verify-change-said-/);
	file = path.join(folder, 'format.log');
	assert.deepEqual(log.mock.calls[0].arguments, [
		`verify-change: the output of format is shown when it ends; until then: ${file}`
	]);
	assert.equal(fs.existsSync(folder), false);
	assert.throws(() =>
		hear('format', () => {
			throw new Error('no npm');
		})
	);
	assert.equal(fs.existsSync(remove.mock.calls[1].arguments[0]), false);
	assert.equal(
		hear('js', (stdio) => stdio),
		'inherit',
		'a gate nothing reads keeps the terminal'
	);
});
