// tools/test/mutation/tools/diagnostics/item36.test.js

/**
 * ==============================================================================
 * MODULE: Item 36 Scoped Evidence Tests
 * DESCRIPTION: The serial transcript judge, the source receipt and the command
 * line of item36_xctest_evidence.cjs, with a fake git.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const r = require('./lib/repo.cjs');
const evidence = h.fresh('item36_xctest_evidence.cjs');

const INVENTORY = {
	ReleaseArchiveStagingTests: [
		'testBothNativeArchivesKeepSignedBundleBytesModesSymlinksAndMetadata',
		'testPreferredArchiveChecksRejectDigestVersionCorruptionAndUnknownFormat',
		'testPrivateArchiveChildEnvironmentPreservesParentAndExecutableSearchPath',
		'testRequirementDisplayEvidenceRetainsBoundedEscapedOwnedStreams',
		'testActualNativeRequirementDisplayKeepsBothStreamsAndExitStatus',
		'testCIInstallSelectsDeclaredArchiveAndPreservesIndependentSignedSource',
		'testCIPreferredArchiveNeverFallsBackAfterDigestExtractionOrSignatureRefusal',
		'testActualSparkleFileKeyBindsBothArchivesAndRefusesCrossedSameLengthSignatures'
	],
	SparkleArchiveUpdateAcceptanceTests: [
		'testPhysicalFixtureDirectoryUsesNativeRealpathThroughOwnedAlias',
		'testChildRefusalCaptureProjectsOnlyOneCompleteClosedCategory',
		'testSignatureAndApplicationFactsContainOnlyClosedObservations',
		'testUpdateProgressRequiresCompleteClosedFramesAndTheActualChildPID',
		'testStartupAdmissionRefusalIdentityRequiresExactRetiredProgressAndFixedTypedFields',
		'testRefusalErrorChainAdmitsOnlyBoundReceiptAndClosedDomainLabels',
		'testRefusalErrorChainRejectsForeignRecipientEventVersionAndNonce',
		'testRefusalErrorChainRejectsMalformedOrExcessiveIdentityRecords',
		'testNetworkProgressCounterDoesNotInventSuccessfulDelivery',
		'testServerExitRefusalMessageProjectsOnlyClosedFacts',
		'testDirectNativeChildExitACKAndCaptureRetirementAreIdempotent',
		'testSignaledOwnedChildProvidesTerminalCapturesWithoutAdmittingFinish',
		'testOwnedCensusPathAdmitsParentAliasWithoutAdoptingDirectoryReplacement',
		'testStartupFramesDistinguishActualPrefixEmptyAndRefusedCapture',
		'testActualSparkleTarXZUpdateRefusesWrongKeyPreservesOldAppAndRetriesThroughRelaunch'
	],
	HomebrewArchiveAcceptanceTests: [
		'testRealBrewZIPInstallXZUpgradeAndRefusalsPreserveInstalledState'
	]
};
const NAMES = Object.entries(INVENTORY).flatMap(([s, m]) => m.map((x) => h.caseName(s, x)));
const PASSING = () => h.run(INVENTORY);
const errorsOf = (lines, script = 0, tee = 0) =>
	evidence.evaluate(h.text(lines), script, tee).errors;

test('the frozen inventory is exactly the reviewed one', () => {
	assert.deepEqual(evidence.METHODS, INVENTORY);
	assert.deepEqual(evidence.NAMES, NAMES);
	assert.equal(NAMES.length, 24);
});

test('one complete serial Selected run is admitted', () => {
	const lines = PASSING();
	lines.splice(3, 0, '', '   ', 'free narrative text', ' error:none', 'x Test Case y', '  note');
	assert.deepEqual(evidence.evaluate(h.text(lines), 0, 0), {
		schema: 1,
		scope: 'item36-native-only',
		complete: true,
		full_package_qualified: false,
		script_status: 0,
		capture_status: 0,
		completed_methods: NAMES,
		errors: []
	});
	const long = h.run(INVENTORY, { seconds: '12' }).map((line) => line.replace('(0.001)', '(9)'));
	assert.deepEqual(errorsOf(long), []);
});

test('pipeline statuses are canonical and must be zero', () => {
	for (const [script, tee] of [
		[1, 0],
		[0, 1],
		['255', 0],
		[10, 100]
	]) {
		const result = evidence.evaluate(h.text(PASSING()), script, tee);
		assert.deepEqual(result.errors, ['pipeline']);
		assert.equal(result.complete, false);
		assert.equal(result.script_status, Number(script));
		assert.equal(result.capture_status, Number(tee));
	}
	for (const bad of [256, '01', -1, '', '1.0', ' 1', '1 ', '1000', 'x1']) {
		const refusal = { message: 'Unadmitted item 36 pipeline status.' };
		assert.throws(() => evidence.evaluate('', bad, 0), refusal, String(bad));
		assert.throws(() => evidence.evaluate('', 0, bad), refusal, String(bad));
	}
});

/** Line lookup helpers over a passing transcript. */
const index = (lines, needle) => {
	const at = lines.findIndex((line) => line.includes(needle));
	assert(at >= 0, needle);
	return at;
};
const edit = (needle, change) => {
	const lines = PASSING();
	const at = index(lines, needle);
	lines.splice(at, 1, ...[change(lines[at])].flat());
	return errorsOf(lines);
};
const moved = (needle, before) => {
	const lines = PASSING();
	const [line] = lines.splice(index(lines, needle), 1);
	lines.splice(index(lines, before), 0, line);
	return errorsOf(lines);
};
const insert = (before, ...added) => {
	const lines = PASSING();
	lines.splice(index(lines, before), 0, ...added);
	return errorsOf(lines);
};

const [A, B] = NAMES;
const STAGING = 'ReleaseArchiveStagingTests';
const HOMEBREW = 'HomebrewArchiveAcceptanceTests';
const ROOT = 'Selected tests';
const BUNDLE = 'ErgoptiPlusPackageTests.xctest';
const opening = (name) => h.SUITE_LINE(name, 'started');
const closing = (name, verdict = 'passed') => h.SUITE_LINE(name, verdict);
const started = (name) => `Test Case '${name}' started.`;
const passed = (name) => `Test Case '${name}' passed (0.001 seconds).`;

test('each suite envelope rule rejects with its own label', () => {
	const has = (errors, label, why) => assert(errors.includes(label), why + ': ' + errors);
	const afterAll = (...added) => errorsOf([...PASSING(), ...added]);
	has(afterAll(opening(ROOT)), 'root', 'second root');
	has(insert(started(A), opening(ROOT)), 'root', 'root opened inside a suite');
	has(insert(passed(A), opening(ROOT)), 'root', 'root opened during a case');
	has(insert(opening(STAGING), opening(BUNDLE)), 'bundle', 'second bundle');
	has(errorsOf([opening(BUNDLE)]), 'bundle', 'bundle outside the root');
	has(errorsOf([opening(ROOT), opening(STAGING)]), 'suite', 'suite outside the bundle');
	has(errorsOf([opening(BUNDLE), opening(STAGING)]), 'suite', 'suite outside the root');
	has(insert(started(A), opening(HOMEBREW)), 'suite', 'nested suite');
	has(afterAll(opening(STAGING)), 'suite', 'suite after the root');
	has(
		errorsOf([opening(ROOT), opening(BUNDLE), started(A), opening(STAGING)]),
		'suite',
		'suite during a case'
	);
	has(insert(opening(STAGING), opening('OtherTests')), 'foreign-suite', 'foreign opening');
	has(insert(opening(STAGING), closing('OtherTests')), 'foreign-suite', 'foreign closing');
	has(
		edit(`'${STAGING}' passed`, () => closing(STAGING, 'failed')),
		'failed-suite',
		'failed'
	);
});

test('a suite cannot be reopened after it closed', () => {
	const errors = insert(closing(BUNDLE), opening(STAGING), closing(STAGING), h.COUNT_LINE(8));
	assert.deepEqual(errors, ['suite']);
});

test('closing rules are enforced for root, bundle and suite', () => {
	const open = [opening(ROOT), opening(BUNDLE)];
	const only = (lines, label) => assert(errorsOf(lines).includes(label), label + ' ' + lines);
	only([closing(ROOT)], 'root');
	only([...open, closing(ROOT)], 'root');
	only([closing(BUNDLE)], 'bundle');
	only([opening(ROOT), closing(BUNDLE)], 'bundle');
	only([...open, opening(STAGING), closing(BUNDLE)], 'bundle');
	only([...open, started(A), closing(BUNDLE)], 'bundle');
	// The root closes only once the bundle summary was read, with nothing open.
	const done = [...open, closing(BUNDLE), h.COUNT_LINE(24)];
	assert.deepEqual(errorsOf([...done, closing(ROOT), h.COUNT_LINE(24)]), ['incomplete']);
	only([...done, started(A), closing(ROOT)], 'root');
	only([opening(BUNDLE), closing(BUNDLE), h.COUNT_LINE(24), closing(ROOT)], 'root');
	only([...done, opening(STAGING), closing(ROOT)], 'root');
	// A suite closes only inside the root and between cases.
	const running = [...open, opening(STAGING)];
	only([...running, started(A), closing(STAGING)], 'suite');
	only([opening(STAGING), closing(STAGING)], 'suite');
	assert(!errorsOf([...running, closing(STAGING)]).includes('suite'));
});

test('case rules reject foreign, repeated, overlapping and misplaced starts', () => {
	const open = [opening(ROOT), opening(BUNDLE), opening(STAGING)];
	const labels = (...lines) => errorsOf(lines);
	assert.deepEqual(labels(...open, started(A)), ['incomplete']);
	assert.deepEqual(labels(started(A)), ['start', 'incomplete']);
	assert.deepEqual(labels(...open, started(A), started(B)), ['start', 'incomplete']);
	assert.deepEqual(labels(...open, started('-[ErgoptiPlusTests.' + STAGING + ' testNew]')), [
		'start',
		'incomplete'
	]);
	assert.deepEqual(labels(...open, started(A), passed(A), started(A)), ['start', 'incomplete']);
	assert.deepEqual(labels(...open, started(NAMES[8])), ['start', 'incomplete']);
	assert.deepEqual(labels(...open, passed(A)), ['terminal', 'incomplete']);
	assert.deepEqual(labels(...open, started(A), passed(B)), ['terminal', 'incomplete']);
	assert.deepEqual(labels(passed(A)), ['terminal', 'incomplete']);
	for (const verdict of ['failed', 'skipped'])
		assert.deepEqual(
			edit(`${A}' passed`, (l) => l.replace('passed', verdict)),
			['failed-or-skipped-case']
		);
	assert.deepEqual(insert(closing(BUNDLE), passed(A)), ['terminal']);
});

test('a case finishing outside the root is refused', () => {
	assert.deepEqual(
		errorsOf([opening(ROOT), opening(BUNDLE), opening(STAGING), started(A)]).includes('terminal'),
		false
	);
	const lines = [...PASSING(), started(A), passed(A)];
	assert.deepEqual(errorsOf(lines), ['start', 'terminal']);
});

test('each summary must state its exact count without failures', () => {
	const summaries = PASSING()
		.map((line, at) => (line.includes('Executed') ? at : -1))
		.filter((at) => at >= 0);
	assert.equal(summaries.length, 5);
	for (const at of summaries) {
		const good = PASSING()[at];
		const total = Number(/Executed (\d+)/.exec(good)[1]);
		for (const bad of [
			good.replace(`Executed ${total}`, `Executed ${total + 1}`),
			good.replace(`Executed ${total}`, `Executed 0${total}`),
			good.replace('with 0 failures', 'with 1 failures'),
			good.replace('(0 unexpected)', '(1 unexpected)'),
			'noise ' + good.trim(),
			'other line'
		]) {
			const lines = PASSING();
			lines[at] = bad;
			assert(errorsOf(lines).includes('summary'), `${at} ${bad}`);
		}
		const spaced = PASSING();
		spaced.splice(at, 0, '', ' ');
		assert.deepEqual(errorsOf(spaced), []);
	}
});

test('a run missing its final summary is incomplete', () => {
	assert.deepEqual(errorsOf(PASSING().slice(0, -1)), ['incomplete']);
	assert.deepEqual(errorsOf([]), ['incomplete']);
});

test('a suite never run or a case never run is incomplete', () => {
	const without = { ...INVENTORY };
	delete without.HomebrewArchiveAcceptanceTests;
	assert.deepEqual(errorsOf(h.run(without)), ['summary', 'incomplete']);
	const short = {
		...INVENTORY,
		ReleaseArchiveStagingTests: INVENTORY.ReleaseArchiveStagingTests.slice(1)
	};
	assert.deepEqual(errorsOf(h.run(short)), ['summary', 'incomplete']);
});

test('stray frames, counts and diagnostics are refused', () => {
	for (const line of [
		'Test Suite nonsense',
		'Test Case nonsense',
		'  Executed 3 tests',
		'error: boom',
		'fatal error: boom',
		'/a.swift:1: error: boom',
		'x: fatal error: y'
	])
		assert.deepEqual(insert(opening(STAGING), line), ['unadmitted-test-frame'], line);
	for (const line of [
		` ${opening(ROOT)}`,
		`x ${started(A)}`,
		`${started(A)} x`,
		`x ${passed(A)}`,
		`x ${closing(ROOT)}`,
		'note Executed 3 tests',
		`${passed(A)} x`,
		'xerror: not a diagnostic'
	])
		assert.deepEqual(
			errorsOf([...PASSING(), line]),
			/^Test (Suite|Case) /.test(line) ? ['unadmitted-test-frame'] : [],
			line
		);
});

test('singular durations are terminal frames', () => {
	assert.deepEqual(
		edit(`${A}' passed`, () => `Test Case '${A}' passed (1 second).`),
		[]
	);
});

test('nothing may be opened over an open suite or case', () => {
	const has = (lines, label) => assert(errorsOf(lines).includes(label), label + ' ' + lines);
	has([opening(STAGING), opening(ROOT)], 'root');
	has([started(A), opening(ROOT)], 'root');
	has([opening(ROOT), opening(STAGING), opening(BUNDLE)], 'bundle');
	has([opening(ROOT), started(A), opening(BUNDLE)], 'bundle');
	has([opening(ROOT), opening(BUNDLE), opening(STAGING), opening(HOMEBREW)], 'suite');
});

test('nothing is admitted once the root closed early', () => {
	const early = [opening(ROOT), opening(BUNDLE), opening(STAGING)];
	const after = (running, line) =>
		errorsOf([...early, ...running, closing(ROOT), h.COUNT_LINE(24), line]);
	assert(after([], closing(BUNDLE)).includes('bundle'));
	assert(
		errorsOf([
			opening(ROOT),
			opening(BUNDLE),
			closing(ROOT),
			h.COUNT_LINE(24),
			closing(BUNDLE)
		]).includes('bundle')
	);
	assert(after([], closing(STAGING)).includes('suite'));
	assert(after([], started(A)).includes('start'));
	assert(after([started(A)], passed(A)).includes('terminal'));
});

test('each unfinished envelope alone makes the run incomplete', () => {
	assert.deepEqual(errorsOf(PASSING().slice(0, -2)), ['incomplete']);
	const noBundle = PASSING();
	noBundle.splice(index(noBundle, `'${BUNDLE}' passed`), 2);
	assert.deepEqual(errorsOf(noBundle), ['root', 'incomplete']);
	assert.deepEqual(errorsOf([...PASSING(), opening(STAGING)]), ['suite', 'incomplete']);
	assert.deepEqual(errorsOf([...PASSING(), started(A)]), ['start', 'incomplete']);
	assert.deepEqual(errorsOf([...PASSING(), closing(ROOT)]), ['root', 'incomplete']);
	assert.deepEqual(errorsOf([...PASSING(), opening(STAGING), closing(STAGING)]), [
		'suite',
		'incomplete'
	]);
});

test('only frozen names are reported as completed', () => {
	const result = evidence.evaluate(h.text([...PASSING(), passed('foreign')]), 0, 0);
	assert.deepEqual(result.completed_methods, NAMES);
});

test('every dropped, repeated or swapped frame is refused', () => {
	for (const [label, lines] of h.corruptions(PASSING()))
		assert.notDeepEqual(errorsOf(lines), [], label);
});

/** A checkout holding the three test classes and one file under every source root. */
function checkout(t, extra = {}) {
	const files = {
		[r.LAUNCHER + '/Package.swift']: 'package\n',
		'apps/ergoptia/src/macos/updater/adapters/release_stage.sh': 'sh\n',
		'apps/ergoptia/src/_shared/updater/data/defaults.json': '{}\n',
		'tools/build/b.cjs': 'b\n',
		'tools/diagnostics/d.cjs': 'd\n',
		'README.md': 'outside the inventory\n'
	};
	for (const [suite, methods] of Object.entries(INVENTORY))
		files[`${r.TESTS}/${suite}.swift`] = r.swiftClass(suite, [...methods].reverse());
	return r.repository(t, { ...files, ...extra });
}

test('the source receipt hashes exactly the tracked inputs of a clean candidate', (t) => {
	const { root, state, calls } = checkout(t);
	const receipt = evidence.sourceReceipt(root, r.CANDIDATE);
	assert.deepEqual(receipt, {
		schema: 1,
		scope: 'item36-native-only',
		candidate: r.CANDIDATE,
		sources: r.hashes(
			root,
			state.tracked.filter((file) => file !== 'README.md')
		)
	});
	assert.deepEqual(Object.keys(receipt.sources), Object.keys(receipt.sources).toSorted());
	const L = r.LAUNCHER;
	assert.deepEqual(
		calls.map((call) => call.args),
		[
			['rev-parse', 'HEAD'],
			['diff', '--exit-code', 'HEAD', '--'],
			['ls-files', '--others', '-z', '--', `${L}/Sources`, `${L}/Tests`],
			['ls-files', '--others', '-z', '--', L],
			[
				'ls-files',
				'-z',
				'--',
				L,
				'apps/ergoptia/src/macos/updater/adapters/release_stage.sh',
				'apps/ergoptia/src/_shared/updater/data/defaults.json',
				'tools/build',
				'tools/diagnostics'
			]
		]
	);
	for (const call of calls) assert.deepEqual(call.options, { cwd: root, encoding: 'utf8' });
});

test('the source receipt refuses a changed or unbound checkout', (t) => {
	const { root, state } = checkout(t);
	const refused = (message) =>
		assert.throws(() => evidence.sourceReceipt(root, r.CANDIDATE), { message });
	for (const bad of ['c'.repeat(39), 'c'.repeat(41), 'C'.repeat(40), 'x' + r.CANDIDATE])
		assert.throws(() => evidence.sourceReceipt(root, bad), {
			message: 'Unadmitted item 36 candidate.'
		});
	assert.throws(() => evidence.sourceReceipt(root, r.CANDIDATE + 'x'), /Unadmitted item 36/);
	state.head = 'd'.repeat(40);
	refused('Item 36 source candidate changed.');
	state.head = r.CANDIDATE;
	state.refuse = (args) => args[0] === 'diff';
	refused('git refused');
	state.refuse = null;
	const unbound = 'Item 36 source contains an unbound compiler input.';
	const L = r.LAUNCHER;
	for (const other of [
		`${L}/Sources/x.swift`,
		`${L}/Tests/x.bin`,
		`${L}/Package.swift`,
		`${L}/Package@swift-5.9.swift`
	]) {
		state.others = [other];
		refused(unbound);
	}
	for (const other of [
		`${L}/sub/Package.swift`,
		`${L}/Packagex.swift`,
		`${L}/Package@swift-.swift`,
		`${L}/Package.swiftx`,
		`${L}/Package.resolved`
	]) {
		state.others = [other];
		assert.equal(evidence.sourceReceipt(root, r.CANDIDATE).schema, 1, other);
	}
});

test('the source receipt refuses an unusable inventory', (t) => {
	const { root, state } = checkout(t);
	const refused = (message) =>
		assert.throws(() => evidence.sourceReceipt(root, r.CANDIDATE), { message });
	const tracked = state.tracked;
	state.tracked = [];
	refused('Item 36 source inventory unavailable.');
	state.tracked = tracked.filter((file) => !file.endsWith(`${HOMEBREW}.swift`));
	refused('Item 36 test source unavailable.');
	state.tracked = tracked;
	const file = path.join(root, r.TESTS, `${HOMEBREW}.swift`);
	const original = fs.readFileSync(file, 'utf8');
	for (const text of [original + 'func testExtra() {}\n', '', 'func testOther() {}\n']) {
		fs.writeFileSync(file, text);
		refused('Item 36 independent method inventory differs.');
	}
	// Only declarations count, not other words holding the same letters.
	fs.writeFileSync(file, original + 'xfunc testExtra()\nfunc helper()\n// func test (\n');
	assert.equal(evidence.sourceReceipt(root, r.CANDIDATE).schema, 1);
	fs.writeFileSync(file, original);
	fs.rmSync(path.join(root, 'tools/build/b.cjs'));
	fs.symlinkSync(file, path.join(root, 'tools/build/b.cjs'));
	refused('Item 36 source is not a regular tracked file.');
});

const REFUSED =
	'::error::Item 36 scoped native evidence refused; full package remains unqualified.';

test('begin then judge writes a private receipt and reports it', (t) => {
	const { root } = checkout(t);
	const out = h.tmp(t);
	const lines = h.consoleLines(t);
	const before = out + '/before.json';
	assert.equal(evidence.main(['begin', r.CANDIDATE, before], root), 0);
	const receipt = evidence.sourceReceipt(root, r.CANDIDATE);
	assert.equal(fs.readFileSync(before, 'utf8'), JSON.stringify(receipt, null, '\t') + '\n');
	assert.equal(fs.statSync(before).mode & 0o777, 0o600);
	assert.equal(evidence.main(['begin', r.CANDIDATE, before], root), 1, 'never overwrites');
	const log = h.write(out, 'log', h.text(PASSING()));
	const result = out + '/result.json';
	const args = ['judge', log, '0', '0', r.CANDIDATE, before, result];
	assert.equal(evidence.main(args, root), 0);
	assert.equal(
		fs.readFileSync(result, 'utf8'),
		JSON.stringify({ ...evidence.evaluate(h.text(PASSING()), 0, 0), source: receipt }, null, '\t') +
			'\n'
	);
	assert.equal(fs.statSync(result).mode & 0o777, 0o600);
	assert.deepEqual(lines.log, [
		`::notice title=Item 36 scoped native qualification::complete=true methods=24 full_package_qualified=false candidate=${r.CANDIDATE}`
	]);
	assert.equal(evidence.main(args, root), 1, 'never overwrites a verdict');
	assert.equal(
		evidence.main([...args.slice(0, 2), '1', ...args.slice(3, 6), out + '/r2'], root),
		1
	);
	assert(lines.log[1].includes('complete=false methods=24'));
	assert.deepEqual(lines.error, [REFUSED, REFUSED]);
});

test('main refuses a changed source, other modes and other arities', (t) => {
	const { root } = checkout(t);
	const out = h.tmp(t);
	const lines = h.consoleLines(t);
	const before = out + '/before.json';
	evidence.main(['begin', r.CANDIDATE, before], root);
	const log = h.write(out, 'log', h.text(PASSING()));
	const good = ['judge', log, '0', '0', r.CANDIDATE, before, out + '/v'];
	for (const args of [
		[],
		['begin', r.CANDIDATE],
		['begin', r.CANDIDATE, out + '/a', 'x'],
		['other', r.CANDIDATE, out + '/b'],
		['other', ...good.slice(1)],
		good.slice(0, 6),
		[...good, 'x']
	])
		assert.equal(evidence.main(args, root), 1, args.join(' '));
	assert(!fs.existsSync(out + '/a') && !fs.existsSync(out + '/b') && !fs.existsSync(out + '/v'));
	fs.writeFileSync(path.join(root, 'tools/build/b.cjs'), 'changed\n');
	assert.equal(evidence.main(good, root), 1);
	assert(!fs.existsSync(out + '/v'));
	assert.equal(lines.log.length, 0);
});

test('main defaults to the checkout that holds the reader', (t) => {
	const { calls } = checkout(t);
	h.consoleLines(t);
	evidence.main(['begin', r.CANDIDATE, h.tmp(t) + '/x']);
	assert.equal(calls[0].options.cwd, path.resolve(h.TOOLS, '..'));
});

test('captures are read only as bounded stable regular files', (t) => {
	const { root } = checkout(t);
	const out = h.tmp(t);
	h.consoleLines(t);
	const before = out + '/before.json';
	evidence.main(['begin', r.CANDIDATE, before], root);
	let n = 0;
	// The transcript is admitted when a verdict is written, whatever it says.
	r.boundedReader(
		t,
		(file) => {
			const result = out + '/verdict' + n++;
			evidence.main(['judge', file, '0', '0', r.CANDIDATE, before, result], root);
			return fs.existsSync(result);
		},
		16777216
	);
});

test('the begin receipt is read under its own smaller bound', (t) => {
	const { root } = checkout(t);
	const out = h.tmp(t);
	h.consoleLines(t);
	const before = out + '/before.json';
	evidence.main(['begin', r.CANDIDATE, before], root);
	const log = h.write(out, 'log', h.text(PASSING()));
	const receipt = fs.readFileSync(before, 'utf8');
	const padded = (size) =>
		h.write(out, 'padded' + size, receipt + ' '.repeat(size - Buffer.byteLength(receipt)));
	const judge = (file, name) =>
		evidence.main(['judge', log, '0', '0', r.CANDIDATE, file, out + '/' + name], root);
	assert.equal(judge(padded(1048576), 'a'), 0);
	assert.equal(judge(padded(1048577), 'b'), 1);
});

test('the command line hands its arguments to main and exits with the verdict', () => {
	const probe = require.resolve('./lib/git-probe.cjs');
	const result = h.cli('item36_xctest_evidence.cjs', ['begin', r.CANDIDATE, 'never'], {
		preload: [probe]
	});
	assert.equal(result.status, 1);
	assert.equal(result.stdout, `PROBE git rev-parse in ${path.resolve(h.TOOLS, '..')}\n`);
	assert.equal(result.stderr, REFUSED + '\n');
});
