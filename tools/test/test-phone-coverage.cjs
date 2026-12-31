// tools/test/test-phone-coverage.cjs

/**
 * ==============================================================================
 * MODULE: Phone Coverage Gate Test
 * DESCRIPTION:
 * Holds the gate of what no test runs on the phones: it
 * refuses one more line or branch, a reason that names nothing, and never raises a
 * count by itself. Each refusal is provoked here on small reports, since the real
 * measures take minutes and are green when all is well.
 *
 * USAGE: npm run test:phone-coverage
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const gate = require('../coverage/phones/gate.cjs');
const jacoco = require('../coverage/phones/jacoco.cjs');
const ledger = require('../coverage/phones/ledger.cjs');
const llvm = require('../coverage/phones/llvm.cjs');
const { suiteIn } = require('../coverage/phones/swift.cjs');
const { inParts } = require('./lib/word-lines.cjs');
const { abs } = require('../lib/repo-paths.cjs');

const NONE = { reasons: {}, files: {} };
const line = (nr, mi, ci, mb, cb) =>
	`<line nr="${nr}" mi="${mi}" ci="${ci}" mb="${mb}" cb="${cb}"/>`;
const source = (name, ...lines) => `<sourcefile name="${name}">${lines.join('')}</sourcefile>`;

/** A reason of one kind for one place. */
const reasoned = (kind, place) => ({
	reasons: { why: { kind, why: 'No input gets there.' } },
	files: { 'A.java': [{ ...place, why: 'why' }] }
});

/** The report of JaCoCo: unrun lines that follow one another are one place, a line half run is another. */
function checkJacoco() {
	const text = 'class A {\n\tint a = 1;\n\tint b = 2;\n\n\tint c = 3;\n\tif (x && y) z();\n}\n';
	const report = source(
		'A.java',
		line(1, 0, 3, 0, 0),
		line(2, 4, 0, 0, 0),
		line(3, 4, 0, 2, 0),
		line(5, 4, 0, 0, 0),
		line(6, 1, 5, 1, 3)
	);
	assert.deepEqual(
		jacoco.read(report + source('Other.java', line(1, 9, 0, 0, 0)), { 'A.java': text }),
		{
			'A.java': [
				{ at: 'int a = 1; int b = 2; int c = 3;', line: 2, lines: 3, missed: 2 },
				{ at: 'if (x && y) z();', line: 6, lines: 0, missed: 1 }
			]
		}
	);
	assert.deepEqual(jacoco.read(source('A.java', line(1, 0, 3, 0, 2)), { 'A.java': text }), {
		'A.java': []
	});
	assert.throws(() => jacoco.read('<report/>', { 'A.java': text }), /names none of the sources/);
	assert.throws(() => jacoco.read(report + report, { 'A.java': text }), /Two sources/);
}

/** The report of llvm-cov: a region that starts and never ran, but not a gap nor a region without a count. */
function checkLlvm() {
	const segments = [
		[1, 1, 0, true, true, false],
		[1, 9, 0, true, true, false],
		[2, 1, 7, true, true, false],
		[3, 1, 0, true, true, true],
		[4, 1, 0, false, true, false],
		[5, 1, 0, true, false, false]
	];
	const report = {
		data: [
			{
				files: [
					{ filename: '/x/A.swift', segments },
					{ filename: '/x/Test.swift', segments }
				]
			}
		]
	};
	const nameOf = (file) => (file.endsWith('A.swift') ? 'A.swift' : null);
	assert.deepEqual(
		llvm.read(report, nameOf, () => 'guard a else { b }\nc\n'),
		{
			'A.swift': [{ at: 'guard a else { b }', line: 1, lines: 0, missed: 1 }]
		}
	);
	assert.throws(
		() =>
			llvm.read(
				report,
				() => null,
				() => ''
			),
		/names none of the sources/
	);
}

/** A reason covers the very place it names, once, and is refused once it names nothing. */
function checkReasons() {
	const place = { at: 'x();', line: 4, lines: 1, missed: 0 };
	const branch = { at: 'if (a && b) c();', line: 8, lines: 0, missed: 2 };
	const found = { 'A.java': [place] };

	const kept = ledger.explain(found, reasoned('unreachable', { at: 'x();' }));
	assert.deepEqual([kept.open, kept.stale, kept.explained.length], [{}, [], 1]);
	assert.deepEqual(ledger.problems(kept, {}), []);

	const twice = ledger.explain({ 'A.java': [place, place] }, reasoned('device', { at: 'x();' }));
	assert.deepEqual(ledger.problems(twice, {}), [
		'A.java: no test runs 1 lines and 0 branches, 0 and 0 admitted',
		'  4: x();'
	]);

	const gone = ledger.explain({}, reasoned('unreachable', { at: 'x();' }));
	assert.match(ledger.problems(gone, {}).join(), /names what is gone: x\(\);/);

	// One branch more than the reason speaks of is another place.
	const more = ledger.explain(
		{ 'A.java': [branch] },
		reasoned('unreachable', { at: branch.at, missed: 1 })
	);
	assert.equal(ledger.problems(more, {}).length, 3);

	for (const missed of [1, 2]) {
		const hangs = ledger.explain(
			{ 'A.java': [{ ...branch, missed }] },
			reasoned('timing', { at: branch.at, missed: 2 })
		);
		assert.deepEqual(ledger.problems(hangs, {}), []);
	}
	const ran = ledger.explain({ 'A.java': [] }, reasoned('timing', { at: 'x();' }));
	assert.deepEqual(ran.stale, []);
	const removed = ledger.explain({}, reasoned('timing', { at: 'x();' }));
	assert.equal(removed.stale.length, 1, 'its file is gone');

	assert.throws(() => ledger.explain({}, reasoned('lazy', { at: 'x();' })), /no kind "lazy"/);
	assert.throws(
		() => ledger.explain({}, { reasons: { a: { kind: 'device', why: 'x' } }, files: {} }),
		/used nowhere/
	);
	assert.throws(
		() => ledger.explain({}, { reasons: {}, files: { 'A.java': [{ at: 'x', why: 'b' }] } }),
		/unknown reason "b"/
	);
}

/** The gate on files: it admits what the ledger says, no more, and --raise only lowers. */
function checkGate() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'phone-coverage-'));
	const file = path.join(folder, ledger.LEDGER_FILE);
	const write = (files) => fs.writeFileSync(file, JSON.stringify({ _comment: 'kept', files }));
	const read = () => JSON.parse(fs.readFileSync(file, 'utf8'));
	const found = (n) => ({
		'A.java': Array.from({ length: n }, (_, i) => ({
			at: `x${i}();`,
			line: i + 1,
			lines: 1,
			missed: 1
		}))
	});
	const { log } = console;
	console.log = () => {};
	try {
		fs.writeFileSync(path.join(folder, ledger.REASONS_FILE), JSON.stringify(NONE));
		write({ 'A.java': { lines: 2, branches: 2 }, 'B.java': { lines: 1, branches: 0 } });
		assert.throws(
			() => gate.judge(found(3), folder),
			/no test runs 3 lines and 3 branches, 2 and 2/
		);
		assert.throws(() => gate.judge(found(3), folder, { raise: true }), /no test runs 3 lines/);
		assert.equal(read().files['A.java'].lines, 2, 'a refused measure writes nothing');
		gate.judge(found(1), folder);
		assert.equal(read().files['A.java'].lines, 2, 'only --raise writes');
		gate.judge(found(1), folder, { raise: true });
		assert.deepEqual(read(), { _comment: 'kept', files: { 'A.java': { lines: 1, branches: 1 } } });
		assert.throws(
			() => gate.judge({ 'New.java': found(1)['A.java'] }, folder),
			/New\.java: no test runs/
		);
	} finally {
		console.log = log;
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

/** Each phone has both lists, in the shape the gate reads. */
function checkLists() {
	for (const phone of ['ergoptia.android', 'ergoptia.ios']) {
		const folder = path.join(abs(phone), 'tests');
		const read = (name) => JSON.parse(fs.readFileSync(path.join(folder, name), 'utf8'));
		for (const [name, count] of Object.entries(read(ledger.LEDGER_FILE).files))
			assert.ok(count.lines + count.branches > 0, `${name} has nothing left: drop it`);
		assert.ok(ledger.explain({}, read(ledger.REASONS_FILE)).stale.length > 0, `${phone}: reasons`);
	}
}

/** The parts of the replay ask every question once, each after all that changes the engine. */
function checkParts() {
	const lines = ['keyboard\ta', 'suggest\t1', 'suggest\t2', 'learn\tb', 'suggest\t3'].map(
		(text) => ({
			line: text
		})
	);
	assert.deepEqual(inParts(lines, 2), [
		'keyboard\ta\nsuggest\t1\nlearn\tb\nsuggest\t3\n',
		'keyboard\ta\nsuggest\t2\nlearn\tb\n'
	]);
}

/** The tests of iOS are found where each Swift builds them, and a folder with none or two is refused. */
function checkSuites() {
	const before = ['KeyboardCorePackageTests.xctest', 'word-replay', 'libTestingMacros.so'];
	assert.equal(suiteIn(before, 'built'), 'KeyboardCorePackageTests.xctest');
	const since = [
		'KeyboardCoreTests.so',
		'KeyboardCoreTests-test-runner',
		'KeyboardCoreTests.swiftmodule'
	];
	assert.equal(suiteIn(since, 'built'), 'KeyboardCoreTests.so');
	for (const wrong of [['word-replay'], [...before, ...since]])
		assert.throws(() => suiteIn(wrong, 'built'), /One test program expected in built/);
}

checkJacoco();
checkLlvm();
checkReasons();
checkGate();
checkLists();
checkParts();
checkSuites();
console.log('phone coverage: the gate refuses what no test runs.');
