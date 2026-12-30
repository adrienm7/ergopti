// tools/mutation/cache.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Cache
 * DESCRIPTION:
 * Keeps what earlier runs measured: one append-only file per configuration, a
 * JSON row per verdict or coverage.
 *
 * FEATURES & RATIONALE:
 * 1. A survivor names every test that judged it, so the same tests came back
 *    thousands of times and a long campaign outgrew the longest string Node can
 *    hold. A test in a given state is now written once, under an identifier the
 *    rows refer to, and the file is read piece by piece.
 * 2. The identifier comes from the test and its state, not from a counter: two
 *    shards may write to the same file at once.
 * 3. A killed run can leave its last row unfinished. That row is ignored and the
 *    next one starts on a line of its own.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { StringDecoder } = require('node:string_decoder');

const READ_BYTES = 1 << 20;
const IDENTIFIER_LENGTH = 16;
const digest = (value) => createHash('sha256').update(value).digest('hex');

/** The lines of a file of any size. */
function* linesOf(file) {
	const decoder = new StringDecoder('utf8');
	const buffer = Buffer.alloc(READ_BYTES);
	const handle = fs.openSync(file, 'r');
	try {
		let rest = '';
		for (let read; (read = fs.readSync(handle, buffer)) > 0; ) {
			const lines = (rest + decoder.write(buffer.subarray(0, read))).split('\n');
			rest = lines.pop();
			yield* lines;
		}
		yield rest;
	} finally {
		fs.closeSync(handle);
	}
}

/** The row a line holds, or null when a killed run left it unfinished. */
function rowOf(line) {
	try {
		return JSON.parse(line);
	} catch (error) {
		if (error instanceof SyntaxError) return null;
		throw error;
	}
}

/** The judges a file names, each held once in memory. */
class Judges {
	constructor() {
		this.known = new Map();
	}

	/** The identifier of a judge, and whether it is met for the first time. */
	identify(pair) {
		const id = digest(pair.join('\0')).slice(0, IDENTIFIER_LENGTH);
		const isNew = !this.known.has(id);
		if (isNew) this.known.set(id, pair);
		return { id, isNew };
	}

	/** The one copy in memory of a judge. */
	share(pair) {
		return this.known.get(this.identify(pair).id);
	}

	/** A value with its judges in full, or null when one of them was never written. */
	expand(value) {
		// A row of an older tool holds its judges in full.
		if (value.state && value.tests)
			return { ...value, tests: value.tests.map((pair) => this.share(pair)) };
		if (!value.judges) return value;
		const { judges, ...verdict } = value;
		const tests = judges.map((id) => this.known.get(id));
		return tests.includes(undefined) ? null : { ...verdict, tests };
	}
}

/**
 * Opens the cache of one configuration.
 * @param {string} folder Where the caches are kept.
 * @param {string} name What the cache is for.
 * @returns {{get: (key: string) => any, set: (key: string, value: any) => void, judged: (key: string, state: string, tests: [string, string][], killer?: {file: string, test: string}, confirmed?: boolean) => void}}
 */
function openCache(folder, name) {
	fs.mkdirSync(folder, { recursive: true });
	const file = path.join(folder, `${digest(name).slice(0, 16)}.jsonl`);
	const entries = new Map();
	const judges = new Judges();
	let unfinished = false;
	if (fs.existsSync(file))
		for (const line of linesOf(file)) {
			unfinished = line !== '';
			const row = rowOf(line);
			if (row?.judge) judges.identify(row.judge);
			else if (row) {
				const value = judges.expand(row.value);
				if (value) entries.set(row.key, value);
			}
		}
	if (unfinished) fs.appendFileSync(file, '\n');
	const write = (rows) =>
		fs.appendFileSync(file, rows.map((row) => `${JSON.stringify(row)}\n`).join(''));
	return {
		get: (key) => entries.get(key),
		set(key, value) {
			entries.set(key, value);
			write([{ key, value }]);
		},
		judged(key, state, tests, killer, confirmed) {
			const met = tests.map((pair) => ({ pair, ...judges.identify(pair) }));
			const ids = met.map(({ id }) => id);
			const value = {
				state,
				judges: ids,
				...(killer && { killer }),
				...(confirmed && { confirmed })
			};
			entries.set(key, judges.expand(value));
			const fresh = met.filter(({ isNew }) => isNew).map(({ pair }) => ({ judge: pair }));
			write([...fresh, { key, value }]);
		}
	};
}

module.exports = { openCache };
