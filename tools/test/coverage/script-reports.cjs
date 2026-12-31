// tools/test/coverage/script-reports.cjs

/**
 * ==============================================================================
 * MODULE: Script Reports
 * DESCRIPTION:
 * Turns what hook.cjs and V8 wrote while one check ran into the units of the
 * repository's sources it executed.
 *
 * FEATURES & RATIONALE:
 * 1. A source is recognized by its text: whole, or, in a text it was assembled
 *    or cut into, by its top-level pieces found word for word. A text a test
 *    altered covers only the pieces it left as they are.
 * 2. A component runs compiled, alone or in the bundle of a page: the map of the
 *    compiler, then that of the bundler, lead back to it (compiled-texts.cjs).
 * 3. Types are blanked, not removed, before Node runs a TypeScript source, so its
 *    offsets still hold: such a file is recognized by its address and its length.
 * 4. A report cut short by the end of its process is counted, never read as
 *    « nothing ran ». A process its parent killed while it wrote is not: without
 *    that report it would have left none at all (hook.cjs).
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { fileURLToPath } = require('node:url');
const { CompiledTexts } = require('./compiled-texts.cjs');
const { scriptPieces } = require('./script-units.cjs');
const { readSource } = require('./sources.cjs');

const REPORT = /^coverage-(\d+)-\d+-(\d+)\.json$/;
const PAGE = /^page-.*\.json$/;
// Enough of a TypeScript source to know its text from another one's.
const START_LENGTH = 24;
// A piece that names its source: whole functions or tables, never `const fs = require(…)`.
const TELLING_LENGTH = 160;

/** Reads a report, also one a check wrote under a umask that leaves its owner no right. */
function readReport(file) {
	fs.chmodSync(file, 0o600);
	return fs.readFileSync(file, 'utf8');
}

const digest = (text) => createHash('sha256').update(text).digest('hex');
const firstLine = (text) =>
	text.slice(0, text.indexOf('\n') === -1 ? undefined : text.indexOf('\n'));

/** How often each character of a text ran: the innermost range that holds it. */
function countsOf(length, functions) {
	const counts = new Uint32Array(length);
	for (const { ranges } of functions)
		for (const { startOffset, endOffset, count } of ranges)
			counts.fill(count, startOffset, endOffset);
	return counts;
}

/** The sources to recognize, and what of them ran. */
class ScriptReader {
	/**
	 * @param {string} root The checkout.
	 * @param {string[]} files The measured sources, repository-relative.
	 */
	constructor(root, files) {
		this.root = root;
		this.sources = files.map((file) => {
			const text = fs.readFileSync(path.join(root, file), 'utf8');
			return { file, text, ...readSource(text, file) };
		});
		this.compiled = new CompiledTexts(this.sources);
		this.byText = Map.groupBy(this.sources, ({ text }) => digest(text));
		this.byFile = new Map(this.sources.map((source) => [source.file, source]));
		this.pieces = new Map();
		// The one source of a piece, or null when several have it.
		this.owners = new Map();
		for (const source of this.sources.filter(({ file }) => !file.endsWith('.svelte')))
			for (const [start, end] of scriptPieces(source.text, source.file)) {
				const line = firstLine(source.text.slice(start, end)).trim();
				if (!this.pieces.has(line)) this.pieces.set(line, []);
				this.pieces.get(line).push({ source, start, end });
				const piece = source.text.slice(start, end);
				this.owners.set(piece, this.owners.has(piece) ? null : source);
			}
		this.places = new Map();
	}

	/**
	 * Where the sources are in a text: `{source, at, start, end}`, start and end in
	 * the source, or `{source, placed}`, which finds a place through a map.
	 */
	placesIn(sha, textOf, address) {
		const whole = this.byText.get(sha);
		if (whole) return whole.map((source) => ({ source, at: 0, start: 0, end: source.text.length }));
		const named = this.compiled.named(address);
		const key = `${sha} ${named?.file}`;
		if (this.places.has(key)) return this.places.get(key);
		const text = textOf();
		const found =
			this.typescript(text, address) ||
			this.compiled.placesIn(sha, text, address) ||
			this.assembled(text, named);
		this.places.set(key, found);
		return found;
	}

	/** The TypeScript source an address names, when its types were blanked in place. */
	typescript(text, address) {
		if (!/^file:.*\.ts$/.test(address)) return null;
		const file = path.relative(this.root, fileURLToPath(address)).split(path.sep).join('/');
		const source = this.byFile.get(file);
		if (!source || !text.startsWith(source.text.slice(0, START_LENGTH))) return null;
		return [{ source, at: 0, start: 0, end: source.text.length }];
	}

	/**
	 * The pieces of sources a text holds word for word. A source counts only when a
	 * piece no other source has is there: a script that opens with the same imports
	 * is not the source. The source the address names counts by any piece: a loader
	 * that adds a line leaves too little of a short file to know it otherwise.
	 */
	assembled(text, named) {
		const found = [];
		const told = new Set([named]);
		let at = 0;
		for (const line of text.split('\n')) {
			const key = line.trim().replace(/^export (?:default )?/, '');
			const from = at + line.indexOf(key);
			for (const { source, start, end } of this.pieces.get(key) || [])
				if (text.startsWith(source.text.slice(start, end), from)) {
					found.push({ source, at: from, start, end });
					const telling = end - start >= TELLING_LENGTH;
					if (telling && this.owners.get(source.text.slice(start, end))) told.add(source);
				}
			at += line.length + 1;
		}
		return found.filter(({ source }) => told.has(source));
	}

	/** Adds what one script executed to the units known to run. */
	add(ran, places, functions) {
		// The later reports of one process name only the functions that ran since.
		const length = Math.max(...functions.map(({ ranges }) => ranges[0].endOffset));
		if (places.length === 0) return;
		const counts = countsOf(length, functions);
		for (const { source, at, start, end, placed } of places) {
			const inPiece = (offset) =>
				offset < start || offset >= end ? 0 : (counts[offset - start + at] ?? 0);
			const byMap = (offset) =>
				Math.max(0, ...placed(offset, source.units.ends.get(offset)).map((to) => counts[to] ?? 0));
			const count = placed ? byMap : inPiece;
			const known = ran.get(source.file) || {
				lines: new Set(),
				functions: new Set(),
				branches: new Set()
			};
			ran.set(source.file, known);
			const { lines, functions: own, branches } = source.units;
			lines.forEach(([, offsets], index) => offsets.some(count) && known.lines.add(index));
			own.forEach(([, offset], index) => count(offset) && known.functions.add(index));
			branches.forEach(([, way], index) => {
				if (typeof way === 'number' ? count(way) : count(way.of) > count(way.past))
					known.branches.add(index);
			});
		}
	}

	/**
	 * Reads the folder of one check.
	 * @param {string} folder The NODE_V8_COVERAGE of the check.
	 * @returns {{ran: Map<string, {lines: Set<number>, functions: Set<number>, branches: Set<number>}>, cut: number}}
	 *   What ran of each source, and how many reports were cut short.
	 */
	read(folder) {
		const ran = new Map();
		const names = fs.existsSync(folder) ? fs.readdirSync(folder) : [];
		let cut = 0;
		for (const name of names) {
			const process = REPORT.exec(name);
			if (!process && !PAGE.test(name)) continue;
			let result;
			try {
				({ result } = JSON.parse(readReport(path.join(folder, name))));
			} catch (error) {
				if (!(error instanceof SyntaxError)) throw error;
				if (!process || !names.includes(`writing-${process[1]}-${process[2]}`)) cut += 1;
				continue;
			}
			const texts = process ? this.textsOf(folder, process) : null;
			for (const { scriptId, text, url, functions } of result) {
				const sha = texts ? texts.get(scriptId) || this.shaAt(url) : text;
				if (!sha) continue;
				const textOf = () => readReport(path.join(folder, 'texts', sha));
				this.add(ran, this.placesIn(sha, textOf, url), functions);
			}
		}
		return { ran, cut };
	}

	/** The digest of each script of a process, by the number V8 gave it. */
	textsOf(folder, [, pid, thread]) {
		const file = path.join(folder, `scripts-${pid}-${thread}`);
		if (!fs.existsSync(file)) return new Map();
		const rows = readReport(file).split('\n').filter(Boolean);
		return new Map(rows.map((row) => row.split('\t')));
	}

	/** The digest of a script loaded without the hook, when its address is a source of the checkout. */
	shaAt(url) {
		if (!url.startsWith('file:')) return null;
		const file = path.relative(this.root, fileURLToPath(url)).split(path.sep).join('/');
		const source = this.byFile.get(file);
		return source ? digest(source.text) : null;
	}
}

module.exports = { ScriptReader };
