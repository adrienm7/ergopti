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
 * 4. Reading a name gives it nothing. Taken for a definition, « in [ » or « Row[1] »
 *    in one table of cases tied every test with such a word to that table, and a new
 *    row ended all the kept kills of a module. What an earlier tool kept still names
 *    the state it read that way: it is told too, so the cache can carry it over.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { opensLine } = require('./ahk-syntax.cjs');
const { fixtureStates } = require('./fixtures.cjs');
const { memo } = require('./memo.cjs');
const { tokenize } = require('./tokens.cjs');

// What registers a test: another test of a helper's file is no part of the helper.
const REGISTERS = 'test';
// What gives a value to the name or the member before it, or to the name after it.
const ASSIGNS = new Set([
	':=',
	'+=',
	'-=',
	'*=',
	'/=',
	'//=',
	'.=',
	'|=',
	'&=',
	'^=',
	'>>=',
	'<<=',
	'>>>=',
	'??='
]);
const STEPS = new Set(['++', '--']);
// The one method that leaves what it is called on as it was, and is called as a file loads.
const HARMLESS = 'bind';
// AutoHotkey lets no variable have these names.
const RESERVED = new Set(
	(
		'as and contains false in is isset not or super true unset break case catch continue else ' +
		'finally for global goto if local loop return static switch throw try until while'
	).split(' ')
);
// What followed a name something was given to, for an earlier tool.
const FORMERLY_GIVEN = new Set([':=', '.', '[']);
const LABEL_LENGTH = 90;
// A comment, taken whole, names no file; else the name of one.
const FILE_NAME = /^\s*;.*$|[\w-]+(?:\.[\w-]+)*\.(?:ahk|ps1|json|toml|tsv|txt|cs|js|html)\b/gim;
const digest = (value) => createHash('sha256').update(value).digest('hex');
const withoutIncludes = (text) => text.replace(/^#Include .*\r?\n?/gim, '');

/** Whether a path from tests/ is a test file, in the driver or beside its module. */
const isTest = (file) => /^(?:unit|meta)\/|\/tests\/windows\/unit\//.test(file);

/** Whether a name is that of a member: a dot with a blank after it joins two texts. */
function isMember(tokens, index) {
	const previous = tokens[index - 1];
	return previous?.text === '.' && previous.end === tokens[index].start;
}

/** The names of files a text of the suite holds. */
const namesInTest = (text) => text.match(FILE_NAME) || [];

/** The indexes of the tokens that open a statement at column 0, outside every block. */
function openings(source, tokens) {
	const found = [];
	let depth = 0;
	tokens.forEach(({ text, type, start }, index) => {
		if (type === 'operator' && '([{'.includes(text)) depth += 1;
		else if (type === 'operator' && ')]}'.includes(text)) depth -= 1;
		else if (type === 'name' && depth === 0 && opensLine(source, start)) found.push(index);
	});
	return found;
}

/** The index of the token that closes the bracket at an index; the last one when nothing does. */
function closing(tokens, open) {
	let depth = 0;
	for (let index = open; index < tokens.length; index += 1) {
		const { text, type } = tokens[index];
		if (type === 'operator' && '([{'.includes(text)) depth += 1;
		else if (type === 'operator' && ')]}'.includes(text)) depth -= 1;
		if (depth === 0) return index;
	}
	return tokens.length - 1;
}

/** Whether the parentheses opening at an index are followed by a function body. */
const isDefinition = (tokens, open) =>
	['{', '=>'].includes(tokens[closing(tokens, open) + 1]?.text);

/**
 * Whether a name is given something: a value, for itself or a member, or the call of a
 * method, which may change what it holds. Read or joined to a text, it is not.
 */
function isGiven(tokens, index) {
	const { line } = tokens[index];
	const isStep = (token) => STEPS.has(token?.text) && token.line === line;
	if (isStep(tokens[index - 1])) return true;
	const touching = (at, sign) =>
		tokens[at]?.text === sign && tokens[at].start === tokens[at - 1].end;
	let at = index + 1;
	while (touching(at, '.') || touching(at, '[')) {
		const isMethod = tokens[at].text === '.';
		const method = isMethod ? tokens[at + 1]?.text.toLowerCase() : null;
		at = isMethod ? at + 2 : closing(tokens, at) + 1;
		if (!touching(at, '(')) continue;
		if (method !== HARMLESS) return true;
		at = closing(tokens, at) + 1;
	}
	return ASSIGNS.has(tokens[at]?.text) || isStep(tokens[at]);
}

/** The indexes of the names a « global » statement declares: its first word and those after its commas. */
function declared(tokens, first, last) {
	const found = new Set([first + 1]);
	let index = first + 1;
	while (index < last) {
		if (tokens[index].text === ',') found.add(index + 1);
		index = '([{'.includes(tokens[index].text) ? closing(tokens, index) + 1 : index + 1;
	}
	return found;
}

/** The names a statement running at load gives something to, now and as an earlier tool read them. */
function readGiven(tokens, first, last) {
	const isGlobal = tokens[first].text.toLowerCase() === 'global';
	const names = isGlobal ? declared(tokens, first, last) : new Set();
	const [defines, formerly] = [[], []];
	for (let index = first; index < last; index += 1) {
		if (tokens[index].type !== 'name' || isMember(tokens, index)) continue;
		const name = tokens[index].text.toLowerCase();
		if (isGlobal || FORMERLY_GIVEN.has(tokens[index + 1]?.text)) formerly.push(name);
		if (!RESERVED.has(name) && (names.has(index) || isGiven(tokens, index))) defines.push(name);
	}
	return { defines, formerly };
}

/** What a top-level statement is, and the names it gives something to. */
function readStatement(tokens, first, last) {
	const [name, next] = [tokens[first].text.toLowerCase(), tokens[first + 1]];
	const defining = (...defines) => ({ loads: false, defines, formerly: defines });
	if (name === 'class') return defining(next?.text.toLowerCase());
	if (next?.text === '(' && isDefinition(tokens, first + 1)) return defining(name);
	if (next?.text === '(' && name === REGISTERS) return defining();
	return { loads: true, ...readGiven(tokens, first, last) };
}

/**
 * Splits a file into its top-level statements; every line is in one of them.
 * @param {string} source File text.
 * @param {(text: string) => string} [fixturesOf] The state of the fixtures a text names.
 * @returns {{loads: boolean, defines: string[], formerly: string[], uses: Set<string>, state: string, label: string}[]}
 *   Whether each one runs as the file loads, unlike a definition or a test, the names it
 *   defines or gives something to, now and for an earlier tool, those it uses, its state,
 *   and its first line.
 */
function splitStatements(source, fixturesOf = () => '') {
	const tokens = tokenize(source, 'ahk');
	const starts = openings(source, tokens);
	const at = (index) => (index < tokens.length ? tokens[index].start : source.length);
	const stateOf = (text) => digest(withoutIncludes(text) + fixturesOf(withoutIncludes(text)));
	const head = source.slice(0, at(starts[0] ?? tokens.length));
	const opening = {
		loads: true,
		defines: [],
		formerly: [],
		uses: new Set(),
		state: stateOf(head),
		label: 'its first lines'
	};
	return [
		opening,
		...starts.map((first, index) => {
			const last = starts[index + 1] ?? tokens.length;
			const uses = new Set();
			for (let use = first; use < last; use += 1)
				if (tokens[use].type === 'name' && !isMember(tokens, use))
					uses.add(tokens[use].text.toLowerCase());
			const text = source.slice(at(first), at(last));
			const label = text.split('\n', 1)[0].trim().slice(0, LABEL_LENGTH);
			return { ...readStatement(tokens, first, last), uses, state: stateOf(text), label };
		})
	];
}

/**
 * Follows what the statements of a suite need.
 * @param {Map<string, object[]>} files The statements of each file.
 * @param {(file: string) => boolean} isDriver Whether a file is one of the driver.
 * @param {string} runner The file that starts the tests.
 * @param {string[]} always The test files every runner keeps.
 * @param {'defines'|'formerly'} names Which reading of the names given.
 * @returns {{shared: object[], own: (file: string) => object[]}} The statements every
 *   kill needs, and those a test file needs besides.
 */
function followNames(files, isDriver, runner, always, names) {
	const driver = [];
	const owned = [];
	for (const [file, statements] of files) (isDriver(file) ? driver : owned).push(...statements);
	// A helper that sets a variable of the driver does not own it.
	const shipped = new Set(driver.flatMap((statement) => statement[names]));
	const owners = new Map();
	for (const statement of owned)
		for (const name of statement[names])
			if (!shipped.has(name)) owners.set(name, [...(owners.get(name) || []), statement]);
	/** Every statement some of them need, themselves included, beside those known with all they need. */
	const reach = (first, known = new Set()) => {
		const wanted = new Set(first);
		for (const { uses } of wanted)
			for (const name of uses)
				for (const other of owners.get(name) || []) if (!known.has(other)) wanted.add(other);
		return wanted;
	};
	const loading = always.flatMap((file) => files.get(file).filter(({ loads }) => loads));
	const standing = driver.flatMap(({ uses }) =>
		[...uses].flatMap((name) => owners.get(name) || [])
	);
	const shared = reach([...loading, ...standing]);
	const own = (file) => [...reach(files.get(file), shared)].filter((one) => !shared.has(one));
	return { shared: [...files.get(runner), ...shared], own };
}

/**
 * Reads what the kills of a suite depend on.
 * @param {Map<string, string>} texts Every file the runner includes, by its path below tests/;
 *   those of the driver start with « ../ », as do the tests their modules keep.
 * @param {string} runner The file that starts the tests; what only it names decides no test.
 * @param {string[]} always The test files every runner keeps, for the driver.
 * @param {Map<string, string[]>} fixtures The texts of the fixtures of each file name, in lower case.
 * @returns {{state: (file: string) => string, former: (file: string) => string, shared: () => [string, string][], own: (file: string) => [string, string][]}}
 *   The state of a test file, by its path below tests/, and the one an earlier tool gave
 *   it; the statements behind it, each named by its file and first line, with its state:
 *   those every kill needs, and those of that file.
 */
function readKillStates(texts, runner, always, fixtures) {
	const isDriver = (file) => file.startsWith('../') && !isTest(file);
	const fixturesOf = fixtureStates(fixtures, namesInTest);
	const files = new Map(
		[...texts].map(([file, text]) => [
			file,
			splitStatements(text, isDriver(file) || file === runner ? undefined : fixturesOf).map(
				(statement) => ({ ...statement, label: `${file} « ${statement.label} »` })
			)
		])
	);
	const follow = memo((names) => followNames(files, isDriver, runner, always, names));
	const stateBy = (names) =>
		memo((file) => {
			const { shared, own } = follow(names);
			const states = [...shared, ...own(file)].map(({ state }) => state);
			return digest([...new Set(states)].sort().join());
		});
	const told = (statements) => statements.map(({ label, state }) => [label, state]);
	return {
		state: stateBy('defines'),
		former: stateBy('formerly'),
		shared: () => told(follow('defines').shared),
		own: (file) => told(follow('defines').own(file))
	};
}

module.exports = { isDefinition, isMember, isTest, namesInTest, readKillStates, splitStatements };
