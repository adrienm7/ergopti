// tools/mutation/ahk-statements.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Statement Recorder
 * DESCRIPTION:
 * Writes a copy of an AutoHotkey source whose functions, statements and
 * expressions each report, once a process, that they ran. AutoHotkey has no
 * line hook, so the copy is the only witness of the lines no test reaches.
 *
 * FEATURES & RATIONALE:
 * 1. The places are those a mutant can be woven into (ahk-weave.cjs), so both
 *    tools agree on what a statement is, and what the mutants lack is added:
 *    the entry of a function, « return », « break » and « continue » alone,
 *    and the body of an arrow function written inside an expression.
 * 2. Every edit is an insertion: what the source says is never rewritten, and
 *    an arrow function inside a statement is noted beside that statement.
 * 3. A process writes each place as it meets it. A test may kill the process,
 *    and nothing kept for its end would then be written.
 * ==============================================================================
 */

'use strict';

const { closing, expressionEnd, listFunctions } = require('./ahk-syntax.cjs');
const { listSlots } = require('./ahk-weave.cjs');
const { tokenize } = require('./tokens.cjs');

const RECORDER = 'ErgoptiCoverage';
const JUMPS = /^(?:return|break|continue)$/i;

/** Whether an offset stands inside a function: only there does a statement wait to be run. */
const inside = (functions, offset) =>
	functions.some(({ body, end }) => body <= offset && offset < end);

/** The « return », « break » and « continue » that stand alone on their line. */
function listJumps(tokens, functions) {
	return tokens
		.filter((token, index) => {
			const [before, next] = [tokens[index - 1], tokens[index + 1]];
			// A member or a key can bear one of these names.
			const member = before?.text === '.' || next?.text === ':';
			const alone = !next || next.line > token.line || next.text === '}';
			return token.type === 'name' && JUMPS.test(token.text) && alone && !member;
		})
		.filter(({ start }) => inside(functions, start))
		.map(({ start, end }) => ({ kind: 'jump', start, end }));
}

/** The last token of an arrow function's body: the « : » of a ternary around it ends it. */
function arrowEnd(tokens, first) {
	const last = expressionEnd(tokens, first);
	let open = 0;
	for (let index = first; index <= last; index += 1) {
		const { text } = tokens[index];
		if ('([{'.includes(text)) index = closing(tokens, index);
		else if (text === '?') open += 1;
		else if (text === ':' && --open < 0) return index - 1;
	}
	return last;
}

/** The bodies of the arrow functions no name of the file defines. */
function listArrows(tokens, functions) {
	const named = new Set(functions.filter(({ arrow }) => arrow).map(({ body }) => body));
	return tokens.flatMap((token, index) => {
		if (token.text !== '=>' || named.has(token.end)) return [];
		const last = arrowEnd(tokens, index + 1);
		if (last === -1) return [];
		return [{ kind: 'arrow', start: tokens[index + 1].start, end: tokens[last].end }];
	});
}

/**
 * Lists what can run in a source file.
 * @param {string} source File text.
 * @returns {{kind: 'entry'|'statement'|'expression'|'jump'|'arrow'|'hotkey'|'criterion', start: number, end: number, line: number}[]}
 *   In the order of the file. An entry is a function with a block: an arrow
 *   function is its one expression.
 */
function listPlaces(source) {
	const tokens = tokenize(source, 'ahk');
	const functions = listFunctions(source);
	const entries = functions
		.filter(({ arrow }) => !arrow)
		.map(({ start, body, name }) => ({ kind: 'entry', start, end: body, name }));
	const places = [
		...entries,
		...listSlots(source),
		...listJumps(tokens, functions),
		...listArrows(tokens, functions),
		...listHotkeys(source, tokens, functions),
		...listCriteria(tokens)
	].sort((left, right) => left.start - right.start || right.end - left.end);
	let line = 1;
	let at = 0;
	for (const place of places) {
		line += source.slice(at, place.start).split('\n').length - 1;
		at = place.start;
		place.line = line;
	}
	return places;
}

/**
 * What the hotkeys written in the file run: their block, read as that of a function,
 * or the one expression on their line.
 */
function listHotkeys(source, tokens, functions) {
	return tokens.flatMap((token, index) => {
		const next = tokens[index + 1];
		if (token.text !== ':' || next?.text !== ':' || next.start !== token.end) return [];
		if (inside(functions, token.start)) return [];
		const first = tokens[index + 2];
		const label = source.slice(source.lastIndexOf('\n', token.start) + 1, next.end).trim();
		if (!first || first.line > next.line + 1) return [];
		const last = expressionEnd(tokens, index + 2);
		if (first.text === '{') {
			const opening = 'F() ';
			const block = source.slice(first.start, tokens[last].end);
			return listPlaces(`${opening}${block}`).map((place) => ({
				...place,
				...(place.start === 0 && { name: label }),
				start: Math.max(0, place.start - opening.length) + first.start,
				end: place.end - opening.length + first.start
			}));
		}
		// Another hotkey sharing the next block, a key remapped to another, or a command.
		if (first.line > next.line || tokens[index + 3]?.text !== '(') return [];
		return [{ kind: 'hotkey', start: first.start, end: tokens[last].end, name: label }];
	});
}

/**
 * The criteria of the « #HotIf » lines. AutoHotkey tells two criteria apart by their
 * text, and a place's number makes each its own: a criterion another script names by
 * that text cannot be a place (numberPlaces, ahk-line-coverage.cjs).
 */
function listCriteria(tokens) {
	return tokens.flatMap((token, index) => {
		const [name, first] = [tokens[index + 1], tokens[index + 2]];
		if (token.text !== '#' || !/^hotif$/i.test(name?.text) || first?.line !== name.line) return [];
		// The « * » of a hotkey on the next line continues nothing: a directive ends
		// with its line, unless a bracket is still open there.
		let depth = 0;
		const next = tokens.findIndex((other, at) => {
			if (at <= index) return false;
			if (depth === 0 && other.line > tokens[at - 1].line) return true;
			if (['(', '[', '{'].includes(other.text)) depth += 1;
			else if ([')', ']', '}'].includes(other.text)) depth -= 1;
			return false;
		});
		const last = (next === -1 ? tokens.length : next) - 1;
		// Written over several lines, the bracket stays alone on its own, as a script
		// that reads the source finds it.
		const [from, to] =
			tokens[index + 3]?.line > first.line ? [index + 3, last - 1] : [index + 2, last];
		return [{ kind: 'criterion', start: tokens[from].start, end: tokens[to].end }];
	});
}

/** What is inserted before and after a place. */
function wrapping({ kind }, id) {
	const met = `${RECORDER}.At(${id})`;
	if (kind === 'entry') return { after: `\n${met}\n` };
	if (kind === 'hotkey') return { before: `${met}, `, after: '' };
	if (kind === 'criterion') return { before: `(${met}, (`, after: '))' };
	if (kind === 'expression' || kind === 'arrow') return { before: ` (${met}, (`, after: '\n))' };
	// A bare block after a line « Fn(A, B) » would make it the definition of a function.
	// Indented, since a script that reads the source takes a call at the margin for one too.
	return { before: `\nswitch 1 {\ncase 1:\n${met}\n\t`, after: '\n}\n' };
}

/**
 * Makes every place of a source report that it ran.
 * @param {string} source File text.
 * @param {object[]} places Its places, from listPlaces.
 * @param {number} first The number of the first of them; the others follow.
 * @param {string} include The line that brings the recorder.
 * @returns {string} The reporting source.
 */
function recordPlaces(source, places, first, include) {
	if (places.length === 0) return source;
	const inserted = places.flatMap((place, index) => {
		const { before, after } = wrapping(place, first + index);
		// At one offset, the inner place closes first, then the outer one, then the next opens.
		const close = { at: place.end, opens: 0, depth: -place.start, text: after };
		return before
			? [{ at: place.start, opens: 1, depth: -place.end, text: before }, close]
			: [close];
	});
	inserted.sort((a, b) => a.at - b.at || a.opens - b.opens || a.depth - b.depth);
	const pieces = [];
	let at = 0;
	for (const { at: next, text } of inserted) {
		pieces.push(source.slice(at, next), text);
		at = next;
	}
	return `${pieces.join('')}${source.slice(at)}\n${include}\n`;
}

/**
 * The script every reporting source includes.
 * @param {string} folder Windows path of the folder the processes write in.
 * @returns {string} Its text: a fixture can answer the calls of Windows itself, so it
 *   asks which writer is still the built-in one.
 */
function recorderScript(folder) {
	return [
		`class ${RECORDER} {`,
		// Two desktops give their windows the same numbers: chance tells their logs apart. A
		// variable, since a fixture can answer any call before the recorder has started.
		`\tstatic Seen := Map(), Log := "${folder}\\" . A_ScriptHwnd . "-" . Random(1, 2 ** 62) . ".txt"`,
		'\tstatic At(CoverageId) {',
		'\t\tif this.Seen.Has(CoverageId)',
		'\t\t\treturn',
		'\t\tthis.Seen[CoverageId] := true',
		'\t\tCoverageError := A_LastError, CoverageAppend := FileAppend, CoverageOpen := FileOpen',
		'\t\tif CoverageAppend.IsBuiltIn',
		'\t\t\tCoverageAppend(CoverageId . "`n", this.Log, "UTF-8-RAW")',
		'\t\telse if CoverageOpen.IsBuiltIn',
		'\t\t\tCoverageOpen(this.Log, "a", "UTF-8-RAW").Write(CoverageId . "`n")',
		'\t\telse',
		'\t\t\tthrow Error("A fixture that replaces both FileAppend and FileOpen hides what it runs.")',
		'\t\tA_LastError := CoverageError',
		'\t}',
		'}',
		''
	].join('\n');
}

module.exports = { listPlaces, recordPlaces, RECORDER, recorderScript };
