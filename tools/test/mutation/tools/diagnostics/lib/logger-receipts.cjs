// tools/test/mutation/tools/diagnostics/lib/logger-receipts.cjs

/**
 * ==============================================================================
 * MODULE: Logger Evidence Receipt Tests
 * DESCRIPTION: Source receipts and command lines of the daemon, numeric and
 * original logger scopes, over a fake checkout and a fake git.
 * ==============================================================================
 */
'use strict';

const { rel } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const h = require('./harness.cjs');
const r = require('./repo.cjs');
const { checkout } = require('./repo-scoped.cjs');
const { SCOPES, INPUTS, REGRESSION } = require('./scopes.cjs');
h.fresh('macos/xctest/native_daemon_log_xctest_evidence.cjs');

const DAEMON_TEST = `${r.TESTS}/OwnedSuspendedImageTests.swift`;
const EPOCH = { candidate: r.CANDIDATE, run_id: '4', run_attempt: '3', architecture: 'arm64' };
const ARGS = [r.CANDIDATE, '4', '3', 'arm64'];

/** Swift sources whose methods the scope receipt verifies. */
function sources(key) {
	if (key === 'daemon')
		return {
			[DAEMON_TEST]:
				'func testEarlierClass() {}\n' +
				r.swiftClass(SCOPES.daemon.cls, [...SCOPES.daemon.methods].reverse())
		};
	if (key === 'numeric')
		return {
			[`${r.TESTS}/${SCOPES.numeric.cls}.swift`]: r.swiftClass(
				SCOPES.numeric.cls,
				[...SCOPES.numeric.methods].reverse()
			)
		};
	return Object.fromEntries(
		Object.entries(REGRESSION).map(([suite, methods]) => [
			`${r.TESTS}/${suite}.swift`,
			r.swiftClass(suite, [...methods].reverse())
		])
	);
}

const CASES = {
	daemon: {
		module: 'macos/xctest/native_daemon_log_xctest_evidence.cjs',
		scope: 'native-daemon-log-seven',
		testFile: DAEMON_TEST,
		passing: () => h.run({ [SCOPES.daemon.cls]: SCOPES.daemon.methods }),
		tag: 'DAEMON_LOG_XCTEST',
		total: 7,
		note: 'packaged_ollama_qualified=false',
		refusal: 'DAEMON_LOG_XCTEST refused; packaged daemon and full suite remain unqualified.',
		unavailable: 'Logging tests unavailable.',
		drift: 'Independent seven inventory changed.',
		special: 'Logging source refused.'
	},
	numeric: {
		module: 'macos/xctest/native_logger_numeric_xctest_evidence.cjs',
		scope: 'native-logger-numeric-three',
		testFile: `${r.TESTS}/${SCOPES.numeric.cls}.swift`,
		passing: () => h.run({ [SCOPES.numeric.cls]: SCOPES.numeric.methods }),
		tag: 'LOGGER_NUMERIC_XCTEST',
		total: 3,
		note: 'packaged_ollama_qualified=false',
		refusal: 'LOGGER_NUMERIC_XCTEST refused; original logger and full suite remain unqualified.',
		unavailable: 'Numeric logger tests unavailable.',
		drift: 'Numeric logger inventory changed.',
		special: 'Numeric logger source refused.'
	},
	regression: {
		module: 'macos/xctest/native_logger_regression_xctest_evidence.cjs',
		scope: 'native-logger-original-forty-two',
		testFile: `${r.TESTS}/OwnedLogDirectoryTests.swift`,
		passing: () => h.run(REGRESSION),
		tag: 'LOGGER_ORIGINAL_XCTEST',
		total: 36,
		note: 'packaged_ollama_qualified=false',
		refusal: 'LOGGER_ORIGINAL_XCTEST refused; daemon and full suite remain unqualified.',
		unavailable: 'Original logger tests unavailable.',
		drift: 'Original logger independent inventory changed.',
		special: 'Original logger source refused.'
	}
};

/** Registers the receipt and command line tests of one scope. */
function register(key) {
	const spec = CASES[key];
	const module = require(h.diagnostics(spec.module));
	const make = (t) => checkout(t, INPUTS[key], sources(key));

	test(`${key}: the epoch is closed`, () => {
		assert.deepEqual(module.context(...ARGS), EPOCH);
		for (const args of r.refusedEpochs())
			assert.throws(() => module.context(...args), { message: 'Logging epoch refused.' });
		const widest = [r.CANDIDATE, '1' + '0'.repeat(19), '999999', 'amd64'];
		assert.equal(module.context(...widest).run_id, widest[1]);
	});

	test(`${key}: the receipt binds the scope inputs`, (t) => {
		const { root, calls } = make(t);
		const receipt = module.sourceReceipt(root, { ...EPOCH });
		const { schema, scope, sources: hashed, ...epoch } = receipt;
		assert.deepEqual([schema, scope, epoch], [1, spec.scope, EPOCH]);
		for (const input of INPUTS[key])
			assert.equal(hashed[input], r.hashes(root, [input])[input], input);
		// The scope inputs come on top of the tracked source inventory.
		const { sourceReceipt } = require(h.diagnostics('macos/xctest/item36_xctest_evidence.cjs'));
		for (const [input, hash] of Object.entries(sourceReceipt(root, EPOCH.candidate).sources))
			assert.equal(hashed[input], hash, input);
		const unmatched = calls.filter((call) => call.args.includes('--error-unmatch'));
		assert.deepEqual(
			unmatched.map((call) => call.args),
			INPUTS[key].map((input) => ['ls-files', '--error-unmatch', '--', input])
		);
		for (const call of unmatched) assert.deepEqual(call.options, { cwd: root, stdio: 'pipe' });
	});

	test(`${key}: the receipt refuses missing, special or drifted inputs`, (t) => {
		const { root, state } = make(t);
		const refused = (message) =>
			assert.throws(() => module.sourceReceipt(root, EPOCH), { message });
		const tracked = state.tracked;
		state.tracked = tracked.filter((file) => file !== INPUTS[key][0]);
		refused('untracked ' + INPUTS[key][0]);
		state.tracked = tracked.filter((file) => file !== spec.testFile);
		if (!INPUTS[key].includes(spec.testFile)) refused(spec.unavailable);
		state.tracked = tracked;
		const file = path.join(root, spec.testFile);
		const original = fs.readFileSync(file, 'utf8');
		fs.writeFileSync(file, original + '\tfunc testExtra() {}\n');
		refused(spec.drift);
		fs.writeFileSync(file, original.replace(/\tfunc test(?!EarlierClass)\w+\(\) \{\}\n/, ''));
		refused(spec.drift);
		if (key === 'daemon') {
			const head = `final class ${SCOPES.daemon.cls}: XCTestCase {`;
			for (const text of [original.replace(head, 'class Other {'), original + head]) {
				fs.writeFileSync(file, text);
				refused('Logging class inventory refused.');
			}
		}
		fs.writeFileSync(file, original);
		const input = path.join(root, rel('github.workflows', 'ci-macos.yml'));
		fs.rmSync(input);
		fs.symlinkSync(file, input);
		refused(spec.special);
		assert.throws(() => module.sourceReceipt(root, { ...EPOCH, run_id: '0' }), /epoch refused/);
	});

	// Sets of names would not show a case that started again and never ended.
	test(`${key}: a finished case that starts again is refused`, () => {
		const lines = spec.passing();
		const first = lines.find((line) => line.startsWith('Test Case'));
		const finished = lines.findIndex(
			(line) => line.startsWith('Test Case') && / passed /.test(line)
		);
		lines.splice(finished + 1, 0, first);
		assert.equal(module.evaluate(h.text(lines), 0, 0).complete, false);
	});

	registerCommands(key, spec, module, make);
}

/** Registers the begin, judge and command line tests of one scope. */
function registerCommands(key, spec, module, make) {
	test(`${key}: begin and judge write private receipts`, (t) => {
		const { root } = make(t);
		const out = h.tmp(t);
		const lines = h.consoleLines(t);
		const before = out + '/before';
		assert.equal(module.main(['begin', ...ARGS, before], root), 0);
		const receipt = module.sourceReceipt(root, EPOCH);
		assert.equal(fs.readFileSync(before, 'utf8'), JSON.stringify(receipt, null, 2) + '\n');
		assert.equal(fs.statSync(before).mode & 0o777, 0o600);
		assert.equal(module.main(['begin', ...ARGS, before], root), 1);
		const body = h.text(spec.passing());
		const log = h.write(out, 'log', body);
		const result = out + '/result';
		const args = ['judge', log, '0', '0', ...ARGS, before, result];
		assert.equal(module.main(args, root), 0);
		assert.equal(
			fs.readFileSync(result, 'utf8'),
			JSON.stringify({ ...module.evaluate(body, 0, 0), source: receipt }, null, 2) + '\n'
		);
		assert.equal(fs.statSync(result).mode & 0o777, 0o600);
		assert.equal(module.main(args, root), 1, 'never overwrites');
		assert.equal(module.main(['judge', log, '6', '0', ...ARGS, before, out + '/failed'], root), 6);
		const line = (ok) =>
			`${spec.tag} complete=${ok} cases=${spec.total}/${spec.total} ${spec.note}`;
		assert.deepEqual(lines.log, [line(true), line(false)]);
		assert.deepEqual(lines.error, [spec.refusal, spec.refusal]);
	});

	test(`${key}: main refuses other shapes, drift and unbounded captures`, (t) => {
		const { root } = make(t);
		const out = h.tmp(t);
		const lines = h.consoleLines(t);
		const before = out + '/before';
		module.main(['begin', ...ARGS, before], root);
		const body = h.text(spec.passing());
		const log = h.write(out, 'log', body);
		const good = ['judge', log, '0', '0', ...ARGS, before, out + '/v'];
		for (const args of [
			[],
			['begin', ...ARGS],
			['begin', ...ARGS, out + '/a', 'x'],
			['x', ...ARGS, out + '/a'],
			good.slice(0, 9),
			[...good, 'x'],
			['x', ...good.slice(1)]
		])
			assert.equal(module.main(args, root), 1, args.join(' '));
		assert(!fs.existsSync(out + '/a') && !fs.existsSync(out + '/v'));
		const judged = (transcript, receipt, name) =>
			module.main(['judge', transcript, '0', '0', ...ARGS, receipt, out + '/' + name], root);
		r.captureBounds(out, before, body, judged);
		const text = fs.readFileSync(before, 'utf8');
		const duplicated = h.write(out, 'dup', text.replace('{', '{"schema": 1,'));
		assert.equal(judged(log, duplicated, 'd'), 1);
		fs.writeFileSync(path.join(root, INPUTS[key][0]), 'changed\n');
		assert.equal(judged(log, before, 'g'), 1);
		for (const name of ['c', 'd', 'f', 'g']) assert(!fs.existsSync(out + '/' + name), name);
		assert.equal(lines.log.length, 2);
	});

	test(`${key}: main defaults to its own checkout and the command line hands over`, (t) => {
		const { calls } = make(t);
		h.consoleLines(t);
		module.main(['begin', ...ARGS, h.tmp(t) + '/x']);
		const repository = path.resolve(h.TOOLS, '..');
		assert.equal(calls[0].options.cwd, repository);
		const probe = require.resolve('./git-probe.cjs');
		const result = h.cli(spec.module, ['begin', ...ARGS, 'never'], { preload: [probe] });
		assert.equal(result.status, 1);
		assert.equal(result.stdout, `PROBE git rev-parse in ${repository}\n`);
		assert.equal(result.stderr, spec.refusal + '\n');
	});
}

module.exports = { register };
