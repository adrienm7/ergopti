// tools/lib/english-names.cjs

/**
 * ==============================================================================
 * MODULE: American English in Names
 * DESCRIPTION:
 * The British words inside the names of the code: finds the names of a file, gives
 * each its American spelling, and tells a variable from a field when the name is
 * one word.
 *
 * FEATURES & RATIONALE:
 * 1. One word list: the pairs are those of american-english.cjs, compared piece by
 *    piece (`_MenuItemRefGreyedReasons`, `EXIT_CANCELLED`, `set_colour`).
 * 2. A name of several words is one name wherever it stands. A single word is not:
 *    `cancelled` is a local here, a field there and a stored value elsewhere, so
 *    only what the grammar shows to be a variable is one.
 * 3. A language without a rule for its variables has none: its single words stay.
 * ==============================================================================
 */

'use strict';

const acorn = require('acorn');
const { pairs, inCaseOf } = require('./american-english.cjs');
const { sourceBlocks } = require('./english-prose.cjs');

const PIECE = /[A-Z]+(?![a-z])|[A-Z]?[a-z]+/g;
/**
 * A name: letters, digits, `_`, and hyphens between them (a CSS class, a script). A
 * `$` stands before it: PowerShell writes one variable `$Name` and `@Name`.
 */
const NAME = /[A-Za-z_]\w*(?:-\w+)*/g;

/** The names already looked up: a tree repeats the same ones by the thousand. */
const spelled = new Map();

/**
 * A name with every British word it holds respelled, in the same letter case.
 * @param {string} name
 * @returns {string} The same name when it holds none.
 */
function americanName(name) {
	let american = spelled.get(name);
	if (american === undefined) {
		american = name.replace(PIECE, (piece) => {
			const other = pairs.get(piece.toLowerCase());
			return other === undefined ? piece : inCaseOf(piece, other);
		});
		spelled.set(name, american);
	}
	return american;
}

/** Whether a name is one word: no sign, digit or inner capital splits it. */
const isOneWord = (name) => /^(?:[A-Z]?[a-z]+|[A-Z]+)$/.test(name);

/**
 * The names of a text that hold a British word.
 * @param {string} text
 * @returns {Array<{index: number, name: string, american: string}>}
 */
function britishNames(text) {
	const found = [];
	for (const { index, 0: name } of text.matchAll(NAME)) {
		const american = americanName(name);
		if (american !== name) found.push({ index, name, american });
	}
	return found;
}

// ==============================
// ==============================
// ======= 1/ Variables =========
// ==============================
// ==============================

/** The code of a text: its comments and strings blanked, every index kept. */
function codeOnly(text, parts) {
	let code = '';
	let at = 0;
	for (const { start, end } of parts) {
		if (start < at) continue;
		code += text.slice(at, start) + text.slice(start, end).replace(/[^\n]/g, ' ');
		at = end;
	}
	return code + text.slice(at);
}

const LUA_OPENS = new Set(['function', 'if', 'do', 'repeat']);
const LUA_CLOSES = new Set(['end', 'until']);

/** Every word of a Lua text, with whether it names a variable. */
function luaWords(code) {
	const words = [];
	// What surrounds a word: a table constructor holds keys, a block holds statements.
	const inside = [];
	for (const { index, 0: token } of code.matchAll(/[A-Za-z_]\w*|[{}()[\]]/g)) {
		if ('{(['.includes(token)) inside.push(token);
		else if ('})]'.includes(token)) inside.pop();
		else {
			const field = /(?:^|[^.])[.:]\s*$/.test(code.slice(Math.max(0, index - 20), index));
			if (!field && LUA_OPENS.has(token)) inside.push('block');
			else if (!field && LUA_CLOSES.has(token)) inside.pop();
			const key =
				inside.at(-1) === '{' && /^\s*=(?!=)/.test(code.slice(index + token.length).slice(0, 20));
			words.push({ index, name: token, variable: !field && !key });
		}
	}
	return words;
}

/** What an AutoHotkey brace opens: an object after an operator, else a class body or a block. */
function braceKind(before, declaresClass) {
	if (/(?:[=(,[?:]|\breturn)\s*$/i.test(before)) return 'object';
	return declaresClass ? 'class' : 'block';
}

/** Every word of an AutoHotkey text, with whether it names a variable. */
function ahkWords(code) {
	const words = [];
	const inside = [];
	let declaresClass = false;
	for (const { index, 0: token } of code.matchAll(/[A-Za-z_]\w*|[{}()[\]]/g)) {
		const before = code.slice(Math.max(0, index - 80), index);
		if (token === '{') {
			inside.push(braceKind(before, declaresClass));
			declaresClass = false;
		} else if (token === '(' || token === '[') inside.push(token);
		else if ('})]'.includes(token)) inside.pop();
		else {
			if (/^class$/i.test(token) && /(?:^|\n)[ \t]*$/.test(before)) declaresClass = true;
			const place = inside.at(-1);
			// `x.Name`, `{Name: 1}` and what a class body declares are fields. The words of
			// `test ? Name : other` are variables, so a key needs its brace or its comma.
			const key =
				place === 'object' &&
				/[{,]\s*$/.test(before) &&
				/^\s*:(?!=)/.test(code.slice(index + token.length, index + token.length + 20));
			// « x . Name » joins two values: a field touches its dot.
			const field = /\.$/.test(before) || key || place === 'class';
			words.push({ index, name: token, variable: !field });
		}
	}
	return words;
}

const isNode = (value) => typeof value?.type === 'string';

const LABELS = ['LabeledStatement', 'BreakStatement', 'ContinueStatement'];
const SPECIFIERS = ['ImportSpecifier', 'ExportSpecifier'];

/** Whether a branch of a JavaScript node names a field, a label or a shared name. */
function namesAField({ type, computed }, key) {
	if (key === 'property' || key === 'key') return !computed;
	if (SPECIFIERS.includes(type)) return ['imported', 'exported', 'local'].includes(key);
	return LABELS.includes(type) && key !== 'body';
}

/** Walks a JavaScript syntax tree, giving each identifier with its role. */
function visit(node, role, words, shared) {
	if (node.type === 'Identifier') {
		words.push({ index: node.start, name: node.name, variable: role === 'variable' });
		return;
	}
	if (node.type === 'Property' && node.shorthand) {
		// `{ name }` is a field and a variable in one word: the caller writes both.
		const variable = node.value.type === 'AssignmentPattern' ? node.value.left : node.value;
		words.push({ index: variable.start, name: variable.name, variable: true, shorthand: true });
		if (node.value.type === 'AssignmentPattern') visit(node.value.right, 'variable', words, shared);
		return;
	}
	for (const [key, value] of Object.entries(node)) {
		const child = namesAField(node, key) ? 'field' : 'variable';
		for (const each of Array.isArray(value) ? value : [value])
			if (isNode(each)) visit(each, child, words, shared);
	}
}

/** The names a file shares with others: what it exports, or its page's globals. */
function sharedNames(tree) {
	const names = new Set();
	const module = tree.body.some(({ type }) => /^(?:Import|Export)/.test(type));
	const add = (pattern) => {
		const words = [];
		visit(pattern, 'variable', words);
		for (const { name, variable } of words) if (variable) names.add(name);
	};
	for (const statement of tree.body) {
		const exported = statement.type.startsWith('Export');
		for (const { local } of statement.specifiers ?? []) if (local.name) names.add(local.name);
		const declared = exported ? statement.declaration : module ? null : statement;
		if (declared?.type === 'VariableDeclaration') declared.declarations.forEach((d) => add(d.id));
		else if (declared?.id) add(declared.id);
	}
	return names;
}

/** The syntax tree of a JavaScript text, a module or a script. */
function parsed(text) {
	const options = {
		ecmaVersion: 'latest',
		allowHashBang: true,
		allowReturnOutsideFunction: true,
		allowAwaitOutsideFunction: true,
		allowSuperOutsideMethod: true
	};
	try {
		return acorn.parse(text, { ...options, sourceType: 'module' });
	} catch {
		return acorn.parse(text, { ...options, sourceType: 'script' });
	}
}

/** The regular expressions of a JavaScript file: a test quotes a message in one. */
function regularExpressions(file, text) {
	const found = [];
	if (!/\.[cm]?js$/.test(file)) return found;
	const nodes = [parsed(text)];
	while (nodes.length) {
		const node = nodes.pop();
		if (node.regex)
			found.push({
				start: node.start + 1,
				end: node.start + 1 + node.regex.pattern.length,
				isRegularExpression: true
			});
		for (const value of Object.values(node))
			for (const each of Array.isArray(value) ? value : [value]) if (isNode(each)) nodes.push(each);
	}
	return found;
}

/** Every word of a JavaScript text, with whether it names a variable of its own. */
function javaScriptWords(text, isPrivate) {
	const tree = parsed(text);
	const words = [];
	visit(tree, 'variable', words);
	// A CommonJS file keeps its top level to itself; a page script shares it.
	const shared = isPrivate ? new Set() : sharedNames(tree);
	return words.map((word) => ({ ...word, variable: word.variable && !shared.has(word.name) }));
}

/**
 * The words of a source file that name variables, for the languages whose grammar
 * tells: Lua, AutoHotkey and JavaScript.
 * @param {string} file Repository-relative path.
 * @param {string} text
 * @returns {Array<{index: number, name: string, variable: boolean, shorthand?: boolean}>|null}
 *   Null for another language.
 */
function wordsOf(file, text) {
	if (/\.(?:js|mjs)$/.test(file)) return javaScriptWords(text, false);
	if (file.endsWith('.cjs')) return javaScriptWords(text, true);
	const read = file.endsWith('.lua') ? luaWords : file.endsWith('.ahk') ? ahkWords : null;
	return read && read(codeOnly(text, sourceBlocks(file, text).flat()));
}

/** Whether AutoHotkey reads two names as one, since it ignores their letter case. */
const ignoresCase = (file) => file.endsWith('.ahk');

/**
 * The one-word British variables of a file that can take their American name: none
 * whose new name the file already gives to something else.
 * @param {string} file
 * @param {string} text
 * @returns {Array<{index: number, name: string, american: string, shorthand?: boolean}>}
 */
function britishVariables(file, text) {
	const words = wordsOf(file, text);
	if (!words) return [];
	const fold = (name) => (ignoresCase(file) ? name.toLowerCase() : name);
	const taken = new Set(words.filter(({ variable }) => variable).map(({ name }) => fold(name)));
	return words
		.filter(({ name, variable }) => variable && isOneWord(name))
		.map((word) => ({ ...word, american: americanName(word.name) }))
		.filter(({ name, american }) => american !== name && !taken.has(fold(american)));
}

/**
 * The one-word British names of the code of a file, a field as much as a variable:
 * for a word that no text and no data holds.
 * @param {string} file
 * @param {string} text
 * @returns {Array<{index: number, name: string, american: string}>}
 */
function britishWords(file, text) {
	const blocks = sourceBlocks(file, text);
	if (!blocks) return [];
	return britishNames(
		codeOnly(
			text,
			blocks.flat().sort((a, b) => a.start - b.start)
		)
	).filter(({ name }) => isOneWord(name));
}

module.exports = {
	americanName,
	britishNames,
	britishVariables,
	britishWords,
	isOneWord,
	regularExpressions
};
