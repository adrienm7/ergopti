// tools/mutation/ahk-weave.cjs

/**
 * ==============================================================================
 * MODULE: Woven AutoHotkey Mutants
 * DESCRIPTION:
 * Writes many mutants of one source file into one script: each changed
 * expression or statement stands beside the original, and a number says which
 * one runs. Loading the script costs far more than the tests of a mutant, so
 * one load then judges them all.
 *
 * FEATURES & RATIONALE:
 * 1. Only whole expressions and whole statements inside a function body are
 *    woven. What runs once or as the script loads (static values, defaults,
 *    top-level code) is left to a process of its own.
 * 2. Each woven place also notes that it was evaluated: a test that does not
 *    evaluate it cannot kill its mutants.
 * 3. The number also comes from a file the script includes (ahk-child.cjs), so a
 *    child process a test starts from the same source runs the same mutant.
 * ==============================================================================
 */

'use strict';

const { TOLD } = require('./ahk-child.cjs');
const { tokenize } = require('./tokens.cjs');
const { CLOSERS, closing, expressionEnd, headEnd, listFunctions } = require('./ahk-syntax.cjs');

const SWITCH = 'MutationSwitch';
// AutoHotkey refuses a logical line of 16,384 characters.
const LONGEST = 12000;
// What choosing one variant adds to its text.
const CHOICE = 40;
const LOOP_COMMANDS = /^(?:parse|files|reg|read)$/i;

/** Whether a comma, outside every bracket, parts what stands between two tokens. */
const hasComma = (tokens, first, last) => expressionEnd(tokens, first) < last;

/**
 * Reads the statements of a function body and collects the places a mutant can be woven.
 * A function is only read once its last brace is found: inside it every bracket is
 * closed, and a token follows each statement.
 */
class Reader {
	constructor(tokens, definitions) {
		this.tokens = tokens;
		this.definitions = definitions;
		this.slots = [];
	}

	add(kind, first, last) {
		// Text written before its « ( » would leave a section no longer opening its line.
		if (this.tokens[first].type === 'section') return;
		if (kind === 'expression' && hasComma(this.tokens, first, last)) return;
		this.slots.push({ kind, start: this.tokens[first].start, end: this.tokens[last].end });
	}

	/** An expression after a keyword; returns the index after it. */
	head(first) {
		const last = headEnd(this.tokens, first);
		this.add('expression', first, last);
		return last + 1;
	}

	/** An expression up to the end of its statement; returns the index after it. */
	value(first) {
		const last = this.statementEnd(first);
		this.add('expression', first, last);
		return last + 1;
	}

	/** The last token of the statement starting at an index: commas join its parts. */
	statementEnd(first) {
		let last = expressionEnd(this.tokens, first);
		while (this.tokens[last + 1]?.text === ',') last = expressionEnd(this.tokens, last + 2);
		return last;
	}

	/** Skips to the token after the first one with a text met outside brackets. */
	after(first, text) {
		let index = first;
		while (this.tokens[index].text.toLowerCase() !== text) index = closing(this.tokens, index) + 1;
		return index + 1;
	}

	/** The value of a single declared name; a static one is set only once. */
	declaration(index) {
		const end = this.statementEnd(index);
		const single = this.tokens[index + 2].text === ':=' && !hasComma(this.tokens, index, end);
		if (single && !/^static$/i.test(this.tokens[index].text))
			this.add('expression', index + 3, end);
		return end + 1;
	}

	/** The count of a loop; its file, text and registry forms are commands, not expressions. */
	loop(first) {
		if (!LOOP_COMMANDS.test(this.tokens[first].text)) return this.head(first);
		return headEnd(this.tokens, first) + 1;
	}

	/** An expression a keyword may be followed by on its line. */
	optional(index, read) {
		const [{ line }, next] = [this.tokens[index], this.tokens[index + 1]];
		return next.line === line && next.text !== '{' ? read(index + 1) : index + 1;
	}

	/** Reads one statement and returns the index after it. */
	statement(index) {
		const { text, start } = this.tokens[index];
		if (this.definitions.has(start)) return this.definition(this.definitions.get(start));
		const read = READERS.get(text.toLowerCase());
		return read ? read(this, index) : this.plain(index);
	}

	/** A statement no keyword opens; returns the index after it. */
	plain(index) {
		const last = this.statementEnd(index);
		this.add('statement', index, last);
		return last + 1;
	}

	/** Reads one function; returns the index after it. */
	definition({ body, end, arrow }) {
		const first = this.tokens.findIndex((token) => token.start >= body);
		// A line starting with a comma may follow it: a hotkey, for one.
		if (arrow)
			this.add(
				'expression',
				first,
				this.tokens.findIndex((token) => token.end === end)
			);
		else for (let index = first; this.tokens[index].end < end; ) index = this.statement(index);
		return this.tokens.findIndex((token) => token.start >= end);
	}
}

/** How the statement each keyword opens is read; the others are whole statements. */
const READERS = new Map([
	...['{', '}', 'else', 'try', 'finally'].map((word) => [word, (_, index) => index + 1]),
	...['if', 'while', 'until'].map((word) => [word, (reader, index) => reader.head(index + 1)]),
	...['return', 'throw'].map((word) => [
		word,
		// An object literal may open the value, unlike a block.
		(reader, index) => {
			const [{ line }, next] = [reader.tokens[index], reader.tokens[index + 1]];
			return next.line === line && next.text !== '}' ? reader.value(index + 1) : index + 1;
		}
	]),
	['case', (reader, index) => reader.after(index, ':')],
	[
		'default',
		// AutoHotkey lets a variable have this name.
		(reader, index) => (reader.tokens[index + 1].text === ':' ? index + 2 : reader.plain(index))
	],
	...['break', 'continue', 'goto'].map((word) => [
		word,
		(reader, index) => reader.statementEnd(index) + 1
	]),
	...['local', 'global', 'static'].map((word) => [
		word,
		(reader, index) => reader.optional(index, () => reader.declaration(index))
	]),
	['switch', (reader, index) => reader.optional(index, (next) => reader.head(next))],
	['for', (reader, index) => reader.head(reader.after(index, 'in'))],
	['loop', (reader, index) => reader.optional(index, (next) => reader.loop(next))],
	['catch', (reader, index) => headEnd(reader.tokens, index) + 1]
]);

/**
 * Lists the expressions and statements of a source file a mutant can be woven into.
 * @param {string} source File text.
 * @returns {{kind: 'expression'|'statement', start: number, end: number}[]}
 */
function listSlots(source) {
	const tokens = tokenize(source, 'ahk');
	const functions = listFunctions(source);
	const reader = new Reader(tokens, new Map(functions.map((entry) => [entry.start, entry])));
	// A function inside another is read as part of it.
	const outer = functions.filter(
		(inner) => !functions.some((other) => other.start < inner.start && inner.end <= other.end)
	);
	for (const entry of outer) reader.definition(entry);
	return reader.slots;
}

/** The same places, each with the number that tells it from the others. */
const numberedSlots = (source) =>
	listSlots(source).map((slot, index) => ({ ...slot, place: index + 1 }));

/** Whether every bracket and dereference of a text is closed: a cut one would spoil the whole script. */
function isWhole(text) {
	const tokens = tokenize(text, 'ahk');
	const open = [];
	for (const { text: sign } of tokens) {
		if (CLOSERS[sign]) open.push(CLOSERS[sign]);
		else if (')]}'.includes(sign) && open.pop() !== sign) return false;
	}
	return open.length === 0 && tokens.filter(({ text: sign }) => sign === '%').length % 2 === 0;
}

/** Whether a mutant leaves a fragment no script loads with: part of a statement, or a spread turned into a sum. */
function cutsStatement(slot, mutant, source) {
	if (/^(?:statement|assignment)$/.test(mutant.operator))
		return mutant.start !== slot.start || mutant.end !== slot.end;
	return mutant.operator === 'arithmetic' && /^\s*[)\],]/.test(source.slice(mutant.end));
}

/** The text of one slot holding its original and every variant, and noting that it runs. */
function slotText({ kind, place }, original, variants) {
	const met = `${SWITCH}.Met[${place}] := true`;
	const on = (number) => `${SWITCH}.On = ${number}`;
	// A line starting with « ( » would open a continuation section.
	if (kind === 'expression') {
		const choices = variants.map(({ number, text }) => `${on(number)} ? (${text}\n)\n: `);
		return ` (${met}, ${choices.join('')}(${original}\n))`;
	}
	const branches = variants.map(({ number, text }) => `if (${on(number)}) {\n${text}\n}\nelse `);
	// A bare block after a line « Fn(A, B) » would make it the definition of a function.
	return `\nswitch 1 {\ncase 1:\n${met}\n${branches.join('')}{\n${original}\n}\n}\n`;
}

/** The slot holding a mutant whole. */
const slotOf = (slots, mutant) =>
	slots.find(({ start, end }) => start <= mutant.start && mutant.end <= end);

/** Gives each mutant its slot, and sorts out those no slot takes. */
function placeMutants(source, mutants, slots) {
	const placed = { woven: [], full: [], apart: [], places: new Map() };
	mutants.forEach((mutant, index) => {
		const slot = slotOf(slots, mutant);
		if (!slot) return placed.apart.push(index);
		const text =
			source.slice(slot.start, mutant.start) +
			mutant.replacement +
			source.slice(mutant.end, slot.end);
		// The whole statement removed leaves an empty branch; an expression needs a value.
		const empty = slot.kind === 'expression' && text.trim() === '';
		if (empty || !isWhole(text) || cutsStatement(slot, mutant, source))
			return placed.apart.push(index);
		if (slot.size + text.length > LONGEST) return placed.full.push(index);
		slot.size += text.length + CHOICE;
		slot.variants.push({ number: index + 1, text });
		placed.places.set(index, slot.place);
		return placed.woven.push(index);
	});
	return placed;
}

/**
 * Weaves mutants of one source file into it.
 * @param {string} source File text.
 * @param {object[]} mutants Its mutants; the number of each is its index plus one.
 * @param {string} include The line that brings what a child script is told.
 * @param {Set<number>} [noted] Places to note although none of these mutants is there.
 * @returns {{text: string, woven: number[], full: number[], apart: number[], places: Map<number, number>, owners: number[][]}}
 *   places gives the place of each woven mutant, the same for every script of a
 *   source. The script, and the indexes it holds, those a further script may hold, and
 *   those only a process of their own can judge. owners[i] lists the mutants
 *   on line i + 1 of the script, to find the one it refuses to load for.
 */
function weave(source, mutants, include, noted = new Set()) {
	const slots = numberedSlots(source).map((slot) => ({ ...slot, variants: [], size: 0 }));
	const placed = placeMutants(source, mutants, slots);
	const pieces = [];
	const owners = [];
	let at = 0;
	let line = 0;
	const push = (piece) => {
		pieces.push(piece);
		line += piece.split('\n').length - 1;
	};
	const used = ({ variants, place }) => variants.length > 0 || noted.has(place);
	for (const slot of slots.filter(used)) {
		push(source.slice(at, slot.start));
		const first = line;
		push(slotText(slot, source.slice(slot.start, slot.end), slot.variants));
		for (let owned = first; owned <= line; owned += 1)
			owners[owned] = [...(owners[owned] || []), ...slot.variants.map(({ number }) => number - 1)];
		at = slot.end;
	}
	const told = [
		'static __New() {',
		`\t\tif ${TOLD}.Log == ""`,
		'\t\t\treturn',
		// A fixture may answer these itself, and would then hide that it loads the source.
		'\t\tAppend := FileAppend, Open := FileOpen',
		'\t\tif Append.IsBuiltIn',
		`\t\t\tAppend("x", ${TOLD}.Log)`,
		'\t\telse if Open.IsBuiltIn',
		`\t\t\tOpen(${TOLD}.Log, "a").Write("x")`,
		'\t\telse',
		'\t\t\tthrow Error("A fixture that replaces both FileAppend and FileOpen hides what it loads.")',
		'\t}'
	].join('\n');
	const own = `${include}\nclass ${SWITCH} {\n\tstatic On := ${TOLD}.Mutant, Met := Map()\n\t${told}\n}\n`;
	return { text: `${pieces.join('')}${source.slice(at)}\n${own}`, ...placed, owners };
}

/**
 * Finds the place of a mutant without weaving it.
 * @param {string} source File text.
 * @returns {(mutant: {start: number, end: number}) => number|undefined} The number « weave »
 *   gives its place, or nothing for a mutant outside every one.
 */
function placeFinder(source) {
	const slots = numberedSlots(source);
	return (mutant) => slotOf(slots, mutant)?.place;
}

module.exports = { listSlots, placeFinder, SWITCH, weave };
