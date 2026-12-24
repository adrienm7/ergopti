// tools/test/test-linux-session-bench.cjs

/**
 * ==============================================================================
 * MODULE: Linux Session Bench Phases
 * DESCRIPTION:
 * The latency budgets run only in a Linux container on CI, so a phase that
 * spoils another one's figures is found there first: on 2026-12-24 the pasted
 * expansions, about 55 ms each, ran on the daemon whose character callback is
 * judged as plain keys, and a mean of 0.45 ms read as 2.46 ms. The real phase
 * code runs here over a recorded session:
 * 1. no pasted expansion reaches the daemon whose spans are judged;
 * 2. a paste that holds the keyboard for the old fixed delay, or lets a key
 *    land before its text, is over budget.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const repoPaths = require('../lib/repo-paths.cjs');

const BENCH = path.resolve(__dirname, '../bench');

const PROGRAM = String.raw`
import importlib.util, json, pathlib, sys, types
driver, bench_folder = map(pathlib.Path, sys.argv[1:])
# The container session needs a desktop; the phases only read its driver folder.
sys.modules["container_session"] = types.SimpleNamespace(
    DRIVER=driver, Session=object, EVENT=None)
sys.path.insert(0, str(bench_folder))
import linux_full_catalogue as phase
spec = importlib.util.spec_from_file_location("bench", bench_folder / "linux-session-bench.py")
bench = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bench)

log, daemon = [], [0]
def boot(session, every_trigger=False):
    daemon[0] += 1
    return 1.0
def record(name, answer):
    def body(*_args):
        log.append([daemon[0], name])
        return answer
    return body
bench.start_daemon = boot
bench.stop_daemon = lambda session: None
bench.daemon_spans = record("spans", {"hotstring.expand": {"n": 10}})
phase.time = types.SimpleNamespace(sleep=lambda seconds: None)
phase.enable_every_category = lambda session: None
phase._type = record("type", ([1.0], [1.0]))
phase._expand = record("expand", ([1.0], [1.0]))
phase._roll = record("roll", [1.0])
phase._idle = record("idle", {"wakes_per_s": 1})
phase._paste = record("paste", {"next_key_held_ms": {"median": 50}, "words_in_order": 10, "words_typed": 10})
session = types.SimpleNamespace(tap=lambda *a, **k: None, log_text=lambda: "")
report = phase.run(session, bench, 80)

def verdicts(pasted):
    rows = bench.budget_rows({"full_catalogue": {"pasted_expansion": pasted}})
    return {what: value is not None and value <= budget
        for what, value, budget, _ in rows if what.startswith("pasted expansion")}
print(json.dumps({"log": log, "report": report,
    "good": verdicts({"next_key_held_ms": {"median": 50}, "words_in_order": 10, "words_typed": 10}),
    "held": verdicts({"next_key_held_ms": {"median": 199}, "words_in_order": 10, "words_typed": 10}),
    "unordered": verdicts({"next_key_held_ms": {"median": 50}, "words_in_order": 9, "words_typed": 10}),
    "absent": verdicts({})}))
`;

const run = spawnSync('python3', ['-B', '-c', PROGRAM, repoPaths.abs('ergoptia.linux'), BENCH], {
	encoding: 'utf8'
});
assert.equal(run.status, 0, run.stderr);
const { log, report, good, held, unordered, absent } = JSON.parse(run.stdout);

const daemonOf = (name) => log.filter((row) => row[1] === name).map((row) => row[0]);
for (const name of ['spans', 'type', 'expand', 'roll', 'idle', 'paste'])
	assert.equal(daemonOf(name).length, 1, `${name} runs once`);
const [judged] = daemonOf('spans');
for (const name of ['type', 'expand', 'roll', 'idle'])
	assert.deepEqual(daemonOf(name), [judged], `${name} is judged by the first daemon's spans`);
assert.notEqual(daemonOf('paste')[0], judged, 'a pasted expansion spoils the judged spans');
assert.equal(report.prose_expansions, 0, 'only the phase’s own triggers expanded');

const HELD = 'pasted expansion: next key held (median)';
const ORDER = 'pasted expansion: words out of order';
assert.deepEqual(good, { [HELD]: true, [ORDER]: true });
assert.deepEqual(held, { [HELD]: false, [ORDER]: true });
assert.deepEqual(unordered, { [HELD]: true, [ORDER]: false });
assert.deepEqual(absent, { [HELD]: false, [ORDER]: false }, 'a missing phase is a failure');

console.log('[OK] Linux session bench phases: the pasted expansions have a daemon of their own.');
