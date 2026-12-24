// tools/mutation/mutants.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Operators
 * DESCRIPTION:
 * Lists every mutant of a Lua or AutoHotkey source file: one replaced range,
 * its line and the operator that made it.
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
const CONTINUES = new Set(['operator']);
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

/** The token index ending the condition an if, elseif, while or until opens. */
function conditionEnd(tokens, start, language) {
	if (language === 'lua') {
		let depth = 0;
		for (let index = start; index < tokens.length; index += 1) {
			const { text, type } = tokens[index];
			if (type === 'operator' && CLOSING[text]) depth += 1;
			if (type === 'operator' && Object.values(CLOSING).includes(text)) depth -= 1;
			if (type === 'name' && text === 'function') return -1;
			if (depth === 0 && (text === 'then' || text === 'do')) return index;
		}
		return -1;
	}
	if (tokens[start]?.text === '(') {
		const close = closing(tokens, start);
		const next = tokens[close + 1];
		if (close !== -1 && (!next || next.text === '{' || next.line > tokens[close].line))
			return close + 1;
	}
	let index = start;
	while (index < tokens.length && tokens[index].line === tokens[start].line) {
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

/**
 * Lists the mutants of one source file, in source order.
 * @param {string} source File text.
 * @param {'lua'|'ahk'} language Its language.
 * @returns {{start: number, end: number, line: number, endLine: number, original: string, replacement: string, operator: string}[]}
 */
function listMutants(source, language) {
	const rules = LANGUAGES[language];
	if (!rules) throw new Error(`no mutation operators for ${language}`);
	const tokens = tokenize(source, language);
	const kept = protectedStrings(tokens);
	const raw = rawLines(source, language);
	const mutants = [];
	const add = (first, last, replacement, operator) => {
		const [start, end] = [tokens[first].start, tokens[last].end];
		const original = source.slice(start, end);
		if (original === replacement || raw.has(tokens[first].line)) return;
		mutants.push({
			start,
			end,
			line: tokens[first].line,
			endLine: tokens[last].line,
			original,
			replacement,
			operator
		});
	};
	tokens.forEach((token, index) => {
		const before = tokens[index - 1];
		const after = tokens[index + 1];
		const word = rules.caseless ? token.text.toLowerCase() : token.text;
		const member = before && /^[.:]$/.test(before.text) && before.type === 'operator';
		if (token.type === 'operator') {
			for (const swap of rules.swaps[token.text] || []) add(index, index, swap, 'comparison');
			// A sign belongs to its number; only a subtraction or an addition is swapped.
			const binary =
				before &&
				(before.type !== 'operator' || [')', ']', '}'].includes(before.text)) &&
				!(before.type === 'name' && KEYWORDS.has(before.text));
			if (ARITHMETIC[token.text] && binary) add(index, index, ARITHMETIC[token.text], 'arithmetic');
			if (rules.negation.has(token.text)) add(index, index, '', 'negation');
			return;
		}
		if (token.type === 'number') {
			const value = Number(token.text);
			if (Number.isFinite(value)) add(index, index, String(value + 1), 'number');
			return;
		}
		if (token.type === 'string') {
			if (kept.has(index)) return;
			const empty = /^(?:""|''|\[=*\[\]=*\])$/.test(token.text);
			add(index, index, empty ? '"mutated"' : '""', 'string');
			return;
		}
		if (member) return;
		// A table key or a parameter label is a name, not a value.
		if (rules.words[word] && after?.text !== '=' && !(language === 'ahk' && after?.text === ':'))
			add(index, index, rules.words[word], word === 'and' || word === 'or' ? 'logic' : 'boolean');
		if (rules.negation.has(word)) add(index, index, '', 'negation');
		if (['if', 'elseif', 'while'].includes(word)) {
			const end = conditionEnd(tokens, index + 1, language);
			if (end > index + 1)
				for (const forced of word === 'while' ? ['false'] : ['true', 'false'])
					add(index + 1, end - 1, language === 'ahk' ? `(${forced})` : forced, 'condition');
		}
		if (word === 'return' && after && after.line === token.line) {
			const end = returnEnd(tokens, index + 1);
			const only = end === index + 2 && /^(?:nil|true|false|""|"")$/i.test(after.text);
			if (end > index + 1 && !only) add(index + 1, end - 1, rules.nothing, 'return');
		}
		const opens =
			!before ||
			rules.openers.has(before.text) ||
			(before.line < token.line &&
				!(CONTINUES.has(before.type) && ![')', ']', '}'].includes(before.text)) &&
				!KEYWORDS.has(before.text));
		if (opens && !KEYWORDS.has(word)) {
			const end = callEnd(tokens, index);
			const next = tokens[end];
			if (end !== -1 && (!next || next.line > tokens[end - 1].line || next.text === 'end'))
				add(index, end - 1, language === 'lua' ? 'do end' : '', 'statement');
		}
	});
	return mutants;
}

/** Applies one mutant to its source. */
function applyMutant(source, mutant) {
	return source.slice(0, mutant.start) + mutant.replacement + source.slice(mutant.end);
}

module.exports = { listMutants, applyMutant };
