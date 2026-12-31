// tools/test/lib/gate-evidence.cjs

/**
 * ==============================================================================
 * MODULE: Gate Evidence
 * DESCRIPTION:
 * Remembers, for one exact commit, which units of verification passed, and for
 * one exact base commit, which were red or green there. A gate that has just
 * passed is then not run again by the pre-push hook, and a red the base shares
 * is recognised without checking the base out again.
 *
 * FEATURES & RATIONALE:
 * 1. A unit is the smallest thing a gate reports on its own: a JS check, a Lua
 *    test file, or a whole gate that has no parts. Only a unit that ran and
 *    passed is recorded; an excused or skipped one never is.
 * 2. The key of a pass is the commit under test, the commit origin/dev names
 *    (some checks read the history between them) and the host. It is read and
 *    written only when that commit is checked out with a clean tree.
 * 3. The literal ratchets and the format gate look at the changed files only,
 *    so a pass holds for a change whose files were all in the verified one.
 * 4. The host is its platform, runtime, user and every PATH folder with its
 *    modification time: installing or removing a tool starts afresh, so a base
 *    red for want of a tool never excuses a red once the tool is there. The
 *    folders Git and npm add around a hook or a script are left out: the
 *    pre-push hook once took the machine that had just passed for another one.
 * 5. Records older than MAX_AGE_MS are ignored: some checks read the date.
 * 6. A unit that passed on an earlier commit is kept when nothing changed since
 *    reaches it (carried-evidence.cjs).
 * 7. The store lives in the Git common directory, never in the tree.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { windowsTestName } = require('../../lib/drivers/driver-tests.cjs');
const { checksFromJournals } = require('./change-verdict.cjs');
const { isolatedGitEnv } = require('./isolated-git-env.cjs');

const STORE_NAME = 'ergopti-gate-evidence';
const SCHEMA_VERSION = 1;
const MAX_AGE_MS = 24 * 60 * 60 * 1000;
// Commits kept per checkout; the least recently written go first.
const MAX_RECORDS = 50;

/** Runs git in a checkout and returns its trimmed output. */
function git(cwd, args) {
	return execFileSync('git', args, {
		cwd,
		env: isolatedGitEnv(),
		encoding: 'utf8',
		maxBuffer: 1 << 26,
		stdio: ['ignore', 'pipe', 'pipe'],
		windowsHide: true
	}).trim();
}

// What npm puts in front of PATH for a script, once per level of nesting. The
// packages come from the lockfile, which the commit under test already names.
const NPM_FOLDER = /[\\/](?:node_modules[\\/]\.bin|node-gyp-bin)[\\/]*$/;

/**
 * The PATH folders the host itself provides, each once, in order.
 * @param {string} value PATH.
 * @returns {Array<[string, number]>} Folder and modification time.
 */
function hostFolders(value) {
	// Git puts its own programs in front of PATH for a hook.
	const own = path.resolve(git(os.tmpdir(), ['--exec-path']));
	return [...new Set(value.split(path.delimiter).filter(Boolean))]
		.filter((folder) => !NPM_FOLDER.test(folder) && path.resolve(folder) !== own)
		.map((folder) => [folder, fs.statSync(folder, { throwIfNoEntry: false })?.mtimeMs])
		.filter(([, changedAt]) => changedAt !== undefined);
}

/**
 * The identity of this host's tools.
 * @param {Record<string, string|undefined>} [environment] Where PATH is read.
 * @returns {string}
 */
function hostFingerprint(environment = process.env) {
	const name = Object.keys(environment).find((key) => key.toUpperCase() === 'PATH');
	const facts = [
		process.platform,
		process.arch,
		os.release(),
		process.version,
		typeof process.getuid === 'function' ? process.getuid() : null,
		hostFolders(name ? environment[name] : '')
	];
	return crypto.createHash('sha256').update(JSON.stringify(facts)).digest('hex');
}

/** The store folder of a checkout, shared by its worktrees. */
function storeFolder(root) {
	return path.join(
		git(root, ['rev-parse', '--path-format=absolute', '--git-common-dir']),
		STORE_NAME
	);
}

/**
 * Reads a record; an absent, old, malformed or foreign one is an empty record. A
 * key left undefined takes whatever commit and host the record names.
 */
function readRecord(file, key, now) {
	const empty = { schema_version: SCHEMA_VERSION, key, recorded_at: now, units: {} };
	let record;
	try {
		record = JSON.parse(fs.readFileSync(file, 'utf8'));
	} catch (error) {
		if (error.code === 'ENOENT' || error instanceof SyntaxError) return empty;
		throw error;
	}
	const usable =
		record?.schema_version === SCHEMA_VERSION &&
		(key === undefined || JSON.stringify(record.key) === JSON.stringify(key)) &&
		now - record.recorded_at < MAX_AGE_MS &&
		record.recorded_at <= now;
	return usable ? record : empty;
}

/**
 * The records of the other commits this host verified, the newest first.
 * @param {string} root Checkout.
 * @param {string} commit Commit under test, left out.
 * @param {string} host hostFingerprint().
 * @param {number} now
 * @returns {{commit: string, units: object}[]}
 */
function earlierRecords(root, commit, host, now) {
	const folder = storeFolder(root);
	if (!fs.existsSync(folder)) return [];
	return fs
		.readdirSync(folder)
		.filter((name) => /^[0-9a-f]{40}\.json$/.test(name) && !name.startsWith(commit))
		.map((name) => {
			const file = path.join(folder, name);
			const record = readRecord(file, undefined, now);
			return { commit: name.slice(0, -'.json'.length), at: record.recorded_at, record };
		})
		.filter(({ record }) => record.key?.host === host)
		.sort((a, b) => b.at - a.at)
		.map(({ commit: earlier, record }) => ({ commit: earlier, units: record.units }));
}

/** Writes a record atomically and drops the oldest beyond the bound. */
function writeRecord(file, record) {
	const folder = path.dirname(file);
	fs.mkdirSync(folder, { recursive: true });
	const temporary = `${file}.${process.pid}.tmp`;
	fs.writeFileSync(temporary, `${JSON.stringify(record)}\n`, 'utf8');
	fs.renameSync(temporary, file);
	const names = fs.readdirSync(folder).filter((name) => name.endsWith('.json'));
	const age = (name) =>
		fs.statSync(path.join(folder, name), { throwIfNoEntry: false })?.mtimeMs ?? 0;
	for (const { name } of names
		.map((entry) => ({ name: entry, at: age(entry) }))
		.sort((a, b) => b.at - a.at)
		.slice(MAX_RECORDS))
		fs.rmSync(path.join(folder, name), { force: true });
}

/**
 * Opens the evidence of the commit under test.
 * @param {object} options
 * @param {string} options.root Checkout.
 * @param {string|null} options.range Range under test.
 * @param {string[]} options.files Changed files of the range.
 * @param {() => number} [options.now] Clock seam.
 * @param {string} [options.host] Host seam.
 * @param {(earlier: object[]) => (gate: string, units: string[]) => Map<string, string>}
 *   [options.carrierOf] What of the earlier commits still holds (createCarrier).
 * @returns {{passed: (gate: string) => Set<string>,
 *   carried: (gate: string, units: string[]) => Map<string, string>, record: (gate: string, units: string[]) => void}|null}
 *   Null when the tree under test is not exactly one commit.
 */
function openEvidence({
	root,
	range,
	files,
	now = Date.now,
	host = hostFingerprint(),
	carrierOf = () => () => new Map()
}) {
	const head = range?.split(/\.{2,3}/)[1];
	if (!head) return null;
	const isClean = () =>
		git(root, ['rev-parse', '--verify', '--end-of-options', `${head}^{commit}`]) ===
			git(root, ['rev-parse', 'HEAD']) && git(root, ['status', '--porcelain']) === '';
	if (!isClean()) return null;
	const key = {
		commit: git(root, ['rev-parse', 'HEAD']),
		integration: git(root, ['for-each-ref', '--format=%(objectname)', 'refs/remotes/origin/dev']),
		host
	};
	const file = path.join(storeFolder(root), `${key.commit}.json`);
	const asked = [...files].sort();
	let carrier = null;
	return {
		/** The units of a gate an earlier commit proved for this one too, with that commit. */
		carried(gate, units) {
			carrier ??= carrierOf(earlierRecords(root, key.commit, host, now()));
			return carrier(gate, units);
		},
		/** The units of a gate that passed on this commit for a change holding every file asked. */
		passed(gate) {
			const { units } = readRecord(file, key, now());
			const units_ = new Set();
			for (const entry of units[gate] || []) {
				const scope = new Set(entry.files);
				if (asked.every((name) => scope.has(name)))
					for (const unit of entry.units) units_.add(unit);
			}
			return units_;
		},
		/** Records units that ran and passed; a tree edited meanwhile proves nothing. */
		record(gate, units) {
			if (units.length === 0 || !isClean()) return;
			const record = readRecord(file, key, now());
			const entries = record.units[gate] || [];
			const same = entries.find((entry) => JSON.stringify(entry.files) === JSON.stringify(asked));
			if (same) same.units = [...new Set([...same.units, ...units])].sort();
			else entries.push({ files: asked, units: [...new Set(units)].sort() });
			record.units[gate] = entries;
			writeRecord(file, record);
		}
	};
}

// The gates that run JS checks share one namespace of check ids.
const JS_GATES = new Set(['js', 'cross-cutting', 'feature-js']);
// The one unit of a gate that reports nothing smaller.
const WHOLE = 'whole gate';

/** The name a gate's units are kept under. */
function evidenceName(gate) {
	return JS_GATES.has(gate) ? 'js' : gate;
}

/** Says what is not run again, and which commit proved it. */
function describeReuse(here, carried) {
	const from = new Map();
	for (const commit of carried.values()) from.set(commit, (from.get(commit) || 0) + 1);
	const parts = here > 0 ? [`${here} unit(s) already passed on this exact commit`] : [];
	for (const [commit, count] of from)
		parts.push(
			`${count} unit(s) passed on ${commit.slice(0, 10)} and nothing changed since reaches them`
		);
	return parts.join('; ');
}

/**
 * Splits the selected gates into what still has to run and what already passed.
 * @param {Map<string, object>} gates Selected gates.
 * @param {object|null} evidence openEvidence() result.
 * @param {string[]} alwaysChecks The ids the cross-cutting gate runs.
 * @returns {{left: Map<string, object>, reused: Map<string, string>}} Gates
 *   narrowed to their remaining units, and what is reused of the others, in words.
 */
function splitByEvidence(gates, evidence, alwaysChecks) {
	const left = new Map();
	const reused = new Map();
	for (const [gate, info] of gates) {
		const parts = gate === 'cross-cutting' ? 'checks' : info.checks ? 'checks' : 'files';
		const units = (gate === 'cross-cutting' ? alwaysChecks : info[parts]) || [WHOLE];
		const name = evidenceName(gate);
		const passed = evidence ? evidence.passed(name) : new Set();
		const open = units.filter((unit) => !passed.has(unit));
		const carried = evidence && open.length > 0 ? evidence.carried(name, open) : new Map();
		const remaining = open.filter((unit) => !carried.has(unit));
		if (remaining.length === units.length) {
			left.set(gate, info);
			continue;
		}
		reused.set(gate, describeReuse(units.length - open.length, carried));
		if (remaining.length > 0) left.set(gate, { ...info, [parts]: remaining });
	}
	return { left, reused };
}

/**
 * The test files a Wine run proved. A run its budget cut, or with one red, still
 * proves the files that ended before it: repeating them cost 900 s a push, and the
 * files left out never had their turn.
 * @param {string[]|undefined} files The listed files, repo-relative; none for the whole suite.
 * @param {number|null} status Exit status of the runner.
 * @param {{tests: object[], notRun: string[], unlisted: object[], stale: object[]}} report
 * @returns {string[]}
 */
function wineProven(files, status, { tests, notRun, unlisted, stale }) {
	const whole = status === 0 && notRun.length === 0;
	if (!files || whole) return whole ? files || [WHOLE] : [];
	// AutoHotkey names files without regard to case.
	const named = (results) => results.map(({ file }) => file.toLowerCase());
	const open = new Set([
		...notRun.map((file) => file.toLowerCase()),
		...named([...unlisted, ...stale])
	]);
	const ran = new Set(named(tests));
	return files.filter((file) => {
		const name = windowsTestName(`/${file}`).toLowerCase();
		return ran.has(name) && !open.has(name);
	});
}

/**
 * The units a finished gate proved: those that ran and passed, never one that
 * was skipped, excused or cut short.
 * @param {string} gate Gate name.
 * @param {object} info Its selection.
 * @param {object} res Its spawnSync-like result.
 * @returns {string[]}
 */
function provenUnits(gate, info, res) {
	if (res.skipped || res.error || res.signal) return [];
	if (JS_GATES.has(gate)) return res.journal ? checksFromJournals(res.journal).passed : [];
	if (res.shards)
		return res.shards.flatMap(({ files, red }) => files.filter((file) => !red.includes(file)));
	if (res.wine) return wineProven(info.files, res.status, res.wine);
	return res.status === 0 ? info.files || [WHOLE] : [];
}

/**
 * Opens the results of units run on a base commit.
 * @param {object} options
 * @param {string} options.root Checkout.
 * @param {string} options.base Base commit.
 * @param {() => number} [options.now] Clock seam.
 * @param {string} [options.host] Host seam.
 * @returns {{get: (gate: string, unit: string) => 'red'|'green'|null,
 *   record: (gate: string, results: Record<string, 'red'|'green'>) => void}}
 */
function openBaseResults({ root, base, now = Date.now, host = hostFingerprint() }) {
	let commit;
	try {
		commit = git(root, ['rev-parse', '--verify', '--end-of-options', `${base}^{commit}`]);
	} catch {
		// A base this checkout lacks cannot run anything either: nothing is kept.
		const results = new Map();
		return {
			get: (gate, unit) => results.get(`${gate}\n${unit}`) ?? null,
			record: (gate, found) => {
				for (const [unit, outcome] of Object.entries(found))
					results.set(`${gate}\n${unit}`, outcome);
			}
		};
	}
	const key = { base: commit, host };
	const file = path.join(storeFolder(root), `base-${commit}.json`);
	return {
		get(gate, unit) {
			const { units } = readRecord(file, key, now());
			return Object.hasOwn(units[gate] || {}, unit) ? units[gate][unit] : null;
		},
		record(gate, results) {
			const record = readRecord(file, key, now());
			record.units[gate] = { ...record.units[gate], ...results };
			writeRecord(file, record);
		}
	};
}

module.exports = {
	MAX_AGE_MS,
	MAX_RECORDS,
	WHOLE,
	evidenceName,
	hostFingerprint,
	openBaseResults,
	openEvidence,
	provenUnits,
	splitByEvidence
};
