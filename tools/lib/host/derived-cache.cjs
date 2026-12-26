// tools/lib/host/derived-cache.cjs

/**
 * ==============================================================================
 * MODULE: Derived Data Cache
 * DESCRIPTION:
 * Keeps the result of a long pure computation, so a generator that several
 * gates run in one verification computes it once.
 *
 * FEATURES & RATIONALE:
 * 1. The key is a hash of every input the caller names (data and code) and of
 *    the Node release, never a date or a path: a changed input is another
 *    entry, and there is no invalidation to forget.
 * 2. An entry carries the hash of its own payload. One that is cut short or
 *    edited is computed again.
 * 3. The entries live in node_modules/.cache, which a fresh `npm ci` empties
 *    and hosted CI starts without, so CI always computes for real.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../repo-paths.cjs');

const DEPENDENCIES = path.join(REPO_ROOT, 'node_modules');
// Entries kept per name; the least recently written go first.
const MAX_ENTRIES = 256;

function sha256(parts) {
	const hash = crypto.createHash('sha256');
	// Each part is framed by its length: two inputs never read as one.
	for (const part of parts) hash.update(`${Buffer.byteLength(part)}\n`).update(part);
	return hash.digest('hex');
}

/** Reads an entry, or null when it is absent or not what was written. */
function readEntry(file) {
	let text;
	try {
		text = fs.readFileSync(file, 'utf8');
	} catch (error) {
		if (error.code === 'ENOENT') return null;
		throw error;
	}
	const end = text.indexOf('\n');
	const payload = text.slice(end + 1);
	return text.slice(0, end) === sha256([payload]) ? { value: JSON.parse(payload) } : null;
}

/** Writes an entry atomically and drops the oldest beyond the bound. */
function writeEntry(folder, file, value) {
	fs.mkdirSync(folder, { recursive: true });
	const payload = JSON.stringify(value);
	const temporary = `${file}.${process.pid}.tmp`;
	fs.writeFileSync(temporary, `${sha256([payload])}\n${payload}`, 'utf8');
	fs.renameSync(temporary, file);
	const entries = fs.readdirSync(folder).filter((name) => name.endsWith('.json'));
	if (entries.length <= MAX_ENTRIES) return;
	const age = (name) =>
		fs.statSync(path.join(folder, name), { throwIfNoEntry: false })?.mtimeMs ?? 0;
	const oldest = entries.map((name) => ({ name, at: age(name) })).sort((a, b) => a.at - b.at);
	for (const { name } of oldest.slice(0, entries.length - MAX_ENTRIES))
		fs.rmSync(path.join(folder, name), { force: true });
}

/**
 * Returns compute()'s result, from the cache when the same inputs gave it.
 * @template T
 * @param {string} name Folder of the entries.
 * @param {(string|Buffer)[]} inputs Everything the result depends on.
 * @param {() => T} compute Pure computation of a JSON value.
 * @param {string} [dependencies] node_modules folder holding the cache.
 * @returns {T} The value, always as JSON reads it back.
 */
function derived(name, inputs, compute, dependencies = DEPENDENCIES) {
	if (!fs.existsSync(dependencies)) return JSON.parse(JSON.stringify(compute()));
	const folder = path.join(dependencies, '.cache', 'ergopti', name);
	const file = path.join(folder, `${sha256([process.version, ...inputs])}.json`);
	const entry = readEntry(file);
	if (entry) return entry.value;
	const value = JSON.parse(JSON.stringify(compute()));
	writeEntry(folder, file, value);
	return value;
}

module.exports = { MAX_ENTRIES, derived };
