// src/opened_files.cjs

/**
 * ==============================================================================
 * MODULE: Opened Files
 * DESCRIPTION:
 * Tells which files each part of a long run opened, programs it starts included, for
 * about the price of the run alone.
 *
 * FEATURES & RATIONALE:
 * 1. A small library written in C (opened_files.c) is loaded in every program and notes
 *    what it opens. Tracing the same runs with strace took half as long again.
 * 2. The run names its parts itself: it opens MARK followed by a name when one starts.
 *    What was opened before the first mark belongs to all of them, since any of them may
 *    use what the run had already read.
 * 3. A process belongs to the part that started it, even when it ends in a later one.
 * 4. A program the library cannot enter (static, privileged, or started without the
 *    environment) leaves its part in doubt, and what is in doubt is never said to be
 *    whole.
 * 5. The library is compiled once a version by the C compiler of the host. Without one,
 *    or outside Linux, nothing is observed and the caller keeps its other rules.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { NAME, temporaryPrefix, variable } = require('./identity.cjs');

const SOURCE = path.join(__dirname, 'opened_files.c');
const MARK = `/${NAME}/mark/`;
const JOURNAL = variable('OPENED_JOURNAL');
const ROOTS = variable('OPENED_ROOTS');
const PRELOAD = 'LD_PRELOAD';

/**
 * The library, compiled for this host at its first use.
 * @param {object} [host] Seams: platform, compiler and folder.
 * @returns {string|null} Null where nothing can be observed.
 */
function library({ platform = process.platform, compiler = 'cc', folder = os.homedir() } = {}) {
	if (platform !== 'linux') return null;
	const source = fs.readFileSync(SOURCE);
	const version = createHash('sha256').update(source).digest('hex').slice(0, 16);
	const file = path.join(folder, '.cache', NAME, `opened_files_${version}.so`);
	if (fs.existsSync(file)) return file;
	fs.mkdirSync(path.dirname(file), { recursive: true });
	const draft = fs.mkdtempSync(path.join(path.dirname(file), temporaryPrefix('build')));
	try {
		const made = path.join(draft, 'library.so');
		const names = [
			`-DMARK="${MARK}"`,
			`-DJOURNAL_VARIABLE="${JOURNAL}"`,
			`-DROOTS_VARIABLE="${ROOTS}"`
		];
		const options = ['-O2', '-shared', '-fPIC', ...names, '-o', made, SOURCE, '-ldl'];
		const { error, status } = spawnSync(compiler, options);
		if (error || status !== 0) return null;
		// Two runs may build it at once: the last one replaces an equal file.
		fs.renameSync(made, file);
		return file;
	} finally {
		fs.rmSync(draft, { recursive: true });
	}
}

/**
 * The environment of an observed run.
 * @param {string} file library().
 * @param {string} journal File the programs write to.
 * @param {string[]} roots Absolute folders whose files count.
 * @param {Record<string, string|undefined>} [environment]
 */
const observedEnvironment = (file, journal, roots, environment = process.env) => ({
	...environment,
	[PRELOAD]: [file, environment[PRELOAD]].filter(Boolean).join(' '),
	[JOURNAL]: journal,
	[ROOTS]: roots.map((root) => fs.realpathSync(root)).join(':')
});

/**
 * Reads the journal of a finished run.
 * @param {string} text
 * @returns {{shared: Set<string>, parts: Map<string, {files: Set<string>, isWhole: boolean}>}}
 *   Absolute paths: what was opened before the first part, and by each part.
 */
function readJournal(text) {
	const shared = { files: new Set(), isWhole: true };
	const parts = new Map();
	const owners = new Map();
	let current = shared;
	for (const line of text.split('\n').filter(Boolean)) {
		const [, kind, pid, rest] = /^(.) (\d+) (.*)$/.exec(line) ?? [];
		if (kind === 'M') {
			current = parts.get(rest) ?? { files: new Set(), isWhole: true };
			parts.set(rest, current);
			continue;
		}
		// The host gives a number again once its process ended: it then has several parts.
		if (kind === 'B' && current !== shared) owners.set(pid, new Set(owners.get(pid)).add(current));
		if (kind === 'B') continue;
		for (const part of new Set(owners.get(pid)).add(current))
			if (kind === 'R') part.files.add(rest);
			// A program nothing follows, or a line cut short: nothing is known of its part.
			else part.isWhole = false;
	}
	if (!shared.isWhole) for (const part of parts.values()) part.isWhole = false;
	return { shared: shared.files, parts };
}

module.exports = { MARK, library, observedEnvironment, readJournal };
