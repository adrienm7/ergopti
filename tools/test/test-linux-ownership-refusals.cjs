// tools/test/test-linux-ownership-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Linux Ownership Receipt Refusals
 * DESCRIPTION:
 * Runs install/ownership.sh on a planted payload and reads each refusal: the
 * record it prints, its status, and that no receipt is left that uninstall or
 * the updater could trust.
 *
 * FEATURES & RATIONALE:
 * 1. A receipt names only regular files of the trees the installer chose, each
 *    with a real digest.
 * 2. A refused run keeps the previous receipt and leaves no temporary file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../lib/git-bash.cjs');
const { appPath } = require('../lib/paths.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');

if (process.platform !== 'linux') {
	reportNotExecuted('Linux ownership refusals', 'the installer runs on Linux only');
	process.exit(0);
}

const OWNERSHIP = appPath('linux', 'install', 'ownership.sh');
const RECEIPT = '.ergopti-owned-files';
const LAUNCHER = 'bin/ergopti-hotstrings';
const HANG_BOUND_MS = 30000;

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ownership-'));
let planted = 0;
const failures = [];

/**
 * Records one failed case without stopping the others.
 * @param {string} name What a developer sees when it fails.
 * @param {Function} fn The assertions.
 */
function check(name, fn) {
	try {
		fn();
	} catch (error) {
		failures.push(`${name}: ${error.message}`);
	}
}

/**
 * Writes one planted file with its folders.
 * @param {string} file Absolute path.
 * @param {string} [body] Content.
 */
function plant(file, body = `${path.basename(file)}\n`) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, body);
}

/**
 * Plants a payload, an installation root and an empty stub folder.
 * @returns {{driver: string, shared: string, root: string, bin: string, case: string}}
 */
function payload() {
	const at = path.join(scratch, String(planted++));
	const made = { case: at };
	for (const name of ['driver', 'shared', 'root', 'bin']) {
		made[name] = path.join(at, name);
		fs.mkdirSync(made[name], { recursive: true });
	}
	plant(path.join(made.driver, 'ergopti_hotstrings.lua'));
	plant(path.join(made.shared, 'core', 'i18n', 'data', 'locales', 'en.json'));
	return made;
}

/**
 * Replaces one program with a bash body for this case.
 * @param {Object} made The case.
 * @param {string} name Program name.
 * @param {string} body Bash body; "$REAL" names the program it hides.
 */
function stub(made, name, body) {
	fs.writeFileSync(path.join(made.bin, name), `#!/bin/bash\nREAL=/usr/bin/${name}\n${body}\n`, {
		mode: 0o755
	});
}

/**
 * Writes the receipt of a case.
 * @param {Object} made The case.
 * @param {Object} [options] Replaces the arguments or adds variables.
 * @returns {{status: number, stderr: string, rows: ?string[]}}
 */
function record(made, { args, env = {} } = {}) {
	const result = spawnSync(
		bashExecutable(),
		[OWNERSHIP, ...(args ?? [made.driver, made.shared, made.root])],
		{
			encoding: 'utf8',
			env: { ...process.env, PATH: `${made.bin}:${process.env.PATH}`, ...env },
			timeout: HANG_BOUND_MS
		}
	);
	assert.ifError(result.error);
	const receipt = path.join(made.root, RECEIPT);
	return {
		status: result.status,
		stderr: result.stderr,
		rows: fs.existsSync(receipt)
			? fs.readFileSync(receipt, 'utf8').trimEnd().split('\n').sort()
			: null
	};
}

/** The paths a receipt lists. */
const listed = (run) => run.rows.map((row) => row.split('\t')[1]).sort();

/** The receipt of a plain payload, with its launcher. */
const PLAIN = ['_shared/core/i18n/data/locales/en.json', 'linux/ergopti_hotstrings.lua'];

/**
 * Asserts one refusal: status, record, no receipt, no temporary.
 * @param {Object} made The case.
 * @param {Object} run Its result.
 * @param {string} code Refusal code.
 * @param {number} [status] Exit status.
 */
function refused(made, run, code, status = 1) {
	assert.equal(run.status, status, run.stderr);
	assert.match(run.stderr, new RegExp(`^\\[ownership\\] code=${code}\\b`, 'm'));
	assert.equal(run.rows, null);
	assert.deepEqual(
		fs.existsSync(made.root) ? fs.readdirSync(made.root).filter((name) => name !== 'bin') : [],
		[]
	);
}

/** Which calls and which payloads are accepted. */
function admission() {
	check('a plain payload lists its files and its launcher', () => {
		const made = payload();
		plant(path.join(made.root, LAUNCHER));
		const run = record(made, { env: { EXTRA_SOURCES: '/nowhere', EXTRA_PREFIXES: 'linux/x' } });
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(listed(run), [...PLAIN, LAUNCHER].sort());
	});
	check('a call that is not three folders and pairs says how it is used', () => {
		for (const count of [1, 2, 4]) {
			const made = payload();
			const args = [made.driver, made.shared, made.root, made.driver].slice(0, count);
			refused(made, record(made, { args }), 'usage', 64);
		}
	});
	check('a payload that lacks a sentinel or its root is refused', () => {
		for (const [folder, file] of [
			['driver', 'ergopti_hotstrings.lua'],
			['shared', 'core/i18n/data/locales/en.json']
		]) {
			const made = payload();
			fs.rmSync(path.join(made[folder], file));
			refused(made, record(made), 'invalid_source');
		}
		const made = payload();
		fs.rmdirSync(made.root);
		refused(made, record(made), 'invalid_source');
	});
	check('a source spelled with a trailing slash records no doubtful path', () => {
		const made = payload();
		const run = record(made, { args: [`${made.driver}/`, made.shared, made.root] });
		refused(made, run, 'invalid_receipt');
	});
}

/** The trees a checkout install adds. */
function extraTrees() {
	const add = (made, pairs, env) =>
		record(made, { args: [made.driver, made.shared, made.root, ...pairs], env });
	check('an added tree is recorded where it landed, an empty one adds nothing', () => {
		const made = payload();
		const empty = path.join(made.case, 'empty');
		const extra = path.join(made.case, 'extra');
		fs.mkdirSync(empty);
		plant(path.join(extra, 'index.json'));
		// An inherited list must not move a tree the caller named.
		const run = add(made, [empty, 'linux/none', extra, 'linux/layouts'], {
			EXTRA_SOURCES: '/nowhere',
			EXTRA_PREFIXES: 'linux/x'
		});
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(listed(run), [...PLAIN, 'linux/layouts/index.json'].sort());
	});
	check('a destination outside the driver tree is refused', () => {
		for (const prefix of ['elsewhere/x', 'linux/../x', 'linux/./x', 'linux//x', 'linux/a\\b']) {
			const made = payload();
			refused(made, add(made, [made.driver, prefix]), 'invalid_extra_path');
		}
	});
	check('an added tree that does not exist is refused', () => {
		const made = payload();
		refused(made, add(made, [`${made.case}/absent`, 'linux/x']), 'invalid_extra_source');
	});
}

/** What a failing read or an odd destination leaves behind. */
function failedReads() {
	check('a receipt path that is a link is refused and its target kept', () => {
		const made = payload();
		const target = path.join(made.case, 'kept');
		plant(target, 'kept\n');
		fs.symlinkSync(target, path.join(made.root, RECEIPT));
		const run = record(made);
		assert.equal(run.status, 1);
		assert.match(run.stderr, /code=invalid_destination/);
		assert.equal(fs.readFileSync(target, 'utf8'), 'kept\n');
	});
	check('a tree that cannot be listed is named once, with nothing else', () => {
		const made = payload();
		stub(made, 'find', 'exit 1');
		const run = record(made);
		refused(made, run, 'unreadable_source');
		assert.equal(run.stderr, '[ownership] code=unreadable_source\n');
	});
	check('a digest that is no digest is never recorded', () => {
		const made = payload();
		stub(made, 'sha256sum', 'for file in "${@:2}"; do echo "zz  $file"; done');
		refused(made, record(made), 'invalid_checksum');
	});
	check('a checksum run that fails after its lines is still refused', () => {
		const made = payload();
		stub(
			made,
			'sha256sum',
			'[ "$#" -gt 0 ] || exec "$REAL"\nfor file in "${@:2}" extra; do printf "%064d  %s\\n" 0 "$file"; done\nexit 1'
		);
		refused(made, record(made), 'unreadable_source');
	});
	check('a launcher that cannot be hashed leaves no receipt', () => {
		const made = payload();
		plant(path.join(made.root, LAUNCHER), 'unreadable\n');
		stub(
			made,
			'sha256sum',
			'[ "$#" = 0 ] || exec "$REAL" "$@"\nbytes="$(cat)"; [ "$bytes" != unreadable ] || exit 1\necho "$bytes" | "$REAL"'
		);
		const run = record(made);
		assert.notEqual(run.status, 0);
		assert.equal(run.rows, null);
	});
}

try {
	admission();
	extraTrees();
	failedReads();
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

if (failures.length) {
	console.error(`linux ownership refusals: ${failures.length} failure(s)`);
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exitCode = 1;
} else {
	console.log('linux ownership refusals: ok');
}
