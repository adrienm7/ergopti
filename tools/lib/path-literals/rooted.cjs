// tools/lib/path-literals/rooted.cjs

/**
 * ==============================================================================
 * MODULE: Rooted Joins
 * DESCRIPTION:
 * Shortens the joins a converted JavaScript source is left with:
 *   path.join(ROOT, repoPath('{tools.test}/x.cjs'), a)   repoAbs('tools.test', 'x.cjs', a)
 *
 * FEATURES & RATIONALE:
 * 1. Same value: only a constant that is the root the reader itself gives, under a
 *    name the source binds once, is replaced.
 * 2. Nothing is left behind: the root, the path module and the reader a source no
 *    longer uses go with the last join that used them.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

/** How often a tree names a value: a key and a member of another object are no use of it. */
function useCount(nodes, name) {
	let count = 0;
	for (const { node, parents } of nodes) {
		if (node.type !== 'Identifier' || node.name !== name) continue;
		const parent = parents.at(-1);
		const isMember = parent.type === 'MemberExpression' && parent.property === node;
		const isKey = parent.type === 'ObjectProperty' && parent.key === node && parent.value !== node;
		if ((isMember || isKey) && !parent.computed) continue;
		count++;
	}
	return count;
}

/** Whether a name stands where its parent binds it, by the kind of the parent. */
const BINDS = {
	VariableDeclarator: (parent, node) => parent.id === node,
	AssignmentPattern: (parent, node) => parent.left === node,
	AssignmentExpression: (parent, node) => parent.left === node,
	ObjectProperty: (parent, node, above) => parent.value === node && above.type === 'ObjectPattern'
};
const isParameter = (parent, node) => /Function/.test(parent.type) && parent.params.includes(node);
const ALWAYS_BINDS = /^(?:Import\w*Specifier|ArrayPattern|RestElement|CatchClause)$/;

/** How often a tree binds a name: declarations, parameters and patterns. */
function bindingCount(nodes, name) {
	return nodes.filter(({ node, parents }) => {
		if (node.type !== 'Identifier' || node.name !== name) return false;
		const parent = parents.at(-1);
		if (ALWAYS_BINDS.test(parent.type) || isParameter(parent, node)) return true;
		return BINDS[parent.type]?.(parent, node, parents.at(-2)) ?? false;
	}).length;
}

/** How a source loads the reader. */
const READER = /^require\('(?:#paths|[./\w-]*\/repo-paths\.cjs)'\)$/;

/** The names a source gives the reader, and its expansion taken alone. */
function readerNames(text) {
	const module = String.raw`'(?:#paths|[./\w-]*\/repo-paths\.cjs)'`;
	const named = (pattern) => [...text.matchAll(new RegExp(pattern, 'g'))].map((match) => match[1]);
	return {
		objects: [
			...named(String.raw`const (\w+) = require\(${module}\)`),
			...named(String.raw`import (\w+) from ${module}`)
		],
		expands: named(String.raw`\bexpand: (\w+)[^}]*\} = require\(${module}\)`)
	};
}

/** The folder of a source, as it asks for it. */
const OWN_FOLDER =
	/^(?:__dirname|(?:path\.)?dirname\(fileURLToPath\(import\.meta\.url\)\)|import\.meta\.dirname)$/;

/** Whether an expression is the repository root: the reader's, or a climb that ends there. */
function isRoot(node, text, dir) {
	const written = (each) => text.slice(each.start, each.end);
	const [, owner] = /^(.+)\.REPO_ROOT$/.exec(written(node)) ?? [];
	if (owner && (READER.test(owner) || readerNames(text).objects.includes(owner))) return true;
	if (node.type !== 'CallExpression' || !joinOf(node, text)) return false;
	const [own, ...steps] = node.arguments;
	if (!own || !OWN_FOLDER.test(written(own))) return false;
	if (!steps.every((step) => step.type === 'StringLiteral')) return false;
	return /^\.\/?$/.test(path.posix.join(dir, ...steps.map((step) => step.value)));
}

/** The names a source gives the repository root, each bound once. */
function rootNames(nodes, text, dir) {
	const names = [];
	for (const { node, parents } of nodes) {
		if (node.type !== 'VariableDeclarator' || node.id.type !== 'Identifier') continue;
		if (parents.at(-2)?.type !== 'Program' || !node.init) continue;
		if (isRoot(node.init, text, dir)) names.push(node.id.name);
	}
	return names.filter((name) => bindingCount(nodes, name) === 1);
}

/** What the reader is asked in `repoPath('{id}/rest')` or `rel('id', 'rest')`, as arguments. */
function askedOf(node, text) {
	if (node.type !== 'CallExpression') return null;
	const { objects, expands } = readerNames(text);
	const called = text.slice(node.callee.start, node.callee.end);
	const asks = (member) => objects.some((name) => called === `${name}.${member}`);
	const args = node.arguments;
	if (asks('rel')) return args.map(({ start, end }) => text.slice(start, end));
	if (!(asks('expand') || expands.includes(called)) || args[0].type !== 'StringLiteral')
		return null;
	const [, id, below] = /^\{([\w.-]+)\}(?:\/([^'\\{}]+))?$/.exec(args[0].value) ?? [];
	return id ? [id, below].filter(Boolean).map((part) => `'${part}'`) : null;
}

/** The function of the path module a call names, or an empty text. */
function joinOf({ callee }, text) {
	const [, name] = /^(?:path\.)?(join|resolve)$/.exec(text.slice(callee.start, callee.end)) ?? [];
	if (!name || callee.type !== 'Identifier') return name ?? '';
	const taken = new RegExp(`\\{[^}]*\\b${name}\\b[^}]*\\}(?: = require\\(| from )'(?:node:)?path'`);
	return taken.test(text) ? name : '';
}

/** The edits that turn the joins of the root into absolute reads. */
function joinEdits(nodes, text, roots, abs) {
	const edits = [];
	for (const { node } of nodes) {
		if (node.type !== 'CallExpression' || !roots.includes(node.arguments[0]?.name)) continue;
		const [, folder, ...rest] = node.arguments;
		const join = folder && joinOf(node, text);
		// An absolute part would restart a resolve, never a join.
		if (!join || (join === 'resolve' && rest.length)) continue;
		const asked = askedOf(folder, text);
		if (!asked) continue;
		const parts = [...asked, ...rest.map(({ start, end }) => text.slice(start, end))];
		edits.push({ start: node.start, end: node.end, text: `${abs()}(${parts.join(', ')})` });
	}
	return edits.filter(
		(edit) =>
			!edits.some((other) => other !== edit && other.start <= edit.start && edit.end <= other.end)
	);
}

/** The one declaration or import of a top statement that has no other, or undefined. */
function soleBinding({ node, parents }) {
	if (parents.at(-1)?.type !== 'Program' || node.type.startsWith('Export')) return undefined;
	const bindings = node.declarations ?? node.specifiers ?? [];
	return bindings.length === 1 ? bindings[0] : undefined;
}

/** The edit that takes the members nothing uses any more out of a load of the reader. */
function memberEdits({ id, init }, isLeft, text) {
	if (id.type !== 'ObjectPattern' || !READER.test(text.slice(init.start, init.end))) return [];
	const kept = id.properties.filter(({ value }) => !isLeft(value.name));
	if (!kept.length || kept.length === id.properties.length) return [];
	const members = kept.map(({ start, end }) => text.slice(start, end)).join(', ');
	return [{ start: id.start, end: id.end, text: `{ ${members} }` }];
}

/**
 * The edits that remove what the shortened joins were the last to use: the root, the path
 * module, the expansion. A name is loaded, so one use left is its own declaration.
 */
function unusedEdits(before, after, names, text) {
	const isLeft = (name) => useCount(before, name) !== 1 && useCount(after, name) === 1;
	const edits = [];
	for (const each of after) {
		const only = soleBinding(each);
		if (!only) continue;
		const bound = only.id ?? only.local;
		if (bound.type !== 'Identifier') edits.push(...memberEdits(only, isLeft, text));
		else if (names.includes(bound.name) && isLeft(bound.name)) {
			const lineEnd = text.indexOf('\n', each.node.end) + 1;
			edits.push({ start: startOf(each.node, text), end: lineEnd, text: '' });
		}
	}
	return edits;
}

/** Where a statement starts, with the one comment that documents it alone. */
function startOf(node, text) {
	const doc = (node.leadingComments ?? []).at(-1);
	const isOwn =
		doc && !/={5}|MODULE:/.test(doc.value) && /^\n[^\n]*$/.test(text.slice(doc.end, node.start));
	return isOwn ? text.lastIndexOf('\n', doc.start) + 1 : node.start;
}

/** The edits that take the root from the members a source loads already, in their statement. */
function rootEdits(nodes, text, roots, dir) {
	const declared = nodes
		.filter(({ node, parents }) => {
			const isTop = node.type === 'VariableDeclaration' && parents.at(-1)?.type === 'Program';
			return isTop && node.declarations.length === 1;
		})
		.map(({ node }) => ({ node, ...node.declarations[0] }));
	const members = declared.find(
		({ id, init }) => id.type === 'ObjectPattern' && READER.test(text.slice(init.start, init.end))
	);
	const root = declared.find(({ id, init }) => roots.includes(id.name) && isRoot(init, text, dir));
	if (!members || !root || root.node.leadingComments || root.node.start < members.node.start)
		return [];
	const [first] = members.id.properties;
	const lineEnd = text.indexOf('\n', root.node.end) + 1;
	return [
		{ start: first.start, end: first.start, text: `REPO_ROOT: ${root.id.name}, ` },
		{ start: root.node.start, end: lineEnd, text: '' }
	];
}

/**
 * Shortens the joins of a converted source, and removes the loads it no longer uses.
 * @param {string} original The source before its conversion.
 * @param {string} converted The source after it.
 * @param {object} rules
 * @param {string} rules.dir The folder of the source.
 * @param {(text: string) => object} rules.parse The parser of the codemod.
 * @param {(tree: object) => Iterable<object>} rules.walk Its walk.
 * @param {(text: string, ast: object) => object} rules.readerOf How the source reads the manifest.
 * @param {(text: string, edits: object[]) => string} rules.apply Applies edits.
 * @returns {string}
 */
function shorten(original, converted, { dir, parse, walk, readerOf, apply }) {
	const nodesOf = (text) => [...walk(parse(text).program)];
	const roots = rootNames(nodesOf(original), original, dir);
	let text = converted;
	// A join inside another is shortened by the pass after it.
	for (;;) {
		const ast = parse(text);
		const reader = readerOf(text, ast);
		const edits = joinEdits([...walk(ast.program)], text, roots, reader.abs);
		if (!edits.length) break;
		text = apply(text, [...reader.edits(edits), ...edits]);
	}
	text = apply(text, rootEdits(nodesOf(text), text, roots, dir));
	return apply(text, unusedEdits(nodesOf(original), nodesOf(text), [...roots, 'path'], text));
}

module.exports = { shorten };
