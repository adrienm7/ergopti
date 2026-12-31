// tools/test/test-wine-batches.cjs

/**
 * ==============================================================================
 * MODULE: A Test That Silences The Keyboard Runs Alone Under Wine
 * DESCRIPTION:
 * Holds which files share a process: every file runs once, in the order given,
 * and a file whose cause outlives its tests shares its process with none.
 *
 * ROOT CAUSE ENCODED:
 * test_accented_shortcuts_emit_behaviour.ahk was red in every full run and green
 * alone: test_rows_policy.ahk, in the same process, had silenced the keyboard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { batchesOf, gatherSources, replayArguments } = require('./lib/wine-batches.cjs');
const { parseArguments, processFiles } = require('./find-order-culprit.cjs');
const { seeded, shuffled } = require('./lib/stress-plan.cjs');
const ledger = require('./lib/ahk-wine-ledger.cjs');

const LISTED = {
	causes: { deaf: { why: 'x', alone: true }, slow: { why: 'x' } },
	tests: { b: { 'a test': 'slow', another: 'deaf' }, d: { 'a test': 'slow' } }
};
assert.deepEqual(batchesOf(['a', 'b', 'c', 'd', 'e'], 2, LISTED), [['a', 'c'], ['d', 'e'], ['b']]);
assert.deepEqual(batchesOf(['b'], 60, LISTED), [['b']]);
assert.deepEqual(batchesOf([], 60, LISTED), []);

// The files that read the driver's sources share one process per desktop, where the
// first of them stood; each process that ran one used to read the driver again. They are
// dealt in turn: cut in a row, one process held half of the time.
const mixed = ['near', 'meta/1', 'b', 'meta/2', 'c', 'meta/3', 'd', 'meta/4', 'meta/5'];
assert.deepEqual(gatherSources(mixed, 2, 2, LISTED), [
	['near', 'c'],
	['meta/1', 'meta/3', 'meta/5'],
	['b'],
	['meta/2', 'meta/4'],
	['d']
]);
assert.deepEqual(gatherSources(['meta/1', 'meta/2', 'meta/3'], 2, 4, LISTED), [
	['meta/1', 'meta/3'],
	['meta/2']
]);
assert.deepEqual(gatherSources([], 60, 4, LISTED), []);

// The two files of the defect, under the tracked ledger.
const ROWS = 'unit/layouts/engine/registry/test_rows_policy.ahk';
const TYPED = 'unit/layouts/engine/test_accented_shortcuts_emit_behaviour.ahk';
assert.deepEqual(batchesOf([ROWS, TYPED], 60), [[TYPED], [ROWS]]);
assert.ok(
	Object.values(ledger.read().tests[ROWS]).every((cause) => ledger.read().causes[cause].alone),
	'its listed tests name the cause that isolates it'
);

// The search of an earlier culprit replays the same split as the run.
const files = [ROWS, TYPED, ...Array.from({ length: 130 }, (_, index) => `unit/${index}.ahk`)];
assert.deepEqual(processFiles(files, { seed: 7, file: ROWS }), [ROWS]);
const shared = processFiles(files, { seed: 7, file: TYPED });
assert.ok(shared.includes(TYPED) && !shared.includes(ROWS));
assert.deepEqual(
	shared,
	shuffled(files, seeded(7)).filter((file) => shared.includes(file)),
	'in the order of the run'
);

// Fifteen tests were red in one process and green alone, and nothing said what the
// process had run: a run prints what replays it, which the search reads.
const PROCESSES = [['unit/a.ahk', 'unit/b.ahk'], ['unit/c.ahk', 'unit/d.ahk'], ['unit/e.ahk']];
const reds = ['b', 'a', 'e'].map((name) => ({
	file: `unit/${name}.ahk`,
	test: `it's ${name} - x`
}));
const commands = replayArguments(reds, PROCESSES, 9);
assert.equal(commands.length, 1, 'one per process, none for a file that ran alone');
const { seed, ...asked } = parseArguments(commands[0]);
assert.deepEqual([seed, asked.file, asked.test], [9, 'unit/b.ahk', "it's b - x"]);
assert.deepEqual(processFiles([], { ...asked, seed }), PROCESSES[0], 'the files of that process');
const plain = parseArguments(['--red=unit/b.ahk - x', '--process=unit/a.ahk,unit/b.ahk']);
assert.equal(plain.seed, undefined, 'a run without a seed keeps the order of the registry');
assert.equal(replayArguments(reds, PROCESSES)[0].length, 2, 'and none is asked for');
console.log('[OK] A test file that silences the keyboard under Wine shares its process with none.');
