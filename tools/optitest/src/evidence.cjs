// src/evidence.cjs

/**
 * ==============================================================================
 * MODULE: Results Kept
 * DESCRIPTION:
 * Remembers, for one exact commit, which units passed, and for one exact base
 * commit, which were red or green there.
 *
 * FEATURES & RATIONALE:
 * 1. A unit is the smallest thing a group reports on its own: a check, a test file, or
 *    a whole group that has no parts. Only one that ran and passed is recorded.
 * 2. The key of a pass is the commit and the host. It is read and written only while
 *    that commit is checked out with a clean tree.
 * 3. The content of a commit is all most units look at: their pass holds whatever the
 *    range, so the same commit pushed to a second branch runs none of them again. A
 *    unit bound to its range (it looks at the changed files alone, or at the history
 *    from the integration ref) holds for no more files and the same start alone.
 * 4. The host is its platform, runtime, user and every PATH folder with its
 *    modification time: installing or removing a tool starts afresh. So does another
 *    value of an environment variable the runtimes read or the repository says its
 *    checks name. What Git and npm add around a hook or a script is no part of it.
 * 5. Records older than MAX_AGE_MS are ignored: some checks read the date.
 * 6. What a unit opened is kept beside its result when the caller knows it: a later
 *    commit then asks what the unit depends on, not what may depend on a change.
 * 7. The store lives in the Git common directory, never in the tree.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { isolatedGitEnvironment } = require('./git_environment.cjs');
const { NAME } = require('./identity.cjs');
const { keepReads, openReads } = require('./kept_reads.cjs');

const STORE_NAME = `${NAME}-evidence`;
const SCHEMA_VERSION = 2;
const MAX_AGE_MS = 24 * 60 * 60 * 1000;
// Commits kept per repository; the least recently written go first.
const MAX_RECORDS = 50;

/** Runs git in a checkout and returns its trimmed output. */
function git(cwd, args) {
	return execFileSync('git', args, {
		cwd,
		env: isolatedGitEnvironment(),
		encoding: 'utf8',
		maxBuffer: Number.POSITIVE_INFINITY,
		stdio: 'pipe',
		windowsHide: true
	}).trim();
}

// What npm puts in front of PATH for a script, once per level of nesting. The
// packages come from the lockfile, which the commit under test already names.
const NPM_FOLDER = /[\\/](?:node_modules[\\/]\.bin|node-gyp-bin)[\\/]*$/;

/** When a folder last changed, undefined for an absent one, null for one closed to this user. */
function changedAt(folder) {
	try {
		return fs.statSync(folder, { throwIfNoEntry: false })?.mtimeMs;
	} catch {
		return null;
	}
}

/**
 * The PATH folders the host itself provides, each once, in order.
 * @param {string} value PATH.
 * @returns {Array<[string, number|null]>} Folder and modification time.
 */
function hostFolders(value) {
	// Git puts its own programs in front of PATH for a hook.
	const own = path.resolve(git(os.tmpdir(), ['--exec-path']));
	return [...new Set(value.split(path.delimiter).filter(Boolean))]
		.filter((folder) => !NPM_FOLDER.test(folder) && path.resolve(folder) !== own)
		.map((folder) => [folder, changedAt(folder)])
		.filter(([, at]) => at !== undefined);
}

// What the runtimes and the common libraries read, whatever the checks name.
const RUNTIME_VARIABLE =
	/^(?:CI|HOME|LANG|LANGUAGE|TE?MP|TMPDIR|TZ|LC_\w+|(?:_?JAVA|LUA|NODE)_\w+|PYTHON\w+|\w+_PROXY)$/i;
// Set by Git around a hook, by npm around a script, or by a shell for each command;
// PATH is read folder by folder.
const PASSING_VARIABLE =
	/^(?:GIT_\w+|npm_\w+|COLOR|EDITOR|INIT_CWD|NODE|OLDPWD|PATH|Path|PWD|SHLVL|_)$/;

/** The variables a verdict may depend on, in order, with their values. */
function readVariables(environment, isNamed) {
	return Object.keys(environment)
		.filter((name) => !PASSING_VARIABLE.test(name))
		.filter((name) => RUNTIME_VARIABLE.test(name) || isNamed(name))
		.sort()
		.map((name) => [name, environment[name]]);
}

/**
 * The identity of this host: its tools, its user and what its environment tells them.
 * @param {Record<string, string|undefined>} [environment]
 * @param {(name: string) => boolean} [isNamed] Whether the checks name a variable.
 * @returns {string}
 */
function hostFingerprint(environment = process.env, isNamed = () => false) {
	const name = Object.keys(environment).find((key) => key.toUpperCase() === 'PATH');
	const facts = [
		process.platform,
		process.arch,
		os.release(),
		process.version,
		typeof process.getuid === 'function' ? process.getuid() : null,
		hostFolders(name ? environment[name] : ''),
		readVariables(environment, isNamed)
	];
	return crypto.createHash('sha256').update(JSON.stringify(facts)).digest('hex');
}

// What the units of a commit opened, beside its record.
const readsBeside = (record) => record.replace(/\.json$/, '.reads');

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
		record = JSON.parse(fs.readFileSync(file));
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
 * @returns {{commit: string, units: object, openedBy: (gate: string, unit: string) => Set<string>|null}[]}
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
			return { commit: name.slice(0, -'.json'.length), at: record.recorded_at, file, record };
		})
		.filter(({ record }) => record.key?.host === host)
		.sort((a, b) => b.at - a.at)
		.map(({ commit: earlier, file, record }) => {
			let reads = null;
			const openedBy = (gate, unit) =>
				(reads ??= openReads(readsBeside(file), record.key))(gate, unit);
			return { commit: earlier, units: record.units, openedBy };
		});
}

/** Writes a record atomically and drops the oldest beyond the bound. */
function writeRecord(file, record) {
	const folder = path.dirname(file);
	fs.mkdirSync(folder, { recursive: true });
	const temporary = `${file}.${process.pid}.tmp`;
	fs.writeFileSync(temporary, `${JSON.stringify(record)}\n`);
	fs.renameSync(temporary, file);
	const names = fs.readdirSync(folder).filter((name) => name.endsWith('.json'));
	const age = (name) =>
		fs.statSync(path.join(folder, name), { throwIfNoEntry: false })?.mtimeMs ?? 0;
	for (const { name } of names
		.map((entry) => ({ name: entry, at: age(entry) }))
		.sort((a, b) => b.at - a.at)
		.slice(MAX_RECORDS))
		for (const kept of [name, readsBeside(name)])
			fs.rmSync(path.join(folder, kept), { force: true });
}

/**
 * Opens the evidence of the commit under test.
 * @param {object} options
 * @param {string} options.root Checkout.
 * @param {string|null} options.range Range under test.
 * @param {string[]} options.files Changed files of the range.
 * @param {string} options.integration Full name of the ref the changes will join: some
 *   checks read the history between it and the commit.
 * @param {() => number} [options.now] Clock seam.
 * @param {string} [options.host] Host seam.
 * @param {(gate: string, unit: string) => boolean} [options.isBound] Whether a unit looks at
 *   the range (rationale 3); every one does unless told otherwise.
 * @param {(earlier: object[]) => (gate: string, units: string[]) => Map<string, string>}
 *   [options.carrierOf] What of the earlier commits still holds (createCarrier).
 * @returns {{passed: (gate: string) => Set<string>,
 *   carried: (gate: string, units: string[]) => Map<string, string>, record: (gate: string, units: string[], opened?: Map<string, Iterable<string>>) => void}|null}
 *   Null when the tree under test is not exactly one commit.
 */
function openEvidence({
	root,
	range,
	files,
	integration,
	now = Date.now,
	host = hostFingerprint(),
	isBound = () => true,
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
		host
	};
	const start = git(root, ['for-each-ref', '--format=%(objectname)', integration]);
	const file = path.join(storeFolder(root), `${key.commit}.json`);
	const asked = [...files].sort();
	let carrier = null;
	return {
		/** The units of a gate an earlier commit proved for this one too, with that commit. */
		carried(gate, units) {
			carrier ??= carrierOf(earlierRecords(root, key.commit, host, now()));
			return carrier(gate, units);
		},
		/** The units of a gate that passed on this commit, as far as rationale 3 lets them hold. */
		passed(gate) {
			const { units } = readRecord(file, key, now());
			const units_ = new Set();
			for (const entry of units[gate] || []) {
				const scope = new Set(entry.files);
				const isSameRange = entry.start === start && asked.every((name) => scope.has(name));
				for (const unit of entry.units) if (isSameRange || !isBound(gate, unit)) units_.add(unit);
			}
			return units_;
		},
		/**
		 * Records units that ran and passed, with the files they opened when they are known;
		 * a tree edited meanwhile proves nothing.
		 */
		record(gate, units, opened = new Map()) {
			if (units.length === 0 || !isClean()) return;
			const record = readRecord(file, key, now());
			const entries = record.units[gate] || [];
			const same = entries.find(
				(entry) => entry.start === start && JSON.stringify(entry.files) === JSON.stringify(asked)
			);
			if (same) same.units = [...new Set([...same.units, ...units])].sort();
			else entries.push({ start, files: asked, units: [...new Set(units)].sort() });
			record.units[gate] = entries;
			writeRecord(file, record);
			const reads = units
				.filter((unit) => opened.has(unit))
				.map((unit) => [unit, opened.get(unit)]);
			if (reads.length > 0) keepReads(readsBeside(file), key, gate, new Map(reads));
		}
	};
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
	STORE_NAME,
	describeReuse,
	hostFingerprint,
	openBaseResults,
	openEvidence
};
