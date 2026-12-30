// tools/test/ci_readers/known_debt.test.cjs

/**
 * ==============================================================================
 * MODULE: Known Debt Ledger Tests
 * DESCRIPTION:
 * lib/known-debt.cjs admits the offenders a ledger names, each with its reason, and only
 * those: a new one and a fixed one are both told, and a ledger only shrinks.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const Debt = require('../lib/known-debt.cjs');

/** Runs a call and collects what it prints. */
function printed(call) {
	const kept = [console.log, console.error];
	const lines = [];
	console.log = (text) => lines.push(['log', text]);
	console.error = (text) => lines.push(['error', text]);
	try {
		return { result: call(), lines };
	} finally {
		[console.log, console.error] = kept;
	}
}

/** Writes a ledger file of a test's own. */
function ledgerFile(t, value) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-debt-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const file = path.join(folder, 'ledger.json');
	fs.writeFileSync(file, JSON.stringify(value));
	return file;
}

test('the new and the fixed offenders are told apart, each list sorted', () => {
	assert.deepEqual(
		Debt.compareKnownDebt(['z', 'kept', 'b', 'z'], { y: 'why', kept: 'why', a: 'why' }),
		{ added: ['b', 'z'], fixed: ['a', 'y'] }
	);
	assert.deepEqual(Debt.compareKnownDebt(new Set(['kept']), { kept: 'why' }), {
		added: [],
		fixed: []
	});
	// A name every object carries is no entry of the ledger.
	assert.deepEqual(Debt.compareKnownDebt(['toString'], {}).added, ['toString']);
});

test('an entry without a reason is refused, whatever was found', () => {
	for (const reason of ['', '  ', undefined, null, 7])
		assert.throws(() => Debt.compareKnownDebt(['a'], { a: reason }), {
			message: 'known-debt: the ledger entry "a" has no reason'
		});
});

test('the report names each new and each fixed offender, and the advice for a new one', () => {
	const report = (found, ledger, advice) =>
		printed(() =>
			Debt.reportKnownDebt({ label: 'reads', found, ledger, ledgerName: 'LEDGER', advice })
		);
	const added = ['error', '\x1b[31m[ERROR] reads: new offender new (not in LEDGER).\x1b[0m'];
	const fixed = [
		'error',
		'\x1b[31m[ERROR] reads: old is fixed; remove its entry from LEDGER.\x1b[0m'
	];
	assert.deepEqual(report(['kept'], { kept: 'why' }, 'Do this.'), { result: true, lines: [] });
	assert.deepEqual(report(['new'], {}, 'Do this.'), {
		result: false,
		lines: [added, ['error', 'Do this.']]
	});
	assert.deepEqual(report(['new'], {}), { result: false, lines: [added] });
	assert.deepEqual(report([], { old: 'why' }, 'Do this.'), { result: false, lines: [fixed] });
	assert.deepEqual(report(['new'], { old: 'why' }, 'Do this.'), {
		result: false,
		lines: [added, ['error', 'Do this.'], fixed]
	});
});

test('a list becomes a ledger of one reason, and repeats nothing', () => {
	assert.deepEqual(Debt.ledgerFromList(['a', 'b'], 'why'), { a: 'why', b: 'why' });
	assert.throws(() => Debt.ledgerFromList(['a', 'b', 'a'], 'why'), {
		message: 'known-debt: "a" is listed twice'
	});
});

test('a repeated identity takes its rank', () => {
	assert.deepEqual(Debt.withOrdinals(['a', 'b', 'a', 'a', 'b']), [
		'a',
		'b',
		'a #2',
		'a #3',
		'b #2'
	]);
});

test('a section of a ledger file is read, and refused without its reason or its entries', (t) => {
	const file = ledgerFile(t, {
		whole: { reason: 'why', entries: ['é', 'b'] },
		silent: { reason: ' ', entries: [] },
		number: { reason: 7, entries: [] },
		bare: { reason: 'why' }
	});
	assert.deepEqual(Debt.readJsonLedger(file, 'whole'), { é: 'why', b: 'why' });
	for (const section of ['absent', 'silent', 'number'])
		assert.throws(() => Debt.readJsonLedger(file, section), {
			message: `ledger.json: no "${section}" section with a reason`
		});
	assert.throws(() => Debt.readJsonLedger(file, 'bare'), {
		message: 'ledger.json: the "bare" section has no entries list'
	});
});

test('shrinking drops the fixed entries and nothing else', (t) => {
	const file = ledgerFile(t, {
		one: { reason: 'why', entries: ['é', 'b', 'c'] },
		two: { reason: 'also', entries: ['d'] }
	});
	assert.deepEqual(
		printed(() => Debt.shrinkJsonLedger(file, { one: ['c', 'é'] })),
		{ result: true, lines: [['log', 'ledger.json one: 2 entr(ies).']] }
	);
	assert.equal(
		fs.readFileSync(file, 'utf8'),
		`${JSON.stringify(
			{ one: { reason: 'why', entries: ['é', 'c'] }, two: { reason: 'also', entries: ['d'] } },
			null,
			'\t'
		)}\n`
	);
});

test('a new offender of one section leaves every section as it is', (t) => {
	const file = ledgerFile(t, {
		one: { reason: 'why', entries: ['a', 'b'] },
		two: { reason: 'also', entries: ['d'] }
	});
	const before = fs.readFileSync(file, 'utf8');
	assert.deepEqual(
		printed(() => Debt.shrinkJsonLedger(file, { one: ['a'], two: ['d', 'e'] })),
		{ result: false, lines: [['error', '[ERROR] two: e is new; a ledger never grows.']] }
	);
	assert.equal(fs.readFileSync(file, 'utf8'), before);
});
