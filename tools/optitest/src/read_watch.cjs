// src/read_watch.cjs

/**
 * ==============================================================================
 * MODULE: Watch Of The Files A Node Process Reads
 * DESCRIPTION:
 * Loaded into each Node process of a watched check (NODE_OPTIONS --require), notes
 * every repository file it opens for reading and writes the list as it ends, into
 * the folder watch.cjs names.
 *
 * FEATURES & RATIONALE:
 * 1. It changes no result: each call reaches the real function with its arguments,
 *    and a list that cannot be written is lost in silence, since the process may
 *    run in a sandbox that closes the folder. The record made under strace still
 *    holds such a read.
 * 2. It sees Node alone. Python, Lua and shell reads come from strace.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { fileURLToPath } = require('node:url');
const { variable } = require('./identity.cjs');

const FOLDER = process.env[variable('READ_WATCH')];
// Both variables come together (watchedEnvironment of watch.cjs).
const ROOTS = FOLDER
	? process.env[variable('READ_WATCH_ROOTS')].split(path.delimiter).map((root) => root + path.sep)
	: [];
const files = new Set();
// The tool's own modules, loaded before the check, say nothing of it.
const OWN = new Set(Object.keys(require.cache));

/** Notes a path given to a reading function. */
function note(target) {
	let file;
	try {
		file = path.resolve(typeof target === 'string' ? target : fileURLToPath(target));
	} catch {
		// A descriptor or bytes, which name no path here, or an address the real call
		// refuses with its own error.
		return;
	}
	const root = ROOTS.find((folder) => file.startsWith(folder));
	if (root) files.add(file.slice(root.length).split(path.sep).join('/'));
}

/** Whether open flags only read. */
const reads = (flags) => flags === undefined || flags === 'r' || flags === fs.constants.O_RDONLY;

/** Notes what a function reads before it runs. */
function watch(owner, name, opens = false) {
	const real = owner[name];
	owner[name] = function (...args) {
		const [target, flags] = args;
		if (!opens || typeof flags === 'function' || reads(flags)) note(target);
		return Reflect.apply(real, this, args);
	};
}

if (FOLDER) {
	const { chmodSync, renameSync, writeFileSync } = fs;
	// A stream opens its file with fs.open.
	for (const name of ['readFileSync', 'readFile']) watch(fs, name);
	for (const name of ['openSync', 'open']) watch(fs, name, true);
	watch(fs.promises, 'readFile');
	watch(fs.promises, 'open', true);
	process.on('exit', () => {
		for (const file of Object.keys(require.cache)) if (!OWN.has(file)) note(file);
		try {
			// Renamed once whole: a process that outlives the check is read while it writes.
			const list = path.join(FOLDER, `${process.pid}-${Date.now()}`);
			writeFileSync(list, JSON.stringify([...files]));
			// A check that closes its umask would leave a list its runner cannot read.
			chmodSync(list, 0o600);
			renameSync(list, `${list}.json`);
		} catch {
			// See rationale 1.
		}
	});
}
