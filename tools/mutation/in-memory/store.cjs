// tools/mutation/in-memory/store.cjs

/**
 * ==============================================================================
 * MODULE: Kept Verdicts and Listed Equivalents
 * DESCRIPTION:
 * What a run leaves for the next one, and the equivalent mutants a lot lists.
 *
 * FEATURES & RATIONALE:
 * 1. A verdict holds for one text of the source. A kill is kept while the test
 *    file that made it is unchanged, a survivor while every test is: a run then
 *    judges again only what a change can touch. A helper the tests share is not
 *    followed: --again forgets everything.
 * 2. An equivalent is one mutant, named by its place among those that look
 *    alike on its line, with its reason. A row a test kills, or that names no
 *    mutant, is an error: the list says less than the tests know.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const COLUMNS = ['file', 'line', 'operator', 'occurrence', 'original', 'replacement', 'reason'];

const digest = (text) => createHash('sha256').update(text).digest('hex').slice(0, 16);
const cell = (text) => text.replace(/\\/g, '\\\\').replace(/\t/g, '\\t').replace(/\n/g, '\\n');

/** JSON lines a run cut short can end in the middle of. */
class Journal {
	constructor(file) {
		this.file = file;
		fs.mkdirSync(path.dirname(file), { recursive: true });
	}

	/** Every row kept, the oldest first. */
	rows() {
		if (!fs.existsSync(this.file)) return [];
		const lines = fs.readFileSync(this.file, 'utf8').split('\n');
		// The text after the last line end is empty, or a row never finished.
		return lines.slice(0, -1).map((line) => JSON.parse(line));
	}

	add(rows) {
		fs.appendFileSync(this.file, rows.map((row) => `${JSON.stringify(row)}\n`).join(''));
	}
}

/** The verdicts of one source. */
class Verdicts {
	/**
	 * @param {string} file The journal.
	 * @param {string} text The source's text.
	 * @param {function(object): string} stateOf The state of the tests a verdict rests on.
	 */
	constructor(file, text, stateOf) {
		this.journal = new Journal(file);
		this.hash = digest(text);
		this.stateOf = stateOf;
		this.found = new Map(this.journal.rows().map((row) => [row.key, row]));
	}

	keyOf({ start, end, replacement }) {
		return `${this.hash}:${start}:${end}:${replacement}`;
	}

	/** The verdict still good for a mutant, or null. */
	of(mutant) {
		const row = this.found.get(this.keyOf(mutant));
		return row && row.tests === this.stateOf(row) ? row : null;
	}

	keep(mutant, verdict) {
		const row = { key: this.keyOf(mutant), line: mutant.line, ...verdict };
		row.tests = this.stateOf(row);
		this.found.set(row.key, row);
		this.journal.add([row]);
	}
}

/** The name of each mutant of a source in a list of equivalents. */
function namesOf(file, mutants) {
	const alike = new Map();
	return mutants.map(({ line, operator, original, replacement }) => {
		const look = [file, line, operator, cell(original), cell(replacement)].join('\t');
		alike.set(look, (alike.get(look) || 0) + 1);
		return `${look}\t${alike.get(look)}`;
	});
}

/**
 * The equivalents of a list, by the name namesOf gives.
 * @param {string} text The TSV: file, line, operator, occurrence, original, replacement, reason.
 * @returns {Map<string, string>} Name to reason.
 * @throws {Error} On another heading, a row without its reason or a mutant named twice.
 */
function readEquivalents(text) {
	const [heading, ...rows] = text.split('\n').filter(Boolean);
	if (heading !== COLUMNS.join('\t')) throw new Error(`the equivalents need ${COLUMNS.join(', ')}`);
	const found = new Map();
	for (const row of rows) {
		const [file, line, operator, occurrence, original, replacement, reason] = row.split('\t');
		if (!reason) throw new Error(`an equivalent without a reason: ${row}`);
		const name = [file, line, operator, original, replacement, occurrence].join('\t');
		if (found.has(name)) throw new Error(`an equivalent listed twice: ${row}`);
		found.set(name, reason);
	}
	return found;
}

module.exports = { Journal, Verdicts, digest, namesOf, readEquivalents };
