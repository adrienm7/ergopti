// tools/mutation/ahk-kill-state.cjs

/**
 * ==============================================================================
 * MODULE: What A Windows Kill Depends On
 * DESCRIPTION:
 * Tells the state of the code a test needs to fail as it did, so that a kill lasts
 * while that code stays the same, whatever else a merge brings.
 *
 * FEATURES & RATIONALE:
 * 1. The state of a test file with all that runs beside it changes at nearly every
 *    merge: one helper of the framework is enough to change it for all the tests. A
 *    survivor needs that whole state. A kill only needs the test, what it names,
 *    what this names in turn, and what stands in the tests for a part of the driver.
 * 2. It is told by top-level definition and not by file: test files use each other's
 *    helpers, so that by file nearly every one would need most of the suite.
 * 3. A test may run a child script of its own, which it only names in a text: a
 *    statement also depends on every fixture whose file name stands in it.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { tokenize } = require('./tokens.cjs');

// What registers a test: another test of a helper's file is no part of the helper.
const REGISTERS = 'test';
// What follows a name something is given to.
const GIVEN = new Set([':=', '.', '[']);
const FILE_NAME = /[\w-]+(?:\.[\w-]+)*\.(?:ahk|ps1|json|toml|tsv|txt|cs|js|html)\b/gi;
const INCLUDED = /^\s*#Include (?:\*i )?["']?([^"'\s;]+)/gim;
const digest = (value) => createHash('sha256').update(value).digest('hex');
const withoutIncludes = (text) => text.replace(/^#Include .*\r?\n?/gim, '');

/** Whether a path from tests/ is a test file, in the driver or beside its module. */
const isTest = (file) => /^(?:unit|meta)\/|\/tests\/windows\/unit\//.test(file);

/** Whether a name is that of a member: a dot with a blank after it joins two texts. */
function isMember(tokens, index) {
	const previous = tokens[index - 1];
	return previous?.text === '.' && previous.end === tokens[index].start;
}

/**
 * Reads the state of the fixtures a text names, and of those they include in turn.
 * @param {Map<string, string[]>} fixtures The texts of the fixtures of each file name, in lower case.
 * @returns {(text: string) => string} The state, empty for a text that names none.
 */
function fixtureStates(fixtures) {
	const namesIn = new Map();
	const known = (texts) =>
		texts.map((name) => name.toLowerCase()).filter((name) => fixtures.has(name));
	// A comment names files too, and needs none of them.
	const namesOf = (text) => known(text.replace(/^\s*;.*$/gm, '').match(FILE_NAME) || []);
	const included = (text) =>
		known([...text.matchAll(INCLUDED)].map(([, target]) => target.split(/[\\/]/).at(-1)));
	const inside = (name) => {
		if (!namesIn.has(name)) namesIn.set(name, fixtures.get(name).flatMap(included));
		return namesIn.get(name);
	};
	const states = new Map();
	const stateOf = (name) => {
		if (!states.has(name)) states.set(name, digest(fixtures.get(name).join('\0')));
		return states.get(name);
	};
	return (text) => {
		const wanted = new Set(namesOf(text));
		for (const name of wanted) for (const other of inside(name)) wanted.add(other);
		return [...wanted].sort().map(stateOf).join();
	};
}

/** The indexes of the tokens that open a statement at column 0, outside every block. */
function openings(source, tokens) {
	const found = [];
	let depth = 0;
	tokens.forEach(({ text, type, start }, index) => {
		if (type === 'operator' && '([{'.includes(text)) depth += 1;
		else if (type === 'operator' && ')]}'.includes(text)) depth -= 1;
		else if (type === 'name' && depth === 0) {
			const before = source.slice(source.lastIndexOf('\n', start - 1) + 1, start);
			if (/^\uFEFF?$/.test(before)) found.push(index);
		}
	});
	return found;
}

/** Whether the parentheses opening at an index are followed by a function body. */
function isDefinition(tokens, open) {
	let depth = 0;
	for (let index = open; index < tokens.length; index += 1) {
		if (tokens[index].text === '(') depth += 1;
		else if (tokens[index].text === ')') depth -= 1;
		if (depth === 0) return ['{', '=>'].includes(tokens[index + 1]?.text);
	}
	return false;
}

/** What a top-level statement is, and the names it gives something to. */
function readStatement(tokens, first, last) {
	const [name, next] = [tokens[first].text.toLowerCase(), tokens[first + 1]];
	if (name === 'class') return { kind: 'definition', defines: [next?.text.toLowerCase()] };
	if (next?.text === '(' && isDefinition(tokens, first + 1))
		return { kind: 'definition', defines: [name] };
	if (next?.text === '(' && name === REGISTERS) return { kind: 'test', defines: [] };
	const given = (index) =>
		tokens[index].type === 'name' &&
		(name === 'global' || GIVEN.has(tokens[index + 1]?.text)) &&
		!isMember(tokens, index);
	const defines = [];
	for (let index = first; index < last; index += 1)
		if (given(index)) defines.push(tokens[index].text.toLowerCase());
	return { kind: 'load', defines };
}

/**
 * Splits a file into its top-level statements; every line is in one of them.
 * @param {string} source File text.
 * @param {(text: string) => string} [fixturesOf] The state of the fixtures a text names.
 * @returns {{kind: 'definition'|'test'|'load', defines: string[], uses: Set<string>, state: string}[]}
 *   What each one is (« load » for what runs as the file loads), the names it defines or
 *   gives something to, those it uses, and its state.
 */
function splitStatements(source, fixturesOf = () => '') {
	const tokens = tokenize(source, 'ahk');
	const starts = openings(source, tokens);
	const at = (index) => (index < tokens.length ? tokens[index].start : source.length);
	const stateOf = (text) => digest(withoutIncludes(text) + fixturesOf(withoutIncludes(text)));
	const head = source.slice(0, at(starts[0] ?? tokens.length));
	const opening = {
		kind: 'load',
		defines: [],
		uses: new Set(),
		state: stateOf(head)
	};
	return [
		opening,
		...starts.map((first, index) => {
			const last = starts[index + 1] ?? tokens.length;
			const uses = new Set();
			for (let use = first; use < last; use += 1)
				if (tokens[use].type === 'name' && !isMember(tokens, use))
					uses.add(tokens[use].text.toLowerCase());
			const state = stateOf(source.slice(at(first), at(last)));
			return { ...readStatement(tokens, first, last), uses, state };
		})
	];
}

/**
 * Reads what the kills of a suite depend on.
 * @param {Map<string, string>} texts Every file the runner includes, by its path below tests/;
 *   those of the driver start with « ../ », as do the tests their modules keep.
 * @param {string} runner The file that starts the tests; what only it names decides no test.
 * @param {string[]} always The test files every runner keeps, for the driver.
 * @param {Map<string, string[]>} fixtures The texts of the fixtures of each file name, in lower case.
 * @returns {(file: string) => string} The state of a test file, by its path below tests/.
 */
function killStates(texts, runner, always, fixtures) {
	const isDriver = (file) => file.startsWith('../') && !isTest(file);
	const fixturesOf = fixtureStates(fixtures);
	const files = new Map(
		[...texts].map(([file, text]) => [
			file,
			splitStatements(text, isDriver(file) || file === runner ? undefined : fixturesOf)
		])
	);
	const driver = [];
	const owned = [];
	for (const [file, statements] of files) (isDriver(file) ? driver : owned).push(...statements);
	// A helper that sets a variable of the driver does not own it.
	const shipped = new Set(driver.flatMap(({ defines }) => defines));
	const owners = new Map();
	for (const statement of owned)
		for (const name of statement.defines)
			if (!shipped.has(name)) owners.set(name, [...(owners.get(name) || []), statement]);
	/** Every statement some of them need, themselves included. */
	const reach = (first) => {
		const wanted = new Set(first);
		for (const { uses } of wanted)
			for (const name of uses) for (const other of owners.get(name) || []) wanted.add(other);
		return wanted;
	};
	const loading = always.flatMap((file) => files.get(file).filter(({ kind }) => kind === 'load'));
	const standing = driver.flatMap(({ uses }) =>
		[...uses].flatMap((name) => owners.get(name) || [])
	);
	const shared = [...reach([...loading, ...standing])];
	const started = files.get(runner).map(({ state }) => state);
	const known = new Map();
	return (file) => {
		if (!known.has(file)) {
			const needed = [...reach([...files.get(file), ...shared])].map(({ state }) => state);
			known.set(file, digest([...new Set([...started, ...needed])].sort().join()));
		}
		return known.get(file);
	};
}

module.exports = { isDefinition, isMember, isTest, killStates, splitStatements };
