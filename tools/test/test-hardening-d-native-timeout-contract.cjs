// tools/test/test-hardening-d-native-timeout-contract.cjs

/**
 * ==============================================================================
 * MODULE: Caller ↔ Native Timeout Contract (hardening-d-native-timeout-contract)
 * DESCRIPTION:
 * Every deadline a native worker caller arms must leave at least MARGIN_SEC
 * over the budget that worker gives itself for the same answer. The two sides
 * can live in different languages, so this test reads their actual owners
 * together.
 *
 * ROOT CAUSE ENCODED (incident of 2026-09-30):
 * The Karabiner lease worker answers every PING, PAUSE and RESUME within its
 * private command budget (kPrivateCommandAckTimeoutSeconds, then 1.75 s, in
 * RemapLeaseWorker.swift) or fences itself. Hammerspoon waited 2.0 s for that
 * answer: 0.25 s for the pipe and a main thread busy with its start-up builds.
 * dev.152 failed with "timeout waiting for PONG 1". The fix (f4c5c1d48) raised
 * the Lua deadline by hand; this test makes the rule a contract, for that pair
 * and for every other pair the two sides share.
 *
 * FEATURES & RATIONALE:
 * 1. Values are parsed from source, never copied: the Swift constants, the
 *    Lua constants, and which Lua constant arm_ack_timer uses for which ACK.
 * 2. The Swift side of a pair is derived from the code that spends it. The
 *    guardian registration budget counts the launchctl steps and waits in
 *    ensureLegacyRemapGuardianRegistered and in the ad hoc reset before it, so
 *    an added step raises the required Lua deadline without anyone updating a
 *    comment.
 * 3. A pair whose parse finds nothing fails: a renamed constant must not turn
 *    this contract into a silent pass.
 * 4. `--root <dir>` runs the contract against another checkout's copy (used to
 *    prove the test red on the pre-fix revision of an incident).
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const fs = require('fs');
const path = require('path');

const rootArg = process.argv.indexOf('--root');
const ROOT = rootArg > 0 ? path.resolve(process.argv[rootArg + 1]) : require('#paths').REPO_ROOT;
const MACOS = path.join(ROOT, repoPath('{ergoptia.macos}'));
const SWIFT_DIR = path.join(MACOS, 'launcher', 'Sources', 'ErgoptiPlus');

// The pipe, a main thread busy with its first builds and a timer that fires a
// little late all come out of this margin. 0.25 s was not enough (dev.152).
const MARGIN_SEC = 2.0;

const errors = [];
const passes = [];

function read(file) {
	return fs.readFileSync(file, 'utf8');
}

/** Removes Swift line and block comments so prose cannot satisfy a count. */
function stripSwiftComments(src) {
	return src.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/[^\n]*/g, '');
}

/** Removes Lua comments (block first, then line). */
function stripLuaComments(src) {
	return src.replace(/--\[(=*)\[[\s\S]*?\]\1\]/g, '').replace(/--[^\n]*/g, '');
}

/**
 * Returns the body of one Swift function, parameter list skipped by paren
 * depth so default closures in the signature cannot end it early.
 */
function swiftFuncBody(src, name) {
	const start = src.search(new RegExp(`\\bfunc\\s+${name}\\s*\\(`));
	if (start < 0) return null;
	let i = src.indexOf('(', start);
	let depth = 0;
	for (; i < src.length; i++) {
		if (src[i] === '(') depth++;
		else if (src[i] === ')') {
			depth--;
			if (depth === 0) break;
		}
	}
	const open = src.indexOf('{', i);
	depth = 0;
	for (let j = open; j < src.length; j++) {
		if (src[j] === '{') depth++;
		else if (src[j] === '}') {
			depth--;
			if (depth === 0) return src.slice(open + 1, j);
		}
	}
	return null;
}

/**
 * Evaluates a budget written as a sum of numeric literals and named constants
 * of the same source (4cea89e508 derives the lease budgets from their parts,
 * e.g. the CLI timeout plus its settlement margin). Any other operator fails:
 * the contract must not guess at an expression it cannot read.
 * @param {string} expression Right-hand side, comments already stripped.
 * @param {(name: string) => number} resolve Reads one named constant.
 * @returns {number} The sum, or NaN when a term cannot be read.
 */
function sumOfTerms(expression, resolve) {
	const terms = expression.split('+').map((term) => term.trim());
	let total = 0;
	for (const term of terms) {
		if (/^[\d_]+(\.[\d_]+)?$/.test(term)) total += Number(term.replace(/_/g, ''));
		else if (/^[A-Za-z_]\w*$/.test(term)) total += resolve(term);
		else return NaN;
	}
	return total;
}

/**
 * Reads one Swift `let kName[: TimeInterval] = <sum>` from a source. A literal
 * must be typed TimeInterval; a sum of other constants inherits their type.
 */
function swiftSeconds(src, name, file, seen = new Set()) {
	const m = src.match(new RegExp(`\\blet\\s+${name}\\s*(:\\s*TimeInterval\\s*)?=\\s*([^\\n]+)`));
	const resolve = (term) => {
		if (seen.has(term)) return NaN;
		return swiftSeconds(src, term, file, new Set([...seen, name]));
	};
	const value = m ? sumOfTerms(m[2], resolve) : NaN;
	const typed = m && (m[1] !== undefined || !/^\s*[\d_.]+\s*$/.test(m[2]));
	if (!typed || !Number.isFinite(value)) {
		if (seen.size === 0)
			errors.push(`${file}: ${name} is not declared as a TimeInterval literal or sum any more`);
		return NaN;
	}
	return value;
}

/** Reads one Lua `local NAME = <sum>` (continuation lines start with +). */
function luaSeconds(src, name, file, seen = new Set()) {
	const m = src.match(new RegExp(`^local\\s+${name}\\s*=\\s*([^\\n]+(?:\\n\\s*\\+[^\\n]*)*)`, 'm'));
	const resolve = (term) => {
		if (seen.has(term)) return NaN;
		return luaSeconds(src, term, file, new Set([...seen, name]));
	};
	const value = m ? sumOfTerms(m[1], resolve) : NaN;
	if (!Number.isFinite(value)) {
		if (seen.size === 0)
			errors.push(`${file}: ${name} is not declared as a numeric local or sum any more`);
		return NaN;
	}
	return value;
}

/** Counts non-overlapping literal occurrences. */
function count(haystack, needle) {
	return haystack.split(needle).length - 1;
}

function requirePair(label, luaName, luaValue, swiftLabel, swiftBudget, caller = 'Lua') {
	if (!Number.isFinite(luaValue) || !Number.isFinite(swiftBudget)) {
		errors.push(`${label}: one side of the pair could not be read (see above)`);
		return;
	}
	const margin = luaValue - swiftBudget;
	const line =
		`${label}: ${caller} ${luaName} = ${luaValue} s, native ${swiftLabel} = ` +
		`${swiftBudget.toFixed(2)} s, margin ${margin.toFixed(2)} s`;
	if (margin + 1e-9 < MARGIN_SEC) {
		errors.push(
			`${line} — needs at least ${MARGIN_SEC} s: a deadline this close to the ` +
				'worker budget fails a healthy worker whenever the pipe or the main thread is slow'
		);
	} else {
		passes.push(line);
	}
}

const WORKER_FILE = 'RemapLeaseWorker.swift';
const GUARDIAN_FILE = 'RemapLeaseGuardian.swift';
const LEASE_LUA = 'keyboard/adapters/karabiner/lease_controller.lua';
const REMAP_LUA = 'keyboard/engine/init.lua';

const worker = stripSwiftComments(read(path.join(SWIFT_DIR, WORKER_FILE)));
const guardian = stripSwiftComments(read(path.join(SWIFT_DIR, GUARDIAN_FILE)));
const leaseLua = stripLuaComments(read(path.join(MACOS, LEASE_LUA)));
const remapLua = stripLuaComments(read(path.join(MACOS, REMAP_LUA)));

// ── 1. The lease worker's private command and fence budgets ────────────────

const commandBudget = swiftSeconds(worker, 'kPrivateCommandAckTimeoutSeconds', WORKER_FILE);
const fenceBudget = swiftSeconds(worker, 'kPrivateFenceAckTimeoutSeconds', WORKER_FILE);
const cliBudget = swiftSeconds(worker, 'kCLITimeoutSeconds', WORKER_FILE);

// The budget each private command gets is chosen in one place: STOP spends the
// fence budget, every other command the command budget. A third branch would
// be a budget this test does not know.
{
	const arm = swiftFuncBody(worker, 'arm');
	if (!arm || !/command\s*==\s*\.stop/.test(arm)) {
		errors.push(`${WORKER_FILE}: LeasePrivateCommandDeadline.arm no longer singles out .stop`);
	} else if (
		count(arm, 'kPrivateFenceAckTimeoutSeconds') !== 1 ||
		count(arm, 'kPrivateCommandAckTimeoutSeconds') !== 1
	) {
		errors.push(
			`${WORKER_FILE}: LeasePrivateCommandDeadline.arm must choose between exactly the ` +
				'fence and the command budget'
		);
	}
}
// The worker's own CLI child must fit inside the command budget it answers in.
if (Number.isFinite(cliBudget) && Number.isFinite(commandBudget) && !(cliBudget < commandBudget)) {
	errors.push(
		`${WORKER_FILE}: kCLITimeoutSeconds (${cliBudget}) must stay below ` +
			`kPrivateCommandAckTimeoutSeconds (${commandBudget}): the CLI write is spent inside it`
	);
}

// ── 2. Which Lua deadline waits for which acknowledgement ──────────────────

const readyLua = luaSeconds(leaseLua, 'READY_ACK_TIMEOUT_SEC', LEASE_LUA);
const commandLua = luaSeconds(leaseLua, 'COMMAND_ACK_TIMEOUT_SEC', LEASE_LUA);
const stopLua = luaSeconds(leaseLua, 'STOP_ACK_TIMEOUT_SEC', LEASE_LUA);
{
	// A forward-declared local (`local arm_ack_timer`, then `arm_ack_timer =
	// function(`) is the same function: it and the output-turn probe call each other.
	const armStart = leaseLua.search(
		/local function arm_ack_timer\s*\(|^arm_ack_timer\s*=\s*function\s*\(/m
	);
	const armBody = armStart < 0 ? '' : leaseLua.slice(armStart, armStart + 1200);
	const wants = [
		['local timeout = COMMAND_ACK_TIMEOUT_SEC', 'PONG, PAUSED and RESUMED wait COMMAND_ACK'],
		['if expected == "READY" then timeout = READY_ACK_TIMEOUT_SEC end', 'READY waits READY_ACK'],
		['if expected == "STOPPED" then timeout = STOP_ACK_TIMEOUT_SEC end', 'STOPPED waits STOP_ACK']
	];
	if (armBody === '') errors.push(`${LEASE_LUA}: arm_ack_timer was not found`);
	for (const [needle, why] of wants) {
		if (armBody !== '' && !armBody.includes(needle)) {
			errors.push(`${LEASE_LUA}: arm_ack_timer no longer reads "${needle}" (${why})`);
		}
	}
}

requirePair(
	'lease ACTIVATE → READY',
	'READY_ACK_TIMEOUT_SEC',
	readyLua,
	'kPrivateCommandAckTimeoutSeconds',
	commandBudget
);
requirePair(
	'lease PING/PAUSE/RESUME → PONG/PAUSED/RESUMED',
	'COMMAND_ACK_TIMEOUT_SEC',
	commandLua,
	'kPrivateCommandAckTimeoutSeconds',
	commandBudget
);
requirePair(
	'lease STOP → STOPPED',
	'STOP_ACK_TIMEOUT_SEC',
	stopLua,
	'kPrivateFenceAckTimeoutSeconds',
	fenceBudget
);

// ── 3. The guardian registration role ──────────────────────────────────────
// Its worst case is every launchctl step running into its timeout plus the
// SIGTERM grace, and every health wait running out. The counts come from the
// function that spends them.

const launchctlTimeout = swiftSeconds(guardian, 'kLegacyLaunchctlTimeoutSeconds', GUARDIAN_FILE);
{
	const legacy = swiftFuncBody(guardian, 'ensureLegacyRemapGuardianRegistered');
	const runnerClass = guardian.indexOf('final class PosixGuardianLaunchctlRunner');
	const runnerSource = runnerClass < 0 ? null : guardian.slice(runnerClass);
	const runBody = runnerSource && swiftFuncBody(runnerSource, 'run');
	// The Boolean registration port now delegates to the exact exit-status
	// owner shared with unregistration. Only that complete delegation may
	// redirect the budget scan; extra work in the wrapper must be accounted for.
	const delegatesExitStatus =
		runBody && /^\s*return\s+exitStatus\(arguments:\s*arguments\)\s*==\s*0\s*$/.test(runBody);
	const runner = delegatesExitStatus ? swiftFuncBody(runnerSource, 'exitStatus') : runBody;
	const healthWait = swiftFuncBody(guardian, 'waitForLegacyGuardianHealth');
	const graceMatch = runner && runner.match(/terminationDeadline\s*=[^\n]*\+\s*([\d.]+)/);
	if (!legacy || !runner || !healthWait || !graceMatch) {
		errors.push(
			`${GUARDIAN_FILE}: the legacy registration path (ensureLegacyRemapGuardianRegistered, ` +
				'the launchctl runner and waitForLegacyGuardianHealth) could not be read'
		);
	} else if (!healthWait.includes('kLegacyLaunchctlTimeoutSeconds')) {
		errors.push(
			`${GUARDIAN_FILE}: waitForLegacyGuardianHealth no longer waits kLegacyLaunchctlTimeoutSeconds`
		);
	} else {
		const steps = count(legacy, 'runner.run(arguments:');
		const healthWaits = count(legacy, 'guardianHealth(paths)');
		const grace = Number(graceMatch[1]);
		if (steps < 3 || healthWaits < 1) {
			errors.push(
				`${GUARDIAN_FILE}: found ${steps} launchctl step(s) and ${healthWaits} health wait(s) in ` +
					'ensureLegacyRemapGuardianRegistered — the count no longer reads the registration'
			);
		}
		// An ad hoc build runs the legacy agent only (field run 2026-10-31): it
		// may remove an earlier build's record and proves that job exited before
		// the legacy registration. The modern path's own health wait precedes
		// the legacy fallback the count above reads; the two paths are
		// exclusive, so counting both bounds either.
		const outcome = swiftFuncBody(guardian, 'remapGuardianRegistrationOutcome');
		const adhoc = swiftFuncBody(guardian, 'resolveAdhocRemapGuardianRegistration');
		const exited = swiftFuncBody(guardian, 'remapGuardianJobHasExited');
		const exitWait = swiftFuncBody(guardian, 'waitForRemapGuardianUnregistrationObservation');
		let resetSteps = NaN;
		let resetWaits = NaN;
		if (!outcome || !adhoc || !exited || !exitWait) {
			errors.push(
				`${GUARDIAN_FILE}: the ad hoc registration (remapGuardianRegistrationOutcome, ` +
					'resolveAdhocRemapGuardianRegistration, remapGuardianJobHasExited) could not be read'
			);
		} else if (
			!outcome.includes('resolveAdhocRemapGuardianRegistration(') ||
			!outcome.includes('remapGuardianJobHasExited(paths)') ||
			!outcome.includes('waitForLegacyGuardianHealth(') ||
			count(adhoc, 'guardianHasExited()') !== 1 ||
			/(?<!un)register\(\)/.test(adhoc)
		) {
			errors.push(
				`${GUARDIAN_FILE}: remapGuardianRegistrationOutcome no longer spends the ad hoc exit ` +
					'proof and health wait this budget counts'
			);
		} else {
			const timeoutDefault = guardian.match(
				/func waitForRemapGuardianUnregistrationObservation\([\s\S]*?timeout:\s*TimeInterval\s*=\s*(\w+)/
			);
			if (!timeoutDefault || timeoutDefault[1] !== 'kLegacyLaunchctlTimeoutSeconds') {
				errors.push(
					`${GUARDIAN_FILE}: waitForRemapGuardianUnregistrationObservation no longer waits ` +
						'kLegacyLaunchctlTimeoutSeconds by default'
				);
			}
			resetSteps = count(exited, 'exitStatus(arguments:');
			resetWaits = count(exited, 'waitForRemapGuardianUnregistrationObservation(') + 1;
			if (resetSteps < 1 || resetWaits < 2) {
				errors.push(
					`${GUARDIAN_FILE}: found ${resetSteps} exit-proof launchctl step(s) and ${resetWaits} ` +
						'wait(s) — the count no longer reads the ad hoc registration'
				);
			}
		}
		const budget =
			(steps + resetSteps) * (launchctlTimeout + grace) +
			(healthWaits + resetWaits) * launchctlTimeout;
		requirePair(
			`guardian registration (${steps} + ${resetSteps} launchctl steps + ` +
				`${healthWaits} + ${resetWaits} waits)`,
			'LEASE_GUARDIAN_REGISTRATION_TIMEOUT_SEC',
			luaSeconds(remapLua, 'LEASE_GUARDIAN_REGISTRATION_TIMEOUT_SEC', REMAP_LUA),
			'worst-case registration',
			budget
		);
	}
}

// The status role only observes: it may not wait for health, or the 2 s probe
// would fail every healthy but slow answer.
{
	const observe = swiftFuncBody(guardian, 'observeRemapGuardianRegistrationStatus');
	const modern = swiftFuncBody(guardian, 'observeModernRemapGuardianRegistration');
	if (!observe || !modern) {
		errors.push(`${GUARDIAN_FILE}: the guardian status observation path could not be read`);
	} else {
		const waits = count(observe + modern, 'waitForLegacyGuardianHealth');
		requirePair(
			'guardian status probe',
			'LEASE_GUARDIAN_PROBE_TIMEOUT_SEC',
			luaSeconds(remapLua, 'LEASE_GUARDIAN_PROBE_TIMEOUT_SEC', REMAP_LUA),
			`${waits} health wait(s)`,
			waits * launchctlTimeout
		);
	}
}

// ── 4. The heartbeat the worker is told to expect ──────────────────────────
// The inner fences itself after heartbeatSeconds + kPrivateCommandAckTimeoutSeconds
// of silence, and heartbeatSeconds is whatever Lua passes. Lua must pass its
// own cadence, or the worker would wait for a heartbeat that comes later.
{
	const heartbeat = luaSeconds(leaseLua, 'HEARTBEAT_INTERVAL_SEC', LEASE_LUA);
	if (!/TimerScheduler\.every,\s*HEARTBEAT_INTERVAL_SEC/.test(leaseLua)) {
		errors.push(`${LEASE_LUA}: the heartbeat timer no longer ticks every HEARTBEAT_INTERVAL_SEC`);
	}
	if (!/tostring\(HEARTBEAT_INTERVAL_SEC\),?\s*\}/.test(leaseLua)) {
		errors.push(
			`${LEASE_LUA}: the worker spawn no longer passes HEARTBEAT_INTERVAL_SEC as its heartbeat`
		);
	}
	// Since 4cea89e508 the slack is the command budget plus a host-stall
	// allowance, injected with kLeaseInnerSilenceSlackSeconds as its default.
	const slackDeclaration = worker.match(/\blet\s+kLeaseInnerSilenceSlackSeconds\s*=\s*([^\n]+)/);
	const slack = swiftSeconds(worker, 'kLeaseInnerSilenceSlackSeconds', WORKER_FILE);
	if (
		!/timeout:\s*identity\.heartbeatSeconds\s*\+\s*outerSilenceSlack\b/.test(worker) ||
		!/outerSilenceSlack:\s*TimeInterval\s*=\s*kLeaseInnerSilenceSlackSeconds\b/.test(worker) ||
		!slackDeclaration ||
		!slackDeclaration[1]
			.split('+')
			.some((term) => term.trim() === 'kPrivateCommandAckTimeoutSeconds')
	) {
		errors.push(
			`${WORKER_FILE}: the inner's silence deadline is no longer heartbeat + command budget`
		);
	} else if (Number.isFinite(heartbeat) && Number.isFinite(slack)) {
		passes.push(
			`lease heartbeat: Lua ticks every ${heartbeat} s, the inner fences after ` +
				`${(heartbeat + slack).toFixed(2)} s of silence`
		);
	}
}

for (const line of passes) console.log(`  PASS  ${line}`);
if (errors.length > 0) {
	for (const e of errors) console.error(`  FAIL  ${e}`);
	console.error(
		`\n[hardening-d-native-timeout-contract] ${errors.length} caller ↔ native timeout pair(s) ` +
			'break the contract.'
	);
	process.exit(1);
}
if (passes.length < 6) {
	console.error('[hardening-d-native-timeout-contract] fewer than 6 pairs were checked.');
	process.exit(1);
}
console.log(`[hardening-d-native-timeout-contract] ${passes.length} pair(s) keep ${MARGIN_SEC} s.`);
