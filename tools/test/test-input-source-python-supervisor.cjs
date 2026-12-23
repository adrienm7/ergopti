// tools/test/test-input-source-python-supervisor.cjs

/**
 * ==============================================================================
 * MODULE: macOS Input-Source Python Supervisor - Behavioral Guard
 * DESCRIPTION:
 * Executes the exact Python program passed by the Hammerspoon input-source
 * adapter under deterministic process, clock, and signal doubles.  This proves
 * that every nested child consumes one global deadline and that timeout or
 * parent termination kills and reaps the exact process group. The confirmation
 * delay validation and sleep expressions execute without loading Carbon.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..', '..');
const MODEL_TIMEOUT_MS = require('smol-toml').parse(
	fs.readFileSync(
		path.join(ROOT, 'apps/ergoptia/src/_shared/core/timing/data/constants.toml'),
		'utf8'
	)
).ui.input_source_operation_timeout_ms;
if (!Number.isSafeInteger(MODEL_TIMEOUT_MS) || MODEL_TIMEOUT_MS <= 0)
	throw new Error('The input-source model requires its positive native operation deadline.');
const INPUT_SOURCES = path.join(
	ROOT,
	'apps',
	'ergoptia',
	'src',
	'macos',
	'layouts',
	'engine',
	'input_sources.lua'
);
const PY_CANDIDATES = ['python3', 'python'];

let passed = 0;
let failed = 0;
const results = [];

function test(name, ok, detail = '') {
	passed += ok ? 1 : 0;
	failed += ok ? 0 : 1;
	results.push({ name, ok, detail });
}

function resolvePython() {
	for (const candidate of PY_CANDIDATES) {
		const probe = spawnSync(candidate, ['--version'], { encoding: 'utf8' });
		if (!probe.error && probe.status === 0) return candidate;
	}
	return null;
}

function extractSupervisor(source) {
	const match = source.match(/^local ENABLED_LIST_SCRIPT = \[\[([\s\S]*?)\n\]\]$/m);
	if (!match) throw new Error('input-source Python supervisor block not found');
	return match[1];
}

/** Executes the real confirmation preamble and sleep expressions, without loading Carbon. */
function confirmTiming(python, program, delay) {
	const harness = `
import ast, json, sys, types
source = ${JSON.stringify(program)}
value = json.loads(sys.argv[1])
tree = ast.parse(source)
prefix = []
for node in tree.body:
    if isinstance(node, ast.Assign) and any(isinstance(target, ast.Name) and target.id == "UTF8" for target in node.targets):
        break
    prefix.append(node)
else:
    raise AssertionError("confirmation preamble boundary missing")
assert not any(isinstance(node, ast.Attribute) and node.attr == "CDLL" for statement in prefix for node in ast.walk(statement))
sleeps = sorted((node for node in ast.walk(tree) if isinstance(node, ast.Call)
    and isinstance(node.func, ast.Attribute) and isinstance(node.func.value, ast.Name)
    and node.func.value.id == "time" and node.func.attr == "sleep"), key=lambda node: node.lineno)
assert len(sleeps) == 2, "both native selection edges must settle"
sys.argv = ["-c", "fixture-layout", "", "refresh"] + ([] if value is None else [value])
namespace = {}
try:
    exec(compile(ast.Module(body=prefix, type_ignores=[]), "actual-confirm-preamble", "exec"), namespace)
except ValueError as error:
    print(json.dumps({"accepted": False, "error": str(error)}))
else:
    observed = []
    namespace["time"] = types.SimpleNamespace(sleep=observed.append)
    for call in sleeps:
        eval(compile(ast.Expression(body=call), "actual-confirm-sleep", "eval"), namespace)
    print(json.dumps({"accepted": True, "sleeps": observed}))
`;
	const run = spawnSync(python, ['-c', harness, JSON.stringify(delay)], {
		cwd: ROOT,
		encoding: 'utf8'
	});
	if (run.error || run.status !== 0)
		throw new Error(
			`confirmation timing harness failed: ${run.status}\n${run.stdout}${run.stderr}`
		);
	return JSON.parse(run.stdout.trim());
}

function buildHarness(supervisor) {
	return `
import builtins, json, os, plistlib, signal, subprocess, sys, time

MODE = sys.argv[1]
KEYLAYOUT_PATH = sys.argv[2]
SUPERVISOR = ${JSON.stringify(supervisor)}
EVENTS = []
HANDLERS = {}
BLOCKED = False
PENDING_TERM = False
REAL_PRINT = builtins.print

clock_values = {
    "budget": [100.0, 101.0, 104.0],
    "timeout": [100.0, 101.0],
    "race": [100.0, 101.0],
}[MODE]
clock_iter = iter(clock_values)
time.monotonic = lambda: next(clock_iter)
plistlib.loads = lambda _raw: {"AppleEnabledInputSources": []}
plistlib.dumps = lambda _value, fmt=None: b"plist"
os.getuid = lambda: 501

if not hasattr(signal, "SIG_BLOCK"):
    signal.SIG_BLOCK = 0
if not hasattr(signal, "SIG_SETMASK"):
    signal.SIG_SETMASK = 2
if not hasattr(signal, "SIGKILL"):
    signal.SIGKILL = 9

def fake_signal(sig, handler):
    HANDLERS[sig] = handler

def deliver_or_queue_term():
    global PENDING_TERM
    if BLOCKED:
        PENDING_TERM = True
    else:
        HANDLERS[signal.SIGTERM](signal.SIGTERM, None)

def fake_pthread_sigmask(how, mask):
    global BLOCKED, PENDING_TERM
    previous = {signal.SIGTERM} if BLOCKED else set()
    if how == signal.SIG_BLOCK:
        BLOCKED = signal.SIGTERM in mask
    elif how == signal.SIG_SETMASK:
        BLOCKED = signal.SIGTERM in mask
        if not BLOCKED and PENDING_TERM:
            PENDING_TERM = False
            HANDLERS[signal.SIGTERM](signal.SIGTERM, None)
    return previous

signal.signal = fake_signal
signal.pthread_sigmask = fake_pthread_sigmask

def fake_killpg(pid, sig):
    EVENTS.append(["killpg", pid, sig])

os.killpg = fake_killpg

class FakePopen:
    created = 0

    def __init__(self, args, stdout=None, stderr=None, start_new_session=False):
        FakePopen.created += 1
        self.index = FakePopen.created
        self.pid = 1000 + self.index
        self.returncode = None
        EVENTS.append(["spawn", self.index, bool(start_new_session), list(args)])
        if args[:2] == ["/usr/bin/defaults", "import"]:
            with builtins.open(args[3], "rb") as imported:
                EVENTS.append(["import_payload", imported.read().decode("ascii")])
        if MODE == "race" and self.index == 1:
            deliver_or_queue_term()

    def poll(self):
        return self.returncode

    def communicate(self, timeout=None):
        EVENTS.append(["communicate", self.index, timeout])
        if MODE == "timeout" and self.index == 1:
            raise subprocess.TimeoutExpired(["defaults"], timeout)
        self.returncode = 0
        return (b"plist" if self.index == 1 else b"", b"")

    def wait(self, timeout=None):
        EVENTS.append(["wait", self.pid, timeout])
        self.returncode = -9
        return self.returncode

subprocess.Popen = FakePopen
builtins.print = lambda *args, **_kwargs: EVENTS.append(
    ["print", " ".join(str(item) for item in args)])
sys.argv = ["input-source-supervisor", "enable", KEYLAYOUT_PATH, "9"]

exit_code = 0
try:
    exec(compile(SUPERVISOR, "input-source-supervisor", "exec"), {})
except SystemExit as exc:
    exit_code = exc.code if isinstance(exc.code, int) else 1
except BaseException as exc:
    exit_code = 250
    EVENTS.append(["exception", type(exc).__name__, str(exc)])
finally:
    REAL_PRINT(json.dumps({"exit": exit_code, "events": EVENTS}))
`;
}

function runMode(python, supervisor, fixtureDir, mode) {
	const harnessPath = path.join(fixtureDir, `harness-${mode}.py`);
	fs.writeFileSync(harnessPath, buildHarness(supervisor), 'utf8');
	const run = spawnSync(python, [harnessPath, mode, path.join(fixtureDir, 'Ergopti.keylayout')], {
		cwd: ROOT,
		encoding: 'utf8',
		timeout: MODEL_TIMEOUT_MS,
		killSignal: 'SIGKILL'
	});
	if (run.error || run.status !== 0) {
		throw new Error(`harness ${mode} failed: status=${run.status}\n${run.stdout}${run.stderr}`);
	}
	return JSON.parse(run.stdout.trim());
}

function eventsOf(payload, kind) {
	return payload.events.filter((event) => event[0] === kind);
}

function replaceExactly(source, before, after) {
	const first = source.indexOf(before);
	if (first === -1 || source.indexOf(before, first + before.length) !== -1) {
		throw new Error(`mutation anchor must occur exactly once: ${before}`);
	}
	return source.slice(0, first) + after + source.slice(first + before.length);
}

// The editor runs exactly two children, `defaults export` then `defaults import`:
// since 0682a6cb4f it ends on its own write and restarts no agent (launchctl
// answered 113 on every successful write), so the budget is spent twice.
function budgetContract(payload) {
	const timeouts = eventsOf(payload, 'communicate').map((event) => event[2]);
	return payload.exit === 0 && JSON.stringify(timeouts) === JSON.stringify([8, 5]);
}

function processGroupContract(payload) {
	const children = eventsOf(payload, 'spawn');
	return children.length === 2 && children.every((event) => event[2] === true);
}

function commandContract(payload) {
	const children = eventsOf(payload, 'spawn');
	if (payload.exit !== 0 || children.length !== 2) return false;
	const read = children[0][3],
		write = children[1][3];
	return (
		Array.isArray(read) &&
		JSON.stringify(read) ===
			JSON.stringify(['/usr/bin/defaults', 'export', 'com.apple.HIToolbox', '-']) &&
		Array.isArray(write) &&
		write.length === 4 &&
		JSON.stringify(write.slice(0, 3)) ===
			JSON.stringify(['/usr/bin/defaults', 'import', 'com.apple.HIToolbox']) &&
		typeof write[3] === 'string' &&
		write[3].endsWith('.plist') &&
		JSON.stringify(eventsOf(payload, 'import_payload').map((event) => event[1])) ===
			JSON.stringify(['plist'])
	);
}

function timeoutKillContract(payload) {
	return payload.exit === 1 && eventsOf(payload, 'killpg').some((event) => event[1] === 1001);
}

function timeoutWaitContract(payload) {
	return eventsOf(payload, 'wait').some((event) => event[1] === 1001 && event[2] === 1);
}

function signalRaceContract(payload) {
	return (
		payload.exit === 124 &&
		eventsOf(payload, 'killpg').some((event) => event[1] === 1001) &&
		eventsOf(payload, 'wait').some((event) => event[1] === 1001)
	);
}

function report() {
	console.log('TAP version 14');
	console.log(`1..${results.length}`);
	results.forEach((result, index) => {
		console.log(`${result.ok ? 'ok' : 'not ok'} ${index + 1} - ${result.name}`);
		if (!result.ok && result.detail) console.log(`  # ${result.detail}`);
	});
	console.log(`# passed: ${passed}/${results.length}`);
	if (failed > 0) process.exit(1);
}

const python = resolvePython();
if (!python) {
	console.error('No usable Python interpreter found (tried python3, python).');
	process.exit(1);
}

const source = fs.readFileSync(INPUT_SOURCES, 'utf8');
const supervisor = extractSupervisor(source);
const confirm = source.match(/^local CONFIRM_SOURCE_SCRIPT = \[\[([\s\S]*?)\n\]\]$/m);
if (!confirm) throw new Error('input-source confirmation program not found');
for (const delay of ['0.137', '0.291']) {
	const observed = confirmTiming(python, confirm[1], delay);
	test(
		`both fresh-process settle calls consume their explicit ${delay} second argument`,
		observed.accepted === true &&
			observed.sleeps.length === 2 &&
			observed.sleeps.every((value) => value === Number(delay)),
		JSON.stringify(observed)
	);
}
for (const delay of [null, 'not-a-delay', 'nan', 'inf', '-inf', '0', '-1']) {
	const observed = confirmTiming(python, confirm[1], delay);
	test(
		`confirmation refuses invalid settle argument ${String(delay)}`,
		observed.accepted === false && typeof observed.error === 'string' && observed.error.length > 0,
		JSON.stringify(observed)
	);
}
const fixtureDir = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-input-source-'));

try {
	fs.writeFileSync(
		path.join(fixtureDir, 'Ergopti.keylayout'),
		'<keyboard id="42" name="Ergopti"></keyboard>\n',
		'utf8'
	);

	const confirm = source.match(/^local CONFIRM_SOURCE_SCRIPT = \[\[([\s\S]*?)\n\]\]$/m);
	if (!confirm) throw new Error('input-source confirmation program not found');
	const refreshDelayProbe = spawnSync(
		python,
		[
			'-c',
			`
import ast, json, sys, types
program = ast.parse(sys.stdin.read())
sleeps = [node for node in ast.walk(program) if isinstance(node, ast.Call)
    and isinstance(node.func, ast.Attribute) and isinstance(node.func.value, ast.Name)
    and node.func.value.id == "time" and node.func.attr == "sleep"]
assert len(sleeps) == 2, "Both actual selection legs must settle"
observed = []
namespace = {"time": types.SimpleNamespace(sleep=observed.append),
    "sys": types.SimpleNamespace(argv=["confirm", "layout", "", "refresh", "0.417"]), "float": float}
assignments = {}
for node in program.body:
    if isinstance(node, ast.Assign):
        for target in node.targets:
            if isinstance(target, ast.Name): assignments.setdefault(target.id, []).append(node)
loading = set()
def execute(node):
    for child in ast.walk(node):
        if isinstance(child, ast.Name) and isinstance(child.ctx, ast.Load) and child.id not in namespace:
            assert child.id not in loading, "Cyclic delay dependency"
            declarations = assignments.get(child.id, [])
            assert len(declarations) == 1, "The delay must have one admitted definition"
            loading.add(child.id)
            execute(declarations[0])
            loading.remove(child.id)
    unit = ast.Module(body=[node], type_ignores=[])
    exec(compile(ast.fix_missing_locations(unit), "actual-refresh-delay", "exec"), namespace)
for call in sleeps: execute(ast.Expr(value=call))
print(json.dumps(observed))
`
		],
		{ input: confirm[1], encoding: 'utf8' }
	);
	test(
		'both actual confirmation sleeps consume the admitted delay',
		!refreshDelayProbe.error &&
			refreshDelayProbe.status === 0 &&
			JSON.stringify(JSON.parse(refreshDelayProbe.stdout || 'null')) ===
				JSON.stringify([0.417, 0.417]),
		JSON.stringify({
			status: refreshDelayProbe.status,
			stdout: refreshDelayProbe.stdout,
			stderr: refreshDelayProbe.stderr
		})
	);

	const budget = runMode(python, supervisor, fixtureDir, 'budget');
	test(
		'all nested children consume the one decreasing monotonic budget',
		budgetContract(budget),
		JSON.stringify(budget)
	);
	test(
		'every nested child starts in its own process group',
		processGroupContract(budget),
		JSON.stringify(budget)
	);

	test(
		'the editor exports and imports the intended preferences and its actual staged payload',
		commandContract(budget),
		JSON.stringify(budget)
	);
	const importCommand = '    run_child([DEFAULTS, "import", DOMAIN, tmp])';
	test(
		'mutation guard rejects a missing preference import',
		!commandContract(
			runMode(
				python,
				replaceExactly(
					supervisor,
					importCommand,
					'    pass  # mutation: drops the preference import'
				),
				fixtureDir,
				'budget'
			)
		)
	);
	test(
		'mutation guard rejects an extra preference child',
		!commandContract(
			runMode(
				python,
				replaceExactly(supervisor, importCommand, importCommand + '\n' + importCommand),
				fixtureDir,
				'budget'
			)
		)
	);
	test(
		'mutation guard rejects a foreign preference export target',
		!commandContract(
			runMode(
				python,
				replaceExactly(
					supervisor,
					'run_child([DEFAULTS, "export", DOMAIN, "-"], capture_stdout=True)',
					'run_child([DEFAULTS, "export", "foreign.domain", "-"], capture_stdout=True)'
				),
				fixtureDir,
				'budget'
			)
		)
	);
	test(
		'mutation guard rejects an undetached nested child',
		!processGroupContract(
			runMode(
				python,
				replaceExactly(supervisor, 'start_new_session=True)', 'start_new_session=False)'),
				fixtureDir,
				'budget'
			)
		)
	);

	const timeout = runMode(python, supervisor, fixtureDir, 'timeout');
	test(
		'a nested timeout kills the exact process group',
		timeoutKillContract(timeout),
		JSON.stringify(timeout)
	);
	test(
		'a nested timeout waits for the exact killed child',
		timeoutWaitContract(timeout),
		JSON.stringify(timeout)
	);

	const race = runMode(python, supervisor, fixtureDir, 'race');
	test(
		'SIGTERM during spawn cannot escape before child ownership publishes',
		signalRaceContract(race),
		JSON.stringify(race)
	);

	const resetBudget = replaceExactly(
		supervisor,
		'    remaining = DEADLINE - time.monotonic()',
		'    remaining = CHILD_TIMEOUT  # mutation: resets the global budget'
	);
	test(
		'mutation guard rejects a per-child budget reset',
		!budgetContract(runMode(python, resetBudget, fixtureDir, 'budget'))
	);

	const communicateBudget = replaceExactly(
		supervisor,
		'        stdout, _stderr = child.communicate(timeout=remaining)',
		'        stdout, _stderr = child.communicate(timeout=CHILD_TIMEOUT)'
	);
	test(
		'mutation guard rejects a non-decreasing communicate timeout',
		!budgetContract(runMode(python, communicateBudget, fixtureDir, 'budget'))
	);

	const noKill = replaceExactly(
		supervisor,
		'        os.killpg(child.pid, signal.SIGKILL)',
		'        pass  # mutation: child process group survives'
	);
	test(
		'mutation guard rejects missing process-group kill',
		!timeoutKillContract(runMode(python, noKill, fixtureDir, 'timeout'))
	);

	const noWait = replaceExactly(
		supervisor,
		'        child.wait(timeout=1)',
		'        pass  # mutation: exact child is never reaped'
	);
	test(
		'mutation guard rejects missing exact-child wait',
		!timeoutWaitContract(runMode(python, noWait, fixtureDir, 'timeout'))
	);

	const maskedSpawn = `    previous_mask = signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGTERM})
    try:
        child = subprocess.Popen(
            args, stdout=stdout_target, stderr=subprocess.DEVNULL,
            start_new_session=True)
        ACTIVE_CHILD = child
    finally:
        signal.pthread_sigmask(signal.SIG_SETMASK, previous_mask)`;
	const unmaskedSpawn = `    child = subprocess.Popen(
        args, stdout=stdout_target, stderr=subprocess.DEVNULL,
        start_new_session=True)
    ACTIVE_CHILD = child`;
	const raceWindow = replaceExactly(supervisor, maskedSpawn, unmaskedSpawn);
	test(
		'mutation guard rejects the SIGTERM ownership publication window',
		!signalRaceContract(runMode(python, raceWindow, fixtureDir, 'race'))
	);
	const confirmMatch = source.match(/^local CONFIRM_SOURCE_SCRIPT = \[\[([\s\S]*?)\n\]\]$/m);
	if (!confirmMatch) throw new Error('input-source confirmation worker block not found');
	const confirmPath = path.join(fixtureDir, 'confirm-source.py');
	fs.writeFileSync(confirmPath, confirmMatch[1], 'utf8');
	const confirmModel = path.join(__dirname, 'fixtures', 'input-source-confirm-refresh.py');
	const runConfirmModel = (duration) => {
		const run = spawnSync(python, [confirmModel, confirmPath, ...duration], {
			cwd: ROOT,
			encoding: 'utf8',
			timeout: MODEL_TIMEOUT_MS,
			killSignal: 'SIGKILL'
		});
		if (run.error || run.status !== 0) throw new Error(`confirmation model failed: ${run.stderr}`);
		return JSON.parse(run.stdout);
	};
	for (const duration of ['0.3', '0.125', '0.875']) {
		const result = runConfirmModel([duration]);
		const effect = result.events.filter((event) => ['select', 'sleep'].includes(event[0]));
		test(
			`confirmation refresh receives both settle delays from its required argument: ${duration}`,
			result.error === null &&
				JSON.stringify(effect) ===
					JSON.stringify([
						['select', 'Other'],
						['sleep', Number(duration)],
						['select', 'Target'],
						['sleep', Number(duration)]
					]),
			JSON.stringify(result)
		);
	}
	for (const duration of [[], ['invalid'], ['0'], ['-0.1'], ['nan'], ['inf']]) {
		const result = runConfirmModel(duration);
		test(
			`confirmation refresh refuses an absent or invalid required duration: ${JSON.stringify(duration)}`,
			result.error !== null && result.events.length === 0,
			JSON.stringify(result)
		);
	}
} finally {
	fs.rmSync(fixtureDir, { recursive: true, force: true });
}

report();
