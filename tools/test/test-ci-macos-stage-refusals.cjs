// tools/test/test-ci-macos-stage-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Mac Stage Receipt Refusal Tests
 * DESCRIPTION:
 * Feeds each entry point of the macOS stage owner what it must refuse: a
 * foreign context, cell, host, receipt, chain or aggregate, and reads the
 * reason.
 *
 * ROOT CAUSE ENCODED:
 * The chain was tested on complete and a few broken runs; most refusals that
 * keep a release from trusting an altered receipt had no case.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const roles = require('../ci/verdicts/macos-stage-roles.cjs');
const { admitted, complete, context, host } = require('./fixtures/macos-stage-chain.cjs');

const clone = (value) => structuredClone(value);
const { all, proof } = complete();
const refuses = (action, message) =>
	assert.throws(action, message ?? assert.AssertionError, String(action));

function aForeignContextIsRefused() {
	for (const change of [
		(c) => delete c.run_id,
		(c) => (c.extra = 1),
		(c) => (c.source_sha = 'dev'),
		(c) => (c.source_sha = `${context.source_sha}a`),
		(c) => (c.run_id = '0'),
		(c) => (c.run_id = 'x1'),
		(c) => (c.event_name = 'schedule'),
		(c) => (c.release = 'false'),
		(c) => (c.complete = 'false'),
		(c) => delete c.complete,
		(c) => (c.scenarios = 'clean'),
		(c) => (c.scenarios = []),
		(c) => (c.scenarios = [1]),
		(c) => (c.scenarios = ['Clean']),
		(c) => (c.scenarios = ['a b']),
		(c) => (c.scenarios = ['clean', 'clean'])
	]) {
		const altered = clone(context);
		change(altered);
		const name = String(change);
		assert.throws(() => roles.validateContext(altered), assert.AssertionError, name);
		assert.throws(() => roles.plan('unit', altered), assert.AssertionError, name);
		assert.throws(() => roles.applePlan('e2e', altered), assert.AssertionError, name);
	}
	assert.equal(roles.validateContext(context), context);
}

function anUnknownStageOrHostIsRefused() {
	for (const action of [
		() => roles.priorStages('deploy'),
		() => roles.plan('deploy', context),
		() => roles.applePlan('deploy', context),
		() => roles.jobOf('deploy', roles.plan('integration', context)[0], context),
		() => roles.matrixOutput('deploy', 'launch'),
		() => roles.matrixOutput('build', 'launch')
	])
		refuses(action, /Unknown stage|testbuild|Unknown stage job|Expected values/);
	// The stage, then the context, are refused before any receipt is read.
	for (const read of [
		(stage, given) => roles.union(stage, [null], 'success', given, 1),
		(stage, given) => roles.record(stage, {}, 'success', null, given, {}, 1)
	]) {
		assert.throws(() => read('deploy', context), assert.AssertionError);
		assert.throws(() => read('unit', { ...context, run_id: '0' }), {
			name: 'AssertionError',
			actual: '0'
		});
	}
	refuses(() => roles.macosName('stubbed'), /Not a macOS host/);
	refuses(() => roles.macosName('riscv'), /Not a macOS host/);
	refuses(() => roles.confirmMacosVersion({ runner: 'ubuntu-latest' }, '15'), /Not a macOS cell/);
	refuses(() => roles.confirmMacosVersion({ runner: 'windows' }, '15'), /Not a macOS cell/);
	for (const version of ['x', '0.1', '15.', '.15', '15.x'])
		refuses(
			() => roles.confirmMacosVersion({ runner: 'macos-15' }, version),
			/Invalid macOS product version/
		);
	assert.equal(roles.plan('build', context)[0].timeout_minutes, 45);
}

function aLotNameIsOfItsRoleAndMac() {
	for (const [stage, role, architecture] of [
		['unit', 'lua-unit-meta', 'arm64'],
		['e2e', 'e2e-hs', 'arm64'],
		['e2e', 'tooltip-canvas', 'amd64'],
		['e2e', 'item36-native', 'arm64'],
		['e2e', 'launcher-native', 'arm64'],
		['testbuild', 'cold-bootstrap-native', 'amd64']
	])
		refuses(() => roles.roleLot(stage, role, architecture, role === 'lua-unit-meta' ? 'x' : ''));
	refuses(() => roles.roleLot('unit', 'lua-unit-meta', 'stubbed', 'nope'), /Unknown Unit module/);
	refuses(() => roles.roleLot('e2e', 'e2e-hs', 'stubbed', 1), /Invalid human lot scenario/);
	assert.equal(
		roles.roleLot('testbuild', 'launch', 'amd64', 'clean__upgraded'),
		'Installed app: clean, upgraded (macOS 15, Intel)'
	);
	assert.equal(
		roles.roleLot('testbuild', 'launch', 'host', 'clean__upgraded'),
		'Installed app: clean, upgraded, cold MLX bootstrap (macOS 26)'
	);
	// Every job of the stages before the build is named when more than one is red.
	const needs = { 'e2e-ollama-build': { result: 'failure' }, 'e2e-hs': { result: 'cancelled' } };
	assert.equal(
		roles.brokenChain('build', needs, context),
		'e2e-ollama-build ended as failure, e2e-hs ended as cancelled'
	);
	refuses(() => roles.brokenChain('build', { ...needs, extra: {} }, context));
}

function anAdmissionNeedsItsLotAndReceipts() {
	const needs = { 'e2e-hs': { result: 'success' }, 'e2e-ollama-build': { result: 'success' } };
	const displayed = roles.displayPlan('e2e', context);
	const [lot] = displayed.matrix.lot;
	const prior = () => clone(all.integration);
	const admit = (receive, chain = needs) =>
		roles.admit('e2e', lot, displayed.metadata, chain, context, 1, receive);
	refuses(
		() => admit('receipts', { 'integration-hs': { result: 'success' }, ...needs }),
		/prior|fields|Closed/
	);
	refuses(() => admit(undefined), /Missing prior receipt reader|fields/);
	const build = () => clone(all.build);
	const buildNeeds = { 'e2e-hs': { result: 'success' }, 'e2e-ollama-build': { result: 'success' } };
	const single = (receive) =>
		roles.admit('build', undefined, undefined, buildNeeds, context, 1, receive);
	refuses(() => single(undefined), /Missing prior receipt reader/);
	refuses(() => single(() => 'receipts'), /Prior stage receipts must be a list/);
	refuses(() => single(() => [null]), /Foreign stage receipt/);
	refuses(() => single(() => [prior()[0]]), /Foreign stage receipt/);
	refuses(() => roles.admit('unit', lot, {}, needs, context, 1, build), /Unknown receiving stage/);
}

function anAggregateNeedsEveryJob() {
	const green = { result: 'success' };
	const needs = { 'test-hs': green };
	assert.equal(roles.aggregate(needs, 'unit'), 'success');
	for (const stages of [[], 'deploy', ['unit', 'deploy'], null])
		refuses(() => roles.aggregate(needs, stages), /Unknown predecessor stage/);
	refuses(() => roles.aggregate(needs, 'unit', 'x'), /Same-stage needs must be a list/);
	refuses(() => roles.aggregate({}, 'unit'), /Closed stage receipt fields/);
	for (const result of ['failure', 'skipped'])
		refuses(() => roles.aggregate({ 'test-hs': { result } }, 'unit'), /did not succeed/);
	const same = (result) =>
		roles.aggregate({ ...needs, 'e2e-ollama-build': { result } }, 'unit', ['e2e-ollama-build']);
	assert.equal(same('failure'), 'success');
	for (const result of ['', 'skipped', undefined]) refuses(() => same(result), /was not asked for/);
}

function aReceiptSetIsOfThisRun() {
	const receipts = () => clone(all.integration);
	const union = (given, attempt = 1, ctx = context) =>
		roles.union('integration', given, 'success', ctx, attempt);
	assert.ok(union(receipts()).chain);
	refuses(() => roles.union('integration', receipts(), 'failure', context, 1), /did not succeed/);
	for (const attempt of [0, 1.5, '1'])
		refuses(() => union(receipts(), attempt), /Invalid receiving attempt/);
	refuses(() => union(receipts(), 1, { ...context, run_id: '0' }));
	refuses(() => roles.union('deploy', [], 'success', context, 1));
	refuses(() => union('receipts'));
	for (const change of [
		(r) => (r.schema = 2),
		(r) => (r.extra = 1),
		(r) => (r.context = { ...r.context, run_id: '9' }),
		(r) => (r.stage = 'unit'),
		(r) => (r.attempt = 2),
		(r) => (r.result = 'failure'),
		(r) => (r.attempt = 0),
		(r) => (r.prior[0].cells[0].attempt = 2),
		(r) => delete r.prior
	]) {
		const given = receipts();
		change(given[0]);
		refuses(() => union(given));
	}
}

/** A rerun may keep earlier cells: the earliest real witness of the chain is kept. */
function theEarliestWitnessIsKept() {
	// One cell ran again: its receipt carries the later history, the others the first.
	for (const order of ['first', 'last']) {
		const receipts = clone(all.e2e);
		assert.ok(receipts.length > 1);
		const rerun = receipts[order === 'first' ? 0 : receipts.length - 1];
		rerun.attempt = 2;
		// The receipts of one run share their history: this one gets its own.
		rerun.prior = clone(rerun.prior);
		for (const row of rerun.prior) for (const each of row.cells) each.attempt = 2;
		const kept = roles.union('e2e', receipts, 'success', context, 2);
		for (const row of kept.chain.slice(0, -1))
			assert.deepEqual([...new Set(row.cells.map(({ attempt }) => attempt))], [1], order);
		assert.equal(Math.max(...kept.chain.at(-1).cells.map(({ attempt }) => attempt)), 2);
	}
}

/** Among receipts of one attempt the first witness of the history stays. */
function equalAttemptsKeepTheFirstHistory() {
	const receipts = clone(all.e2e);
	for (const receipt of receipts) receipt.attempt = 2;
	const later = receipts.at(-1);
	later.prior = clone(later.prior);
	for (const row of later.prior) for (const each of row.cells) each.attempt = 2;
	const kept = roles.union('e2e', receipts, 'success', context, 2);
	assert.equal(kept.chain[0].cells[0].attempt, 1);
}

function aChainIsInStageOrder() {
	const chain = () => clone(proof.chain).slice(0, 2);
	assert.ok(roles.validateChain(chain(), 'e2e', context));
	refuses(() => roles.validateChain('chain', 'e2e', context));
	refuses(() => roles.validateChain([chain()[1], chain()[0]], 'e2e', context), /reordered/);
	for (const change of [
		(rows) => (rows[0].extra = 1),
		(rows) => (rows[0].cells[0].attempt = 0),
		(rows) => (rows[0].cells[0].attempt = 1.5),
		(rows) => (rows[0].cells[0].host.extra = 1),
		(rows) => {
			rows[0].cells[0].attempt = 2;
			rows[1].cells[0].attempt = 1;
		},
		(rows) => (rows[0].cells[0].host = { os: 'linux' }),
		(rows) => (rows[0].cells[0].host.architecture = 'mips'),
		(rows) => (rows[0].cells[0].host.os = 'darwin'),
		(rows) => (rows[0].cells[0].extra = 1),
		(rows) => (rows[0].cells[1] = rows[0].cells[0]),
		(rows) => (rows[1].cells[0].cell.timeout_minutes += 1),
		(rows) => (rows[1].cells[0].cell.role = 'x')
	]) {
		const rows = chain();
		change(rows);
		refuses(() => roles.validateChain(rows, 'e2e', context));
	}
}

function aReceiptIsOfAPlannedCell() {
	const prior = admitted('e2e', all);
	const cell = roles.plan('e2e', context)[0];
	const make = (more = {}) => {
		const given = { stage: 'e2e', cell, result: 'success', prior, context, attempt: 1, ...more };
		return roles.record(
			given.stage,
			given.cell,
			given.result,
			given.prior,
			given.context,
			given.host ?? host(given.cell),
			given.attempt
		);
	};
	assert.equal(make().schema, 1);
	refuses(() => make({ stage: 'deploy' }));
	refuses(() => make({ context: { ...context, run_id: '0' } }));
	refuses(() => make({ prior: { ...prior, extra: 1 } }));
	refuses(() => make({ prior: { ...prior, context: { ...context, run_id: '9' } } }));
	refuses(() => make({ result: 'skipped' }));
	refuses(() => make({ cell: { ...cell, role: 'x' }, host: host(cell) }), /Unplanned role/);
	refuses(() => make({ cell: { ...cell, timeout_minutes: 1 } }));
	for (const attempt of [0, 1.5]) refuses(() => make({ attempt }));
	// A first stage has no earlier attempt to compare with: its own must still count.
	const [unit] = roles.plan('unit', context);
	const empty = { context, chain: [] };
	refuses(() => make({ stage: 'unit', cell: unit, prior: empty, attempt: 0 }));
	const later = clone(prior);
	later.chain[0].cells[0].attempt = 2;
	later.chain[1].cells[0].attempt = 2;
	refuses(() => make({ prior: later }), /future attempt/);
}

function theFiveStagesMakeTheVerdict() {
	assert.ok(roles.legacyNeeds(proof, context));
	for (const change of [
		(p) => (p.extra = 1),
		(p) => (p.context = { ...context, run_id: '9' }),
		(p) => p.chain.pop(),
		(p) => (p.chain[0].extra = 1),
		(p) => (p.chain[0].cells[0].result = 'failure')
	]) {
		const given = clone(proof);
		change(given);
		refuses(() => roles.legacyNeeds(given, context));
	}
}

function onlyRegularReceiptsAreRead() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'receipts-'));
	try {
		const directory = path.join(work, 'all');
		const write = (folder, value) => {
			fs.mkdirSync(folder, { recursive: true });
			fs.writeFileSync(path.join(folder, 'receipt.json'), value);
		};
		const image = `${JSON.stringify(all.unit[0], null, 2)}\n`;
		write(path.join(directory, 'one'), image);
		assert.deepEqual(roles.readReceipts(directory), [all.unit[0]]);
		write(path.join(directory, 'one', 'deeper'), image);
		refuses(() => roles.readReceipts(directory), /Nested artifact directory/);
		fs.rmSync(path.join(directory, 'one', 'deeper'), { recursive: true });
		fs.symlinkSync(path.join(directory, 'one'), path.join(work, 'link'));
		refuses(() => roles.readReceipts(path.join(work, 'link')), /regular stage artifact/);
		refuses(
			() => roles.readReceipts(path.join(directory, 'one', 'receipt.json')),
			/regular stage artifact/
		);
		fs.symlinkSync(path.join(directory, 'one'), path.join(directory, 'linked'));
		refuses(() => roles.readReceipts(directory), /Linked stage artifact refused/);
		fs.rmSync(path.join(directory, 'linked'));
		fs.writeFileSync(path.join(directory, 'one', 'note.txt'), 'x');
		refuses(() => roles.readReceipts(directory), /Foreign stage artifact member/);
		fs.rmSync(path.join(directory, 'one', 'note.txt'));
		write(path.join(directory, 'one'), JSON.stringify(all.unit[0]));
		refuses(() => roles.readReceipts(directory), /not canonical/);
		write(path.join(directory, 'one'), ' '.repeat(65537));
		refuses(() => roles.readReceipts(directory), /Stage receipt size is invalid/);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

aForeignContextIsRefused();
anUnknownStageOrHostIsRefused();
aLotNameIsOfItsRoleAndMac();
anAdmissionNeedsItsLotAndReceipts();
anAggregateNeedsEveryJob();
aReceiptSetIsOfThisRun();
theEarliestWitnessIsKept();
equalAttemptsKeepTheFirstHistory();
aChainIsInStageOrder();
aReceiptIsOfAPlannedCell();
theFiveStagesMakeTheVerdict();
onlyRegularReceiptsAreRead();
console.log('PASS Mac stage refusals: each foreign or altered input says why');
