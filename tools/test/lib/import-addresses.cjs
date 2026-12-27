// tools/test/lib/import-addresses.cjs

/**
 * ==============================================================================
 * MODULE: What A Dynamic import() Receives
 * DESCRIPTION:
 * Finds the import() calls that receive a file path where Node wants an address.
 * « /home/me/a.js » is both, so Linux and macOS load it; « D:\\a.js » is read as
 * the protocol « d: », so Windows refuses it. Only the source shows it on Linux.
 *
 * An expression is a path when path, repo-paths, require.resolve or __dirname
 * builds it, directly, through a name or a function of the same file, or at the
 * start of a joined text. What another file hands over is not judged.
 * ==============================================================================
 */

'use strict';

const { parse } = require('@babel/parser');

const PATH_NAMES = new Set(['__dirname', '__filename']);
const PATH_MODULE = /^(node:)?path$|\/repo-paths\.cjs$/;

/**
 * Visits every node of a syntax tree.
 * @param {object} node Where to start.
 * @param {(node: object) => void} visit Called with each node.
 */
function walk(node, visit) {
	visit(node);
	for (const value of Object.values(node))
		for (const child of Array.isArray(value) ? value : [value])
			if (child && typeof child.type === 'string') walk(child, visit);
}

/**
 * The module a declaration requires, or an empty text.
 * @param {object|null} init The value of the declaration.
 * @returns {string} Its specifier.
 */
function requiredModule(init) {
	const required = init?.type === 'CallExpression' && init.callee.name === 'require';
	return required ? (init.arguments[0]?.value ?? '') : '';
}

/**
 * What the names of a file stand for.
 * @param {object} tree The syntax tree of the file.
 * @returns {{makers: Set<string>, values: Map<string, object[]>, calls: object[]}}
 *   Names that make paths, values given to each name, and the import() calls.
 */
function readNames(tree) {
	const makers = new Set();
	const values = new Map();
	const calls = [];
	const give = (name, value) => value && values.set(name, [...(values.get(name) ?? []), value]);
	walk(tree, (node) => {
		if (node.type === 'ImportExpression') calls.push(node);
		else if (node.type === 'ImportDeclaration' && PATH_MODULE.test(node.source.value))
			node.specifiers.forEach((specifier) => makers.add(specifier.local.name));
		else if (node.type === 'FunctionDeclaration') give(node.id?.name, node);
		else if (node.type === 'AssignmentExpression') give(node.left.name, node.right);
		else if (node.type === 'VariableDeclarator') {
			if (!PATH_MODULE.test(requiredModule(node.init))) give(node.id.name, node.init);
			else if (node.id.type === 'Identifier') makers.add(node.id.name);
			else node.id.properties.forEach((property) => makers.add(property.value.name));
		}
	});
	return { makers, values, calls };
}

/**
 * The expressions a function gives back.
 * @param {object} fn A function of any form.
 * @returns {object[]} Its results.
 */
function results(fn) {
	if (fn.body.type !== 'BlockStatement') return [fn.body];
	const found = [];
	walk(fn.body, (node) => {
		if (node.type === 'ReturnStatement' && node.argument) found.push(node.argument);
	});
	return found;
}

/**
 * Tells whether a call makes a path.
 * @param {object} callee What is called.
 * @param {ReturnType<typeof readNames>} names What the names of its file stand for.
 * @param {(nodes: object[]) => boolean} any Tells whether one of them is a path.
 * @returns {boolean} True for a path.
 */
function callMakesPath(callee, names, any) {
	if (callee.type === 'Identifier') {
		const functions = (names.values.get(callee.name) ?? []).filter((one) => 'body' in one);
		return names.makers.has(callee.name) || any(functions.flatMap(results));
	}
	const owner = callee.object?.name;
	return names.makers.has(owner) || (owner === 'require' && callee.property.name === 'resolve');
}

/** How each kind of expression is judged; the others are never a path. */
const JUDGES = {
	Identifier: (node, names, any) =>
		PATH_NAMES.has(node.name) || any(names.values.get(node.name) ?? []),
	CallExpression: (node, names, any) => callMakesPath(node.callee, names, any),
	MemberExpression: (node, names) => names.makers.has(node.object.name),
	TemplateLiteral: (node, names, any) =>
		node.quasis[0].value.raw === '' && any(node.expressions.slice(0, 1)),
	BinaryExpression: (node, names, any) => any([node.left]),
	ConditionalExpression: (node, names, any) => any([node.consequent, node.alternate]),
	LogicalExpression: (node, names, any) => any([node.left, node.right])
};

/**
 * Tells whether an expression is a file path.
 * @param {object} node The expression.
 * @param {ReturnType<typeof readNames>} names What the names of its file stand for.
 * @param {Set<object>} [seen] Expressions already judged, so a loop ends.
 * @returns {boolean} True for a path.
 */
function isPath(node, names, seen = new Set()) {
	const judge = JUDGES[node.type];
	if (!judge || seen.has(node)) return false;
	seen.add(node);
	return judge(node, names, (nodes) => nodes.some((one) => isPath(one, names, seen)));
}

/**
 * The import() calls of a source that receive a file path.
 * @param {string} source A JavaScript file.
 * @returns {number[]} Their line numbers.
 */
function pathImports(source) {
	if (!source.includes('import(')) return [];
	const tree = parse(source, {
		sourceType: 'unambiguous',
		allowReturnOutsideFunction: true,
		createImportExpressions: true,
		errorRecovery: true
	});
	const names = readNames(tree.program);
	return names.calls
		.filter((call) => isPath(call.source, names))
		.map((call) => call.loc.start.line);
}

module.exports = { pathImports };
