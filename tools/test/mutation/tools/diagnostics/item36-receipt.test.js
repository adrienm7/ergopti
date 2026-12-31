// tools/test/mutation/tools/diagnostics/item36-receipt.test.js

/**
 * ==============================================================================
 * MODULE: Item 36 Receipt Tests
 * DESCRIPTION: The source receipt and command line of item36_xctest_evidence.cjs, with a fake git.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { rel } = require('#paths');
const h = require('./lib/harness.cjs');
const r = require('./lib/repo.cjs');
const { evidence, ITEM36, PASSING, A, HOMEBREW } = require('./lib/item36.cjs');

/** A checkout holding the three test classes and one file under every source root. */
function checkout(t, extra = {}) {
	const files = {
		[r.LAUNCHER + '/Package.swift']: 'package\n',
		[rel('ergoptia.macos', 'updater', 'adapters', 'release_stage.sh')]: 'sh\n',
		[rel('updater', 'data', 'defaults.json')]: '{}\n',
		[rel('tools.build', 'b.cjs')]: 'b\n',
		[rel('tools', 'diagnostics', 'd.cjs')]: 'd\n',
		'README.md': 'outside the inventory\n'
	};
	for (const [suite, methods] of Object.entries(ITEM36))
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
				rel('ergoptia.macos', 'updater', 'adapters', 'release_stage.sh'),
				rel('updater', 'data', 'defaults.json'),
				rel('tools.build'),
				rel('tools', 'diagnostics')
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
	fs.rmSync(path.join(root, rel('tools.build', 'b.cjs')));
	fs.symlinkSync(file, path.join(root, rel('tools.build', 'b.cjs')));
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
	fs.writeFileSync(path.join(root, rel('tools.build', 'b.cjs')), 'changed\n');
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
	const result = h.cli('macos/xctest/item36_xctest_evidence.cjs', ['begin', r.CANDIDATE, 'never'], {
		preload: [probe]
	});
	assert.equal(result.status, 1);
	assert.equal(result.stdout, `PROBE git rev-parse in ${path.resolve(h.TOOLS, '..')}\n`);
	assert.equal(result.stderr, REFUSED + '\n');
});
