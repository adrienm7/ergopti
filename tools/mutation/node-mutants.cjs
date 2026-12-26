// tools/mutation/node-mutants.cjs

/**
 * ==============================================================================
 * MODULE: Node Mutation Operators
 * DESCRIPTION:
 * Lists every mutant of a JavaScript source file, with the operators the Lua
 * and AutoHotkey lanes use, found on the syntax tree Babel gives.
 *
 * FEATURES & RATIONALE:
 * 1. The words of a log line or of an error, and the path of a module, are left
 *    alone: changing them says nothing about behaviour. The call that logs and
 *    the throw are still removed.
 * 2. JavaScript writes some of the Lua constructs another way, so the same
 *    operators also cover the conditional expression, the value of an arrow
 *    function, a regular expression (a Lua pattern is a string) and `throw`.
 * 3. A mutant names where to look for its coverage when its own place misleads:
 *    V8 leaves `|| b` out of the executed ranges when `b` was not needed.
 * ==============================================================================
 */

'use strict';

const { parse } = require('@babel/parser');

const SWAPS = {
	'<': [['<=', '>='], 'comparison'],
	'>': [['>=', '<='], 'comparison'],
	'<=': [['<', '>'], 'comparison'],
	'>=': [['>', '<'], 'comparison'],
	'==': [['!='], 'comparison'],
	'!=': [['=='], 'comparison'],
	'===': [['!=='], 'comparison'],
	'!==': [['==='], 'comparison'],
	'+': [['-'], 'arithmetic'],
	'-': [['+'], 'arithmetic'],
	'*': [['/'], 'arithmetic'],
	'/': [['*'], 'arithmetic'],
	'%': [['*'], 'arithmetic'],
	'**': [['*'], 'arithmetic'],
	'+=': [['-='], 'arithmetic'],
	'-=': [['+='], 'arithmetic'],
	'&&': [['||'], 'logic'],
	'||': [['&&'], 'logic'],
	'??': [['&&'], 'logic']
};
const LOOPS = ['WhileStatement', 'DoWhileStatement', 'ForStatement'];
const LOG_NAME = /^(?:console|_?log(?:ger|s)?(?:[A-Z_]\w*)?|Logger|LOG|stdout|stderr)$/;
const ERROR_NAME = /(?:Error|Exception)$|^(?:fail|die|warn|refuse)$/;
const ASSERT_NAME = /^assert/;
// What may stand between an operand and its operator.
const TRIVIA = /^(?:\s|\)|\/\*[^]*?\*\/|\/\/[^\n]*)*/;
const EMPTY_VALUES = /^(?:undefined|null|true|false|''|""|``|void 0)$/;

/** The syntax tree of a script or a module. */
function syntaxTree(source) {
	return parse(source, {
		sourceType: 'unambiguous',
		allowReturnOutsideFunction: true,
		allowAwaitOutsideFunction: true
	});
}

/** Whether a source is valid JavaScript. */
function parses(source) {
	try {
		syntaxTree(source);
		return true;
	} catch (error) {
		if (error instanceof SyntaxError) return false;
		throw error;
	}
}

/** The names of a callee, outermost first: `a.b.c` gives a, b, c. */
function calleeNames(node) {
	if (node.type === 'Identifier') return [node.name];
	if (node.type === 'Import') return ['require'];
	if (!/MemberExpression$/.test(node.type)) return [];
	const own = node.computed ? [] : [node.property.name];
	return [...calleeNames(node.object), ...own];
}

/** The arguments of a call holding only wording or a module's path. */
function wordingArguments({ callee, arguments: values }) {
	const names = calleeNames(callee);
	const last = names.at(-1) || '';
	if (names[0] === 'require' || ERROR_NAME.test(last)) return values;
	if (names.some((name) => LOG_NAME.test(name))) return values;
	if (!ASSERT_NAME.test(names[0] || '')) return [];
	// The message of an assertion is its last argument, after the values it compares.
	const compared = names.length === 1 || last === 'ok' ? 1 : 2;
	return values.slice(compared);
}

/** The nodes directly below one, module paths left out. */
function children(node) {
	const found = [];
	for (const [key, value] of Object.entries(node)) {
		if (key === 'source' || key === 'loc' || key.endsWith('Comments')) continue;
		for (const child of Array.isArray(value) ? value : [value])
			if (typeof child?.type === 'string' && child.start !== undefined) found.push(child);
	}
	return found;
}

/** Mutants of the operator between two operands. */
function binaryMutants({ source, add }, node, kept) {
	const swap = SWAPS[node.operator];
	// A message is often joined with `+`: its wording, not a sum.
	if (!swap || (kept && node.operator === '+')) return;
	const start =
		node.left.end + TRIVIA.exec(source.slice(node.left.end, node.right.start))[0].length;
	const reach = node.type === 'LogicalExpression' ? node.left.start : start;
	for (const replacement of swap[0])
		add(start, start + node.operator.length, replacement, swap[1], reach);
}

/** A sign or a negation removed. */
function unaryMutants({ add }, node) {
	const operator = { '-': 'sign', '!': 'negation' }[node.operator];
	if (operator) add(node.start, node.start + 1, '', operator);
}

/** An increment turned into a decrement and back. */
function updateMutants({ add }, node) {
	const start = node.prefix ? node.start : node.end - node.operator.length;
	add(start, start + 2, node.operator === '++' ? '--' : '++', 'arithmetic');
}

/** A string or a template emptied, or filled when it was empty. */
function textMutants({ source, add }, node, kept) {
	if (kept) return;
	const quote = node.type === 'TemplateLiteral' ? '`' : "'";
	const empty = node.end - node.start === 2;
	add(node.start, node.end, empty ? `${quote}mutated${quote}` : quote + quote, 'string');
}

/** A whole condition forced: a loop only to false, since true never ends. */
function conditionMutants({ add }, node) {
	if (!node.test || node.test.type === 'BooleanLiteral') return;
	for (const forced of LOOPS.includes(node.type) ? ['false'] : ['true', 'false'])
		add(node.test.start, node.test.end, forced, 'condition');
}

/** A returned value replaced by nothing. */
function returnMutants({ source, add }, value) {
	if (!value || value.type === 'BlockStatement') return;
	if (!EMPTY_VALUES.test(source.slice(value.start, value.end)))
		add(value.start, value.end, 'undefined', 'return');
}

/** A call made for its effect, removed. */
function statementMutants({ add }, { expression }) {
	const called = expression.type === 'AwaitExpression' ? expression.argument : expression;
	if (/^(?:Optional)?CallExpression$/.test(called.type) && called.callee.type !== 'Super')
		add(expression.start, expression.end, 'void 0', 'statement');
}

/** The mutants of one node by its type. */
const BY_TYPE = {
	BinaryExpression: binaryMutants,
	LogicalExpression: binaryMutants,
	AssignmentExpression: binaryMutants,
	UnaryExpression: unaryMutants,
	UpdateExpression: updateMutants,
	StringLiteral: textMutants,
	TemplateLiteral: textMutants,
	IfStatement: conditionMutants,
	ConditionalExpression: conditionMutants,
	WhileStatement: conditionMutants,
	DoWhileStatement: conditionMutants,
	ForStatement: conditionMutants,
	ExpressionStatement: statementMutants,
	ReturnStatement: (context, node) => returnMutants(context, node.argument),
	ArrowFunctionExpression: (context, node) => returnMutants(context, node.body),
	ThrowStatement: ({ add }, node) => add(node.start, node.end, '{}', 'statement'),
	RegExpLiteral: ({ add }, node) => add(node.start, node.end, '/(?!)/', 'string'),
	BooleanLiteral: ({ add }, node) => add(node.start, node.end, String(!node.value), 'boolean'),
	NumericLiteral: ({ add }, node) => add(node.start, node.end, String(node.value + 1), 'number')
};

/** Visits a tree, remembering whether a string there is only wording. */
function visit(context, node, kept) {
	BY_TYPE[node.type]?.(context, node, kept);
	const wording = node.arguments && node.callee ? wordingArguments(node) : [];
	const inside = kept && !/Function/.test(node.type);
	for (const child of children(node)) visit(context, child, inside || wording.includes(child));
}

/** The line of every offset, by dichotomy over the line starts. */
function lineFinder(source) {
	const starts = [0];
	for (let at = source.indexOf('\n'); at !== -1; at = source.indexOf('\n', at + 1))
		starts.push(at + 1);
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

/**
 * Lists the mutants of one JavaScript file, in source order.
 * @param {string} source File text.
 * @returns {{start: number, end: number, reach: number, line: number, endLine: number, original: string, replacement: string, operator: string}[]}
 */
function listNodeMutants(source) {
	const mutants = [];
	const lineAt = lineFinder(source);
	const add = (start, end, replacement, operator, reach = start) => {
		const original = source.slice(start, end);
		if (original === replacement) return;
		const [line, endLine] = [lineAt(start), lineAt(end)];
		mutants.push({ start, end, reach, line, endLine, original, replacement, operator });
	};
	visit({ source, add }, syntaxTree(source).program, false);
	return mutants.sort((left, right) => left.start - right.start || right.end - left.end);
}

module.exports = { listNodeMutants, parses };
