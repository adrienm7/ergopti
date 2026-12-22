// tools/lib/quality/js-facts.cjs

/**
 * ==============================================================================
 * MODULE: JavaScript and TypeScript Facts
 * DESCRIPTION:
 * Reads one JavaScript or TypeScript file with @babel/parser and returns what
 * the code quality ratchet measures: its functions (length and McCabe
 * complexity), the names it exports, the relative modules it imports and its
 * token stream for the clone index.
 *
 * FEATURES & RATIONALE:
 * 1. Parsed, not matched: a function is an AST node, so a brace in a string or
 *    a regular expression never opens one.
 * 2. Module first, script second: a file that is not a valid module (a
 *    classic browser script with a top-level `return`, a CommonJS file using
 *    `with`) is re-read as a script; a file neither accepts is an error.
 * 3. A branch counts in the function that owns it, never in a nested one.
 * 4. The wrapper of a browser module, « var X = (function () { … })() », is the
 *    file's scope, as an ES module's top level is: its inner functions are
 *    measured and its length is the file's (long_file). Only a synchronous
 *    function invoked where the file's own statements stand is one; an async
 *    main or an invocation inside a function is a procedure like any other.
 *    A wrapper's own branches still count, so a procedure cannot hide in it.
 * ==============================================================================
 */

'use strict';

const babel = require('@babel/parser');

const FUNCTION_TYPES = new Set([
	'FunctionDeclaration',
	'FunctionExpression',
	'ArrowFunctionExpression',
	'ObjectMethod',
	'ClassMethod',
	'ClassPrivateMethod'
]);

const BRANCH_TYPES = new Set([
	'IfStatement',
	'ConditionalExpression',
	'ForStatement',
	'ForInStatement',
	'ForOfStatement',
	'WhileStatement',
	'DoWhileStatement',
	'CatchClause',
	'LogicalExpression'
]);

const SKIPPED_KEYS = new Set(['loc', 'start', 'end', 'extra', 'tokens', 'comments']);

/**
 * Parses a file as a module, else as a script.
 * @param {string} rel Repository-relative path (its extension picks TypeScript).
 * @param {string} text
 * @returns {object} The Babel File node, tokens included.
 */
function parse(rel, text) {
	const options = {
		allowReturnOutsideFunction: true,
		allowAwaitOutsideFunction: true,
		allowImportExportEverywhere: true,
		plugins: /\.[mc]?ts$/.test(rel) ? ['typescript'] : ['jsx'],
		tokens: true
	};
	try {
		return babel.parse(text, { ...options, sourceType: 'module' });
	} catch (moduleError) {
		try {
			return babel.parse(text, { ...options, sourceType: 'script' });
		} catch {
			throw new Error(`${rel}: does not parse: ${moduleError.message}`);
		}
	}
}

/** The child nodes of an AST node. */
function children(node) {
	const out = [];
	for (const [key, value] of Object.entries(node)) {
		if (SKIPPED_KEYS.has(key) || !value || typeof value !== 'object') continue;
		if (Array.isArray(value)) {
			for (const child of value) if (child && typeof child.type === 'string') out.push(child);
		} else if (typeof value.type === 'string') out.push(value);
	}
	return out;
}

/** Calls visit(node) for every node of the tree, parents first. */
function walk(root, visit) {
	const stack = [root];
	while (stack.length) {
		const node = stack.pop();
		visit(node);
		stack.push(...children(node).reverse());
	}
}

/** The expression a top-level statement evaluates or stores, or null. */
function topLevelValues(statement) {
	if (/^Export(Named|Default)Declaration$/.test(statement.type))
		return statement.declaration ? topLevelValues(statement.declaration) : [];
	if (statement.type === 'VariableDeclaration') return statement.declarations.map((d) => d.init);
	if (statement.type !== 'ExpressionStatement') return [];
	const { expression } = statement;
	return [expression.type === 'AssignmentExpression' ? expression.right : expression];
}

/** The function an expression defines and invokes on the spot, or null. */
function invokedFunction(expression) {
	if (!expression) return null;
	// « !function () { … }() » and « void function () { … }() »
	if (expression.type === 'UnaryExpression') return invokedFunction(expression.argument);
	if (expression.type !== 'CallExpression') return null;
	const { callee } = expression;
	// « (function () { … }).call(this) »
	const target = callee.type === 'MemberExpression' ? callee.object : callee;
	return /^(Arrow)?FunctionExpression$/.test(target.type) ? target : null;
}

/** The functions that only give a classic script its module scope. */
function moduleWrappers(ast) {
	return new Set(
		ast.program.body
			.flatMap(topLevelValues)
			.map(invokedFunction)
			.filter((fn) => fn && !fn.async && !fn.generator)
	);
}

/**
 * The functions of a program with their length and complexity. A module
 * wrapper has no length of its own: the file's is measured.
 * @param {object} ast
 * @returns {{line: number, lines: number, complexity: number}[]}
 */
function functionsOf(ast) {
	const functions = [];
	const wrappers = moduleWrappers(ast);
	const visit = (node, owner) => {
		let current = owner;
		if (FUNCTION_TYPES.has(node.type)) {
			current = {
				line: node.loc.start.line,
				lines: wrappers.has(node) ? 0 : node.loc.end.line - node.loc.start.line + 1,
				complexity: 1
			};
			functions.push(current);
		} else if (current && isBranch(node)) current.complexity++;
		for (const child of children(node)) visit(child, current);
	};
	visit(ast.program, null);
	return functions;
}

function isBranch(node) {
	return BRANCH_TYPES.has(node.type) || (node.type === 'SwitchCase' && node.test !== null);
}

/** The name of a member expression `object.property`, or null. */
function memberPath(node) {
	if (node.type === 'Identifier') return node.name;
	if (node.type !== 'MemberExpression' || node.computed || node.property.type !== 'Identifier')
		return null;
	const object = memberPath(node.object);
	return object === null ? null : `${object}.${node.property.name}`;
}

/** The names an `export …` declaration without a source introduces. */
function declaredExports(node) {
	const d = node.declaration;
	if (!d) return (node.specifiers || []).map((s) => s.exported && s.exported.name).filter(Boolean);
	if (d.id && d.id.name) return [d.id.name];
	return (d.declarations || []).map((v) => v.id && v.id.name).filter(Boolean);
}

/** The names a CommonJS assignment exports. */
function assignedExports(node) {
	const target = memberPath(node.left);
	if (target === 'module.exports' && node.right.type === 'ObjectExpression')
		return node.right.properties.map((p) => p.key && (p.key.name || p.key.value)).filter(Boolean);
	const field = /^(?:module\.)?exports\.([\w$]+)$/.exec(target || '');
	return field ? [field[1]] : [];
}

/** The module a call imports (`require('x')`, `import('x')`), or null. */
function calledImport(node) {
	const callee = node.callee;
	const imports =
		callee.type === 'Import' || (callee.type === 'Identifier' && callee.name === 'require');
	const arg = node.arguments[0];
	return imports && arg && arg.type === 'StringLiteral' ? arg.value : null;
}

const MODULE_READERS = {
	ImportDeclaration: (node) => ({ imports: [node.source.value] }),
	ExportAllDeclaration: (node) => ({ imports: [node.source.value] }),
	ExportNamedDeclaration: (node) =>
		node.source ? { imports: [node.source.value] } : { exports: declaredExports(node) },
	CallExpression: (node) => ({ imports: [calledImport(node)] }),
	AssignmentExpression: (node) => ({ exports: assignedExports(node) })
};

/**
 * The names a program exports and the relative modules it imports.
 * @param {object} ast
 * @returns {{exports: string[], imports: string[]}}
 */
function moduleOf(ast) {
	const exports = new Set();
	const imports = [];
	walk(ast.program, (node) => {
		const reader = MODULE_READERS[node.type];
		if (!reader) return;
		const found = reader(node);
		for (const name of found.exports || []) exports.add(name);
		for (const spec of found.imports || [])
			if (typeof spec === 'string' && spec.startsWith('.')) imports.push(spec);
	});
	return { exports: [...exports], imports };
}

/** The code tokens of a program (comments left out) with their line. */
function tokensOf(ast) {
	return ast.tokens
		.filter((t) => t.type !== 'CommentLine' && t.type !== 'CommentBlock')
		.map((t) => ({
			value: t.value === undefined || t.value === null ? t.type.label : String(t.value),
			line: t.loc.start.line
		}));
}

/**
 * Reads one JavaScript or TypeScript file.
 * @param {string} rel
 * @param {string} text
 * @returns {{functions: object[], exports: string[], imports: string[], tokens: object[]}}
 */
function jsFacts(rel, text) {
	const ast = parse(rel, text);
	return { functions: functionsOf(ast), ...moduleOf(ast), tokens: tokensOf(ast) };
}

module.exports = { jsFacts };
