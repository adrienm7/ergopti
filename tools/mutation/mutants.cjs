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
 *    logic, arithmetic, literals, returned values, called statements and
 *    assignments.
 * 2. The words of a log line are left alone (they are wording, not behaviour);
 *    the call that writes it is still removed, so a promised line is pinned.
 * 3. Module names, directives and hotkey lines are left alone: changing them
 *    only yields a file that does not load.
 * ==============================================================================
 */

'use strict';

const { expressionEnd, headEnd } = require('./ahk-syntax.cjs');
const { listPythonMutants } = require('./python-mutants.cjs');
const { tokenize } = require('./tokens.cjs');

const COMPARISONS = {
	'<': ['<=', '>='],
	'>': ['>=', '<='],
	'<=': ['<', '>'],
	'>=': ['>', '<']
};
const ARITHMETIC = { '+': '-', '-': '+', '*': '/', '/': '*', '%': '*', '//': '*' };
const words = (text) => new Set(text.split(' '));
const LANGUAGES = {
	lua: {
		swaps: { ...COMPARISONS, '==': ['~='], '~=': ['=='] },
		words: { true: 'false', false: 'true', and: 'or', or: 'and' },
		negation: new Set(['not']),
		nothing: 'nil',
		// A statement starts with a name and never with one of these.
		keywords: words(
			'if then else elseif end for while do repeat until return local function break goto in ' +
				'and or not nil true false'
		),
		openers: new Set(['then', 'do', 'else', 'repeat', 'end', ';']),
		// What stands before the name of a member; a colon only does in Lua.
		member: /^[.:]$/,
		// What ends a statement or its head though it is no value: another statement follows.
		enders: new Set(['break']),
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
		keywords: words(
			'if else for while until return local break goto in and or not true false class static ' +
				'global loop switch case default try catch finally throw continue is as contains'
		),
		openers: new Set(['{', '}', 'else', 'try']),
		member: /^\.$/,
		enders: words('return break continue throw finally catch loop global static ++ --'),
		caseless: true
	}
};
const LOGGER = /^(?:logger|log|_?log(?:ger)?_?\w*)$/i;
const PROTECTED_CALLS = new Set(['pcall', 'xpcall']);
const LUA_ATTRIBUTES = new Set(['const', 'close']);
const LUA_BLOCKS = new Set(['function', 'if', 'do', 'repeat']);
const LUA_BLOCK_ENDS = new Set(['end', 'until']);
const ASSIGNMENTS = { lua: new Set(['=']), ahk: new Set([':=', '.=']) };
// Two of these side by side would be read as one token, or as a comment.
const JOINING = [/\w/, /[-+*/<>=~!&|:.%^]/];
const CLOSING = { '(': ')', '[': ']', '{': '}' };
const CONSTANTS = /^(?:nil|true|false)$/i;
const VALUE_WORDS = /^(?:and|or|not)$/i;
const AHK_STATEMENT_SIGNS = new Set(['++', '--', '!', '{']);

/** The entry of a rule table, blind to the names every JavaScript object has. */
function rule(table, key) {
	return Object.hasOwn(table, key) ? table[key] : undefined;
}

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
		const { text } = tokens[index];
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

/** The index after the name at an index and its members (a.b:c). */
function chainEnd(tokens, start) {
	let index = start + 1;
	while (/^[.:]$/.test(tokens[index]?.text) && tokens[index + 1]?.type === 'name') index += 2;
	return index;
}

/** Marks the tokens whose strings no mutant changes: log wording and module names. */
function protectedStrings(tokens) {
	const kept = new Set();
	tokens.forEach((token, index) => {
		const logs = LOGGER.test(token.text);
		if (!logs && token.text !== 'require') return;
		// A call with one string may drop its brackets: `require "a"`, `Logger.info "a"`.
		const bare = chainEnd(tokens, index);
		kept.add(bare);
		// pcall(Logger.info, …) hands the same wording to the logger.
		const guarded = PROTECTED_CALLS.has(tokens[index - 2]?.text) && tokens[index - 1].text === '(';
		const end = guarded ? closing(tokens, index - 1) : callEnd(tokens, index);
		for (let inner = index; inner < end; inner += 1) kept.add(inner);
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

/** The token index of the `then` or `do` ending a Lua condition, or its start when none does. */
function luaConditionEnd(tokens, start) {
	for (let index = start; index < tokens.length; index += 1) {
		const { text, type } = tokens[index];
		if (type === 'operator' && CLOSING[text]) {
			index = closing(tokens, index);
			if (index === -1) return start;
		} else if (text === 'function') return start;
		else if (text === 'then' || text === 'do') return index;
	}
	return start;
}

/** The token index ending the expression a return opens on its line, or its start when none does. */
function returnEnd(tokens, start) {
	const line = tokens[start - 1].line;
	let index = start;
	while (index < tokens.length && tokens[index].line === line) {
		const { text, type } = tokens[index];
		if (type === 'name' && (text === 'end' || text === 'function')) break;
		if (text === ';' || text === '}') break;
		if (type === 'operator' && CLOSING[text]) {
			index = closing(tokens, index);
			if (index === -1) return start;
		}
		index += 1;
	}
	return index;
}

/** Whether a token ends a value, so that a sign after it is binary. */
function endsValue({ keywords }, token) {
	if (!token) return false;
	if (token.type === 'operator') return [')', ']', '}'].includes(token.text);
	return !(token.type === 'name' && keywords.has(token.text) && !CONSTANTS.test(token.text));
}

/** Whether an angle bracket belongs to a Lua attribute, as in `local v <const>`. */
function inAttribute(tokens, index) {
	const name = tokens[index].text === '<' ? index + 1 : index - 1;
	return (
		LUA_ATTRIBUTES.has(tokens[name]?.text) &&
		tokens[name - 1]?.text === '<' &&
		tokens[name + 1]?.text === '>'
	);
}

/** Whether a sign computes in AutoHotkey: `%` only reads a name, and `Args*` spreads a list. */
function isAhkArithmetic(tokens, index) {
	const { text } = tokens[index];
	return text !== '%' && !(text === '*' && [')', ']', ','].includes(tokens[index + 1]?.text));
}

/** Mutants of an operator: comparisons, arithmetic, a sign or a negation. */
function operatorMutants({ tokens, rules, language, add }, index) {
	const { text } = tokens[index];
	if (language === 'lua' && inAttribute(tokens, index)) return;
	for (const swap of rule(rules.swaps, text) || []) add(index, index, swap, 'comparison');
	const binary = endsValue(rules, tokens[index - 1]);
	const opposite =
		language === 'ahk' && !isAhkArithmetic(tokens, index) ? null : rule(ARITHMETIC, text);
	if (opposite && binary) add(index, index, opposite, 'arithmetic');
	if (text === '-' && !binary) add(index, index, '', 'sign');
	if (rules.negation.has(text)) add(index, index, '', 'negation');
}

/** Mutants of a number or a string. */
function literalMutants({ tokens, kept, add }, index) {
	const { type, text } = tokens[index];
	// A continuation section outside a string is no value of its own.
	if (type === 'section') return;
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
	const swap = rule(rules.words, word);
	if (swap && !label) add(index, index, swap, /^(?:and|or)$/.test(word) ? 'logic' : 'boolean');
	if (rules.negation.has(word)) add(index, index, '', 'negation');
}

/** A whole condition forced: a loop only to false, since true never ends. */
function conditionMutants({ tokens, language, add }, index, word) {
	if (!['if', 'elseif', 'while'].includes(word)) return;
	const end =
		language === 'lua' ? luaConditionEnd(tokens, index + 1) : headEnd(tokens, index + 1) + 1;
	if (end <= index + 1) return;
	for (const forced of word === 'while' ? ['false'] : ['true', 'false'])
		add(index + 1, end - 1, language === 'ahk' ? `(${forced})` : forced, 'condition');
}

/** A returned value replaced by nothing. */
function returnMutants({ tokens, rules, language, add }, index, word) {
	const value = tokens[index + 1];
	if (word !== 'return' || value?.line !== tokens[index].line) return;
	// AutoHotkey joins the next line to a value by its operators.
	const end =
		language === 'ahk' ? expressionEnd(tokens, index + 1) + 1 : returnEnd(tokens, index + 1);
	const plain = end === index + 2 && /^(?:nil|true|false|"")$/i.test(value.text);
	if (end <= index + 1 || plain) return;
	add(index + 1, end - 1, rules.nothing, 'return');
}

/** The tokens standing directly in a Lua table, where a name is a key and `;` separates. */
function tableTokens(tokens, language) {
	const inside = new Set();
	const open = [];
	if (language !== 'lua') return inside;
	tokens.forEach(({ type, text }, index) => {
		if (open.at(-1) === '{') inside.add(index);
		// The words of a block are reserved: Lua lets no member be named like one.
		if ((type === 'operator' && CLOSING[text]) || LUA_BLOCKS.has(text)) open.push(text);
		else if (
			(type === 'operator' && Object.values(CLOSING).includes(text)) ||
			LUA_BLOCK_ENDS.has(text)
		)
			open.pop();
	});
	return inside;
}

/** The colons ending the `switch` labels of AutoHotkey (`case a, b:`, `default:`). */
function labelColons(tokens) {
	const found = new Set();
	tokens.forEach(({ text: word, line }, start) => {
		if (!/^(?:case|default)$/i.test(word)) return;
		let choices = 0;
		for (let index = start + 1; tokens[index]?.line === line; index += 1) {
			const { text } = tokens[index];
			if (text === '?') choices += 1;
			else if (text === ':') {
				if (choices === 0) {
					found.add(index);
					return;
				}
				choices -= 1;
			} else if (CLOSING[text]) {
				index = closing(tokens, index);
				if (index === -1) return;
			}
		}
	});
	return found;
}

/** The signs closing the labels of Lua (`::name::`). */
function luaLabelEnds(tokens) {
	const found = new Set();
	tokens.forEach(({ text }, index) => {
		if (text === '::' && tokens[index - 2]?.text === '::') found.add(index);
	});
	return found;
}

/** Whether another statement can follow a token. */
function endsStatement(rules, token) {
	return endsValue(rules, token) || rules.enders.has(token.text.toLowerCase());
}

/** Whether a statement can start at a token. */
function opensStatement({ tokens, rules, tables, labels, language }, index) {
	if (tables.has(index)) return false;
	const before = tokens[index - 1];
	if (!before || rules.openers.has(before.text) || labels.has(index - 1)) return true;
	// Lua writes nothing between two values: a name after one starts a statement, even on its line.
	return (
		(language === 'lua' || before.endLine < tokens[index].line) && endsStatement(rules, before)
	);
}

/** A call made for its effect, removed. */
function statementMutants(context, index, word) {
	const { tokens, language, add } = context;
	if (context.rules.keywords.has(word) || !opensStatement(context, index)) return;
	const end = callEnd(tokens, index);
	if (end === -1) return;
	const next = tokens[end];
	const shared = language === 'lua' && (next?.type === 'name' || next?.text === ';');
	if (!next || next.line > tokens[end - 1].line || shared)
		add(index, end - 1, language === 'lua' ? 'do end' : '', 'statement');
}

/** The index of the sign assigning to the targets (a.b[c], d) that start at an index, or -1. */
function assignmentSign(tokens, start, language) {
	let index = start + 1;
	while (index < tokens.length) {
		const { text } = tokens[index];
		if (ASSIGNMENTS[language].has(text)) return index;
		if (text === '(' || text === '[') {
			index = closing(tokens, index) + 1;
			if (index === 0) return -1;
		} else if (['.', ':', ','].includes(text) && tokens[index + 1]?.type === 'name') index += 2;
		else return -1;
	}
	return -1;
}

/** Whether a token inside an assigned value starts the next statement instead. */
function leavesValue({ tokens, rules, language }, start, index) {
	const { type, text, line } = tokens[index];
	const before = tokens[index - 1];
	if (text === ';' || text === '}' || text === '::') return true;
	const below = line > before.endLine;
	if (type === 'operator')
		return language === 'ahk' && below && index > start && AHK_STATEMENT_SIGNS.has(text);
	if (type !== 'name' || CONSTANTS.test(text) || VALUE_WORDS.test(text)) return false;
	if (language === 'lua') return rules.keywords.has(text) || endsValue(rules, before);
	return below && endsStatement(rules, before);
}

/** The index after an assigned value, or its start when it holds a function: every call of it would fail. */
function valueEnd(context, start) {
	const { tokens } = context;
	let index = start;
	while (index < tokens.length) {
		const { type, text } = tokens[index];
		if (text === 'function' || text === '=>') return start;
		if (leavesValue(context, start, index)) break;
		if (type === 'operator' && CLOSING[text]) {
			index = closing(tokens, index);
			if (index === -1) return start;
		}
		index += 1;
	}
	return index;
}

/** An assignment, removed: a declaration stays, since its name must exist. */
function assignmentMutants(context, index, word) {
	const { tokens, language, add } = context;
	if (context.rules.keywords.has(word) || !opensStatement(context, index)) return;
	const sign = assignmentSign(tokens, index, language);
	if (sign === -1) return;
	const end = valueEnd(context, sign + 1);
	if (end <= sign + 1) return;
	add(index, end - 1, language === 'lua' ? 'do end' : '', 'assignment');
}

/** Builds the function that records one replaced run of tokens. */
function recorder(source, tokens, raw, mutants) {
	return (first, last, replacement, operator) => {
		const [start, end] = [tokens[first].start, tokens[last].end];
		const original = source.slice(start, end);
		if (original === replacement || raw.has(tokens[first].line)) return;
		const [line, endLine] = [tokens[first].line, tokens[last].endLine];
		mutants.push({ start, end, line, endLine, original, replacement, operator, token: true });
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
	const tables = tableTokens(tokens, language);
	const labels = language === 'lua' ? luaLabelEnds(tokens) : labelColons(tokens);
	const context = { tokens, rules, language, add, tables, labels, kept: protectedStrings(tokens) };
	tokens.forEach(({ type, text }, index) => {
		if (type === 'operator') return operatorMutants(context, index);
		if (type !== 'name') return literalMutants(context, index);
		// A member's name is part of what is called or read.
		if (rules.member.test(tokens[index - 1]?.text)) return undefined;
		const word = rules.caseless ? text.toLowerCase() : text;
		wordMutants(context, index, word);
		conditionMutants(context, index, word);
		returnMutants(context, index, word);
		statementMutants(context, index, word);
		assignmentMutants(context, index, word);
		return undefined;
	});
	return mutants;
}

/** Joins two pieces of source, apart when they would be read as one token. */
function join(left, right) {
	const merges = JOINING.some((kind) => kind.test(left.at(-1)) && kind.test(right[0]));
	return left && right && merges ? `${left} ${right}` : left + right;
}

/** Applies one mutant to its source. */
function applyMutant(source, mutant) {
	const [before, after] = [source.slice(0, mutant.start), source.slice(mutant.end)];
	// A piece inside a literal keeps its exact text.
	if (!mutant.token) return before + mutant.replacement + after;
	return join(join(before, mutant.replacement), after);
}

module.exports = { listMutants, applyMutant };
