// tools/mutation/mutants.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Operators
 * DESCRIPTION:
 * Lists every mutant of a Lua, AutoHotkey or Python source file: one replaced
 * range, its line and the operator that made it.
 *
 * FEATURES & RATIONALE:
 * 1. The operators change what the program does: conditions, comparisons,
 *    logic, arithmetic, literals, returned values and called statements.
 * 2. The words of a log line are left alone (they are wording, not behaviour);
 *    the call that writes it is still removed, so a promised line is pinned.
 * 3. Module names, directives and hotkey lines are left alone: changing them
 *    only yields a file that does not load.
 * ==============================================================================
 */

'use strict';

const { listPythonMutants } = require('./python-mutants.cjs');
const { tokenize } = require('./tokens.cjs');

const COMPARISONS = {
	'<': ['<=', '>='],
	'>': ['>=', '<='],
	'<=': ['<', '>'],
	'>=': ['>', '<']
};
const ARITHMETIC = { '+': '-', '-': '+', '*': '/', '/': '*', '%': '*', '//': '*' };
const LANGUAGES = {
	lua: {
		swaps: { ...COMPARISONS, '==': ['~='], '~=': ['=='] },
		words: { true: 'false', false: 'true', and: 'or', or: 'and' },
		negation: new Set(['not']),
		nothing: 'nil',
		openers: new Set(['then', 'do', 'else', 'repeat', 'end', ';']),
		caseless: false
	},
	ahk: {
		swaps: {
			...COMPARISONS,
			'=': ['!='],
			'==': ['!=='],
			'!=': ['='],
			'!==': ['=='],
			'&&': ['||'],
			'||': ['&&'],
			'++': ['--'],
			'--': ['++'],
			'+=': ['-='],
			'-=': ['+=']
		},
		words: { true: 'false', false: 'true', and: 'or', or: 'and' },
		negation: new Set(['not', '!']),
		nothing: '""',
		openers: new Set(['{', '}', 'else', 'try']),
		caseless: true
	}
};
const LOGGER = /^(?:logger|log|_?log(?:ger)?_?\w*)$/i;
const CLOSING = { '(': ')', '[': ']', '{': '}' };
// A statement starts with a name and never with one of these.
const KEYWORDS = new Set(
	(
		'if then else elseif end for while do repeat until return local function break goto in and or not ' +
		'nil true false class static global loop switch case default try catch finally throw continue is as contains'
	).split(' ')
);

/** The index of the token closing the bracket at an index, or -1. */
function closing(tokens, open) {
	let depth = 0;
	for (let index = open; index < tokens.length; index += 1) {
		if (tokens[index].type !== 'operator') continue;
		if (CLOSING[tokens[index].text]) depth += 1;
		else if (Object.values(CLOSING).includes(tokens[index].text)) {
			depth -= 1;
			if (depth === 0) return index;
		}
	}
	return -1;
}

/** The index after a call chain (a.b:c(...)(...)) starting at an index, or -1 when it calls nothing. */
function callEnd(tokens, start) {
	let index = start + 1;
	let called = false;
	while (index < tokens.length) {
		const { text, type } = tokens[index];
		if (type !== 'operator') break;
		if ((text === '.' || text === ':') && tokens[index + 1]?.type === 'name') {
			index += 2;
			called = false;
		} else if (text === '(' || text === '[') {
			const close = closing(tokens, index);
			if (close === -1) return -1;
			called = text === '(';
			index = close + 1;
		} else break;
	}
	return called ? index : -1;
}

/** Marks the string tokens no mutant changes: log wording and module names. */
function protectedStrings(tokens) {
	const kept = new Set();
	tokens.forEach((token, index) => {
		if (token.type !== 'name') return;
		const logs = LOGGER.test(token.text);
		if (!logs && token.text !== 'require') return;
		if (token.text === 'require' && tokens[index + 1]?.type === 'string') kept.add(index + 1);
		const end = callEnd(tokens, index);
		for (let inner = index; inner < end; inner += 1)
			if (tokens[inner].type === 'string') kept.add(inner);
	});
	return kept;
}

/** Lines AutoHotkey reads as directives, hotkeys or hotstrings. */
function rawLines(source, language) {
	if (language !== 'ahk') return new Set();
	const raw = new Set();
	source.split('\n').forEach((text, index) => {
		if (/^\s*#[A-Za-z]/.test(text) || /^\s*:[^:]*:/.test(text) || /^\s*[^\s"'(]+::/.test(text))
			raw.add(index + 1);
	});
	return raw;
}

/** The token index of the `then` or `do` ending a Lua condition, or -1. */
function luaConditionEnd(tokens, start) {
	for (let index = start; index < tokens.length; index += 1) {
		const { text, type } = tokens[index];
		if (type === 'operator' && CLOSING[text]) {
			index = closing(tokens, index);
			if (index === -1) return -1;
		} else if (text === 'function') return -1;
		else if (text === 'then' || text === 'do') return index;
	}
	return -1;
}

/** The token index after an AutoHotkey condition: its parentheses, else its line. */
function ahkConditionEnd(tokens, start) {
	if (tokens[start]?.text === '(') {
		const close = closing(tokens, start);
		const next = tokens[close + 1];
		if (close !== -1 && (!next || next.text === '{' || next.line > tokens[close].line))
			return close + 1;
	}
	let index = start;
	while (tokens[index]?.line === tokens[start]?.line && index < tokens.length) {
		if (tokens[index].text === '{') return index;
		index += 1;
	}
	return index;
}

/** The token index ending the expression a return opens, staying on its line. */
function returnEnd(tokens, start) {
	const line = tokens[start - 1].line;
	let index = start;
	while (index < tokens.length && tokens[index].line === line) {
		const { text, type } = tokens[index];
		if (type === 'name' && (text === 'end' || text === 'function')) break;
		if (text === ';' || text === '}') break;
		if (type === 'operator' && CLOSING[text]) {
			index = closing(tokens, index);
			if (index === -1) return -1;
		}
		index += 1;
	}
	return index;
}

/** Whether a token ends a value, so that a sign after it is binary. */
function endsValue(token) {
	if (!token) return false;
	if (token.type === 'operator') return [')', ']', '}'].includes(token.text);
	return !(token.type === 'name' && KEYWORDS.has(token.text));
}

/** Mutants of an operator: comparisons, arithmetic, a sign or a negation. */
function operatorMutants({ tokens, rules, add }, index) {
	const { text } = tokens[index];
	for (const swap of rules.swaps[text] || []) add(index, index, swap, 'comparison');
	const binary = endsValue(tokens[index - 1]);
	if (ARITHMETIC[text] && binary) add(index, index, ARITHMETIC[text], 'arithmetic');
	if (text === '-' && !binary) add(index, index, '', 'sign');
	if (rules.negation.has(text)) add(index, index, '', 'negation');
}

/** Mutants of a number or a string. */
function literalMutants({ tokens, kept, add }, index) {
	const { type, text } = tokens[index];
	if (type === 'number') {
		const value = Number(text);
		if (Number.isFinite(value)) add(index, index, String(value + 1), 'number');
	} else if (!kept.has(index)) {
		const empty = /^(?:""|''|\[=*\[\]=*\])$/.test(text);
		add(index, index, empty ? '"mutated"' : '""', 'string');
	}
}

/** Mutants of true, false, and, or, not. */
function wordMutants({ tokens, rules, language, add }, index, word) {
	const following = tokens[index + 1]?.text;
	// A table key or a parameter label is a name, not a value.
	const label = following === '=' || (language === 'ahk' && following === ':');
	const swap = rules.words[word];
	if (swap && !label) add(index, index, swap, /^(?:and|or)$/.test(word) ? 'logic' : 'boolean');
	if (rules.negation.has(word)) add(index, index, '', 'negation');
}

/** A whole condition forced: a loop only to false, since true never ends. */
function conditionMutants({ tokens, language, add }, index, word) {
	if (!['if', 'elseif', 'while'].includes(word)) return;
	const end = (language === 'lua' ? luaConditionEnd : ahkConditionEnd)(tokens, index + 1);
	if (end <= index + 1) return;
	for (const forced of word === 'while' ? ['false'] : ['true', 'false'])
		add(index + 1, end - 1, language === 'ahk' ? `(${forced})` : forced, 'condition');
}

/** A returned value replaced by nothing. */
function returnMutants({ tokens, rules, add }, index, word) {
	const value = tokens[index + 1];
	if (word !== 'return' || value?.line !== tokens[index].line) return;
	const end = returnEnd(tokens, index + 1);
	const plain = end === index + 2 && /^(?:nil|true|false|"")$/i.test(value.text);
	if (end > index + 1 && !plain) add(index + 1, end - 1, rules.nothing, 'return');
}

/** Whether a statement can start at a token. */
function opensStatement({ tokens, rules }, index) {
	const before = tokens[index - 1];
	if (!before || rules.openers.has(before.text)) return true;
	return before.line < tokens[index].line && endsValue(before);
}

/** A call made for its effect, removed. */
function statementMutants(context, index, word) {
	const { tokens, language, add } = context;
	if (KEYWORDS.has(word) || !opensStatement(context, index)) return;
	const end = callEnd(tokens, index);
	const next = tokens[end];
	if (end !== -1 && (!next || next.line > tokens[end - 1].line || next.text === 'end'))
		add(index, end - 1, language === 'lua' ? 'do end' : '', 'statement');
}

/** Builds the function that records one replaced run of tokens. */
function recorder(source, tokens, raw, mutants) {
	return (first, last, replacement, operator) => {
		const [start, end] = [tokens[first].start, tokens[last].end];
		const original = source.slice(start, end);
		if (original === replacement || raw.has(tokens[first].line)) return;
		const [line, endLine] = [tokens[first].line, tokens[last].line];
		mutants.push({ start, end, line, endLine, original, replacement, operator });
	};
}

/**
 * Lists the mutants of one source file, in source order.
 * @param {string} source File text.
 * @param {'lua'|'ahk'|'python'} language Its language.
 * @returns {{start: number, end: number, line: number, endLine: number, original: string, replacement: string, operator: string}[]}
 */
function listMutants(source, language) {
	if (language === 'python') return listPythonMutants(source);
	const rules = LANGUAGES[language];
	if (!rules) throw new Error(`no mutation operators for ${language}`);
	const tokens = tokenize(source, language);
	const mutants = [];
	const add = recorder(source, tokens, rawLines(source, language), mutants);
	const context = { tokens, rules, language, add, kept: protectedStrings(tokens) };
	tokens.forEach(({ type, text }, index) => {
		if (type === 'operator') return operatorMutants(context, index);
		if (type !== 'name') return literalMutants(context, index);
		// A member's name is part of what is called or read.
		if (/^[.:]$/.test(tokens[index - 1]?.text)) return undefined;
		const word = rules.caseless ? text.toLowerCase() : text;
		wordMutants(context, index, word);
		conditionMutants(context, index, word);
		returnMutants(context, index, word);
		statementMutants(context, index, word);
		return undefined;
	});
	return mutants;
}

/** Applies one mutant to its source. */
function applyMutant(source, mutant) {
	return source.slice(0, mutant.start) + mutant.replacement + source.slice(mutant.end);
}

module.exports = { listMutants, applyMutant };
