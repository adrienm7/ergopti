// tools/test/coverage/script-units.cjs

/**
 * ==============================================================================
 * MODULE: Units of a Script
 * DESCRIPTION:
 * Lists what of a JavaScript or TypeScript source a check can execute: its
 * lines, its functions and its branches, each with the place that tells it ran.
 *
 * FEATURES & RATIONALE:
 * 1. A line counts when a statement begins on it. A comment, an import, a type
 *    and a brace execute nothing, and a declared function is counted as one.
 * 2. A branch is a way the code can go: each side of a condition, each operand
 *    of `&&`, `||` and `??` after the first, each case, the body of a loop and of
 *    a `catch`. V8 does not count default values, so none is listed. An `if` without `else` has two sides as well:
 *    « past » it ran when the condition was read more often than its body.
 * 3. V8 counts by block, so a place is an offset: the first character of what
 *    would run.
 * ==============================================================================
 */

'use strict';

const { parse } = require('@babel/parser');

const SILENT = new Set([
	'BlockStatement',
	'EmptyStatement',
	'FunctionDeclaration',
	'ImportDeclaration',
	'ExportAllDeclaration',
	'ExportNamedDeclaration',
	'ExportDefaultDeclaration',
	'LabeledStatement'
]);
const TYPE_ONLY = /^(?:TS|Declare)(?!NonNull|As|Satisfies|Export|Enum)/;
const COMMENT = /^Comment(?:Block|Line)$/;
const LOOP = /^(?:For|ForIn|ForOf|While|DoWhile)Statement$/;
const FUNCTION =
	/^(?:FunctionDeclaration|FunctionExpression|ArrowFunctionExpression|(?:Object|Class|ClassPrivate)Method)$/;

/** The syntax tree of a source. */
function treeOf(source, file) {
	return parse(source, {
		sourceType: file.endsWith('.mjs') || file.endsWith('.ts') ? 'module' : 'unambiguous',
		allowReturnOutsideFunction: true,
		allowAwaitOutsideFunction: true,
		attachComment: false,
		plugins: file.endsWith('.ts') ? ['typescript'] : []
	}).program;
}

/** The ways a node opens: the node each begins with, or the pair an absent `else` is told by. */
function waysOf(node) {
	const { type } = node;
	if (type === 'IfStatement')
		return [node.consequent, node.alternate || { of: node, past: node.consequent }];
	if (type === 'ConditionalExpression') return [node.consequent, node.alternate];
	if (type === 'LogicalExpression') return [node.right];
	if (type === 'SwitchStatement') return node.cases;
	if (type === 'CatchClause') return [node.body];
	return LOOP.test(type) ? [node.body] : [];
}

/** The nodes directly under a node. */
function childrenOf(node) {
	return Object.values(node)
		.flat()
		.filter((child) => typeof child?.type === 'string' && typeof child.start === 'number')
		.filter(({ type }) => !TYPE_ONLY.test(type) && !COMMENT.test(type));
}

/** Gives the line of an offset of a text, the first one being 1. */
function lineFinder(text) {
	const starts = [0];
	for (let at = text.indexOf('\n'); at !== -1; at = text.indexOf('\n', at + 1)) starts.push(at + 1);
	return (offset) => {
		let [low, high] = [0, starts.length];
		while (high - low > 1) {
			const middle = (low + high) >> 1;
			if (starts[middle] <= offset) low = middle;
			else high = middle;
		}
		return low + 1;
	};
}

/** Gathers the units of one source, tree by tree. */
class UnitCollector {
	constructor(text) {
		this.lineAt = lineFinder(text);
		this.lines = new Map();
		this.functions = [];
		this.branches = [];
		// Where what begins at an offset stops: a compiled text is only known by its map.
		this.ends = new Map();
	}

	/** Counts what begins at a node as a line of its own. */
	addLine(node) {
		const line = this.lineAt(node.start);
		if (!this.lines.has(line)) this.lines.set(line, []);
		this.lines.get(line).push(this.place(node));
	}

	/** Counts a way the code can go. */
	addBranch(line, way) {
		this.branches.push([line, way]);
	}

	/** The place of a node: its offset, whose end is kept. */
	place({ start, end }) {
		this.ends.set(start, Math.max(end, this.ends.get(start) ?? 0));
		return start;
	}

	/** Gathers the units of a tree. */
	visit(node, name = null) {
		if (/Statement$|Declaration$/.test(node.type) && !SILENT.has(node.type)) this.addLine(node);
		const line = this.lineAt(node.start);
		if (FUNCTION.test(node.type)) {
			const own = node.id?.name || (node.key && !node.computed ? node.key.name : null) || name;
			this.functions.push([line, this.place(node.body), own || '(anonymous)']);
			// The value of an arrow function runs like a statement of its own.
			if (node.body.type !== 'BlockStatement') this.addLine(node.body);
		}
		for (const way of waysOf(node)) {
			const past = way.past && { of: this.place(way.of), past: this.place(way.past) };
			this.addBranch(line, past || this.place(way));
		}
		const given = node.type === 'VariableDeclarator' ? node.id.name : node.key?.name;
		for (const child of childrenOf(node)) this.visit(child, given);
	}

	/** What was gathered. */
	units() {
		const { functions, branches, ends } = this;
		return { lines: [...this.lines].sort((a, b) => a[0] - b[0]), functions, branches, ends };
	}
}

/**
 * Lists the units of a source.
 * @param {string} source Its text.
 * @param {string} file Its name, which says the language.
 * @returns {{lines: [number, number[]][], functions: [number, number, string][], branches: [number, number|{of: number, past: number}][], ends: Map<number, number>}}
 *   Each with its line first: the offsets of the statements beginning there, the start and the name of a function, the place of a branch.
 */
function scriptUnits(source, file) {
	const collector = new UnitCollector(source);
	collector.visit(treeOf(source, file));
	return collector.units();
}

/** The top-level pieces of a source, which an evaluation out of its file keeps whole. */
function scriptPieces(source, file) {
	return treeOf(source, file).body.map((node) => {
		const inner = /^Export(?:Named|Default)Declaration$/.test(node.type) && node.declaration;
		return inner ? [inner.start, inner.end] : [node.start, node.end];
	});
}

module.exports = { lineFinder, scriptPieces, scriptUnits, treeOf, UnitCollector };
