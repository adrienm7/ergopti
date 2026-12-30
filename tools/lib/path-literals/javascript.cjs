// tools/lib/path-literals/javascript.cjs

/**
 * ==============================================================================
 * MODULE: Path Literals Of JavaScript
 * DESCRIPTION:
 * Turns the path literals of a Node source into reads of the paths manifest:
 *   '<its folder>/x.cjs'                  repoPath('{tools.test}/x.cjs')
 *   `${a}/tools/test`                     `${a}/${repoPath('{tools.test}')}`
 *   path.join(ROOT, '<root>', '<folder>') path.join(ROOT, repoPath('{ergoptia}'))
 *   path.resolve(__dirname, '..', '..')   require('#paths').REPO_ROOT
 *   require('../../apps/x.cjs')           require(repoAbs('{…}/x.cjs'))
 *
 * FEATURES & RATIONALE:
 * 1. A real parser: a literal is judged by its place in the syntax tree, so a
 *    property key, a directive, an import and an argument each get what the
 *    language allows there.
 * 2. Same value: each edit expands to the text it replaces; the caller checks
 *    it, and that the result still parses.
 * 3. What a call cannot stand for (a static import, a page's script, a pattern)
 *    is left with its reason.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const parser = require('@babel/parser');
const { isWritten } = require('./hits.cjs');

/** The import of the paths module that the root package.json declares. */
const PATHS_IMPORT = '#paths';

/** The default names the codemod binds in a file that reads no path yet. */
const EXPAND = 'repoPath';
const ABS = 'repoAbs';

/**
 * Parses a source, in its own module system.
 * @param {string} text The source.
 * @returns {object} The Babel file.
 */
function parse(text) {
	return parser.parse(text, {
		sourceType: 'unambiguous',
		allowReturnOutsideFunction: true,
		plugins: ['jsx', 'typescript']
	});
}

/** Every node of a tree with its chain of parents, the nearest last. */
function* walk(node, parents = []) {
	yield { node, parents };
	for (const key of Object.keys(node)) {
		if (key === 'loc' || key.endsWith('Comments') || key === 'extra') continue;
		for (const child of [].concat(node[key]))
			if (child && typeof child.type === 'string') yield* walk(child, [...parents, node]);
	}
}

const isRequire = (node) =>
	node?.type === 'CallExpression' && node.callee.name === 'require' && node.arguments.length === 1;

/**
 * What joins paths in one source: `path.join` and `path.resolve`, called or destructured, under
 * the name the source imports `path` by, and a helper of its own that hands every argument to one
 * of them, `const P = (...parts) => path.join(ROOT, ...parts)`. Never the join of a list.
 * @param {string} text The source.
 * @returns {(node: object) => boolean}
 */
function makeIsJoin(text) {
	const names = (pattern) => [...text.matchAll(pattern)].map((match) => match[1]);
	const owners = new Set(['path', 'posix', 'win32']);
	for (const name of names(/\b(\w+) = require\('(?:node:)?path'\)/g)) owners.add(name);
	const functions = new Set(['join', 'resolve']);
	const helper = /\b(\w+) = \(\.\.\.(\w+)\) =>[^;]*?\b\w+\.(?:join|resolve)\((?:\w+, )?\.\.\.\2\)/g;
	for (const name of names(helper)) functions.add(name);
	return (node) => {
		if (node?.type !== 'CallExpression') return false;
		const { type, name, object, property } = node.callee;
		if (type === 'Identifier') return functions.has(name);
		const owner = object?.property?.name ?? object?.name;
		return owners.has(owner ?? '') && /^(?:join|resolve)$/.test(property.name);
	};
}

/** Whether a node is the folder of the source: `__dirname`, or what an ES module writes for it. */
function isOwnFolder(node, text) {
	return (
		node?.name === '__dirname' ||
		text.slice(node?.start, node?.end) === 'path.dirname(fileURLToPath(import.meta.url))'
	);
}

/** Whether the source runs in Node: a page's script has no manifest to read. */
function runsInNode(rel, ast) {
	if (/\.(?:cjs|mjs)$/.test(rel)) return true;
	return ast.program.body.some(
		(node) => node.type === 'ImportDeclaration' && /^(?:node:|fs$|path$)/.test(node.source.value)
	);
}

/**
 * How a file reads the manifest already, and what it must import to do so.
 * @param {object} context The file: text, tree, how it names the paths module.
 * @returns {{expand: () => string, abs: () => string, root: () => string,
 *   edits: (uses: object[]) => object[]}} `edits` loads the module above the given uses.
 */
function makeReader({ text, ast, specifier }) {
	const esm = ast.program.sourceType === 'module';
	const used = new Set(text.match(/[\w$]+/g));
	const isPaths = (value) => value === PATHS_IMPORT || value.endsWith('/repo-paths.cjs');
	const bindings = { object: null, names: {}, pattern: null, statement: null };
	for (const node of ast.program.body) {
		if (node.type === 'ImportDeclaration' && isPaths(node.source.value))
			bindings.object ??= node.specifiers.find(
				(s) => s.type === 'ImportDefaultSpecifier'
			)?.local.name;
		if (node.type !== 'VariableDeclaration') continue;
		for (const { id, init } of node.declarations) {
			if (!isRequire(init) || !isPaths(String(init.arguments[0].value))) continue;
			if (node.declarations.length === 1) bindings.statement ??= node;
			if (id.type === 'Identifier') bindings.object ??= id.name;
			else {
				bindings.pattern ??= id;
				for (const { key, value } of id.properties) bindings.names[key.name] ??= value.name;
			}
		}
	}
	const wanted = new Map();
	const name = (member, fallback) => {
		if (bindings.object) return `${bindings.object}.${member}`;
		if (bindings.names[member]) return bindings.names[member];
		if (esm) {
			wanted.set('default', 'repoPaths');
			return `repoPaths.${member}`;
		}
		if (!wanted.has(member)) {
			let free = fallback;
			while (used.has(free)) free += 'Of';
			wanted.set(member, free);
		}
		return wanted.get(member);
	};
	/** The load of the paths module, moved above a use that would now come before it. */
	const raised = (uses) => {
		const { statement } = bindings;
		if (!statement || !uses.some(({ start }) => start < statement.start)) return [];
		const end = text.indexOf('\n', statement.end) + 1;
		return [
			importEdit(ast, text, text.slice(statement.start, end)),
			{ start: statement.start, end, text: '' }
		];
	};
	const edits = (uses) => {
		if (!wanted.size) return raised(uses);
		if (esm) return [importEdit(ast, text, `import repoPaths from '${specifier}';\n`)];
		const members = [...wanted].map(([member, local]) => `${member}: ${local}`).join(', ');
		if (bindings.pattern) {
			const at = bindings.pattern.properties.at(-1).end;
			return [{ start: at, end: at, text: `, ${members}` }];
		}
		const load = `const { ${members} } = require('${specifier}');\n`;
		return [importEdit(ast, text, load, Math.min(...uses.map(({ start }) => start)))];
	};
	return {
		expand: () => name('expand', EXPAND),
		abs: () => name('abs', ABS),
		root: () => {
			if (bindings.object || bindings.names.REPO_ROOT || esm) return name('REPO_ROOT');
			return `require('${specifier}').REPO_ROOT`;
		},
		edits
	};
}

/** The load of a module of Node, beside which the paths are loaded. */
const MODULE_LOAD = /^const [^;]*= require\('node:\w+'\);$/;

/** The edit that adds a statement after the directives, before the first use of what it loads. */
function importEdit(ast, text, statement, firstUse = 0) {
	const { directives, body } = ast.program;
	if (directives.length) {
		// It joins the imports it stands above, without a blank line of its own.
		const [first] = body;
		if (
			/^(?:const|let|var)\b[^;]*\brequire\(/.test(text.slice(first.start, first.end)) &&
			!first.leadingComments
		)
			return { start: first.start, end: first.start, text: statement };
		const module = body.find(({ start, end }) => MODULE_LOAD.test(text.slice(start, end)));
		if (module && module.end < firstUse) {
			const after = text.indexOf('\n', module.end) + 1;
			return { start: after, end: after, text: statement };
		}
		const at = text.indexOf('\n', directives.at(-1).end) + 1;
		return { start: at, end: at, text: `\n${statement}` };
	}
	// A comment that touches the first statement documents it and stays with it.
	const doc = (body[0].leadingComments ?? []).at(-1);
	const touches =
		doc && !/MODULE:/.test(doc.value) && text.slice(doc.end, body[0].start).split('\n').length < 3;
	const at = touches && doc.start > 0 ? doc.start : body[0].start;
	return { start: at, end: at, text: statement };
}

/** Whether a string stands where the language wants a literal. */
function literalPlace(node, parent) {
	if (/^(?:Import|Export)/.test(parent.type) || parent.type === 'ImportExpression')
		return 'a static import names its module by a literal';
	if (parent.type === 'JSXAttribute') return 'an attribute of a page';
	if (/^TS/.test(parent.type)) return 'a type';
	return null;
}

/** A quoted argument for a template, in the file's single quotes. */
const quoted = (value) => `'${value.replace(/\\/g, '\\\\').replace(/'/g, "\\'")}'`;

/** A run of literal arguments that starts at one place of a call. */
function literalRun(args, from) {
	const values = [];
	for (let i = from; i < args.length && args[i].type === 'StringLiteral'; i++)
		values.push(args[i].value);
	return values;
}

/**
 * The edit of a `path.join(__dirname, '..', …)` that climbs out of its root.
 * @returns {{edit: object}|{reason: string}}
 */
function climbEdit(call, context) {
	const { dir, templateOf, reader } = context;
	const values = literalRun(call.arguments, 1);
	const target = path.posix.normalize(path.posix.join(dir, ...values)).replace(/\/$/, '');
	if (target.startsWith('..')) return { reason: 'climbs above the repository' };
	const rest = call.arguments.slice(1 + values.length);
	const owner = call.callee.object?.name ?? 'path';
	let base;
	if (target === '.') base = reader.root();
	else {
		const template = templateOf(target);
		if (template) {
			const [, id, below] = /^\{([^}]+)\}\/?(.*)$/.exec(template);
			base = `${reader.abs()}(${[id, ...(below ? [below] : [])].map(quoted).join(', ')})`;
		} else base = `${owner}.join(${reader.root()}, ${quoted(target)})`;
	}
	if (!rest.length) return { edit: { start: call.start, end: call.end, text: base } };
	const last = call.arguments[values.length];
	return { edit: { start: call.arguments[0].start, end: last.end, text: base } };
}

/** The edit of a `require('../../…')` that climbs out of its root. */
function requireEdit(argument, context) {
	const { dir, templateOf, reader } = context;
	const target = path.posix.normalize(path.posix.join(dir, argument.value));
	const template = templateOf(target);
	if (!template) return { reason: `requires ${target}, which no path id holds` };
	const [, id, below] = /^\{([^}]+)\}\/?(.*)$/.exec(template);
	const args = [id, ...(below ? [below] : [])].map(quoted).join(', ');
	return { edit: { start: argument.start, end: argument.end, text: `${reader.abs()}(${args})` } };
}

/** The edit of a string that holds slash or backslash paths. */
function stringEdit(node, parent, hits, context) {
	const { text, reader } = context;
	const raw = text.slice(node.start, node.end);
	if (hits.some((hit) => !isWritten(hit))) return { reason: 'a path in the Windows spelling' };
	const inner = (from, to) => raw.slice(from - node.start, to - node.start);
	let out;
	if (/\{[\w.]+\}/.test(node.value)) {
		// The text has braces of its own, which the expansion would read as ids.
		if (raw.includes('`') || raw.includes('${')) return { reason: 'a text with its own templates' };
		let at = node.start + 1;
		out = '`';
		for (const hit of hits) {
			out += `${inner(at, hit.index)}\${${reader.expand()}('{${hit.id}}')}`;
			at = hit.index + hit.match.length;
		}
		out += `${inner(at, node.end - 1)}\``;
	} else {
		let at = node.start;
		out = `${reader.expand()}(`;
		for (const hit of hits) {
			out += `${inner(at, hit.index)}{${hit.id}}`;
			at = hit.index + hit.match.length;
		}
		out += `${inner(at, node.end)})`;
	}
	const isKey = parent.key === node && !parent.computed && /Property|Method/.test(parent.type);
	return { edit: { start: node.start, end: node.end, text: isKey ? `[${out}]` : out } };
}

/** The edits of the part of a template that holds slash paths. */
function templateEdits(hits, { reader }) {
	if (hits.some((hit) => !isWritten(hit)))
		return { reason: 'a climb or a Windows spelling inside a template' };
	return {
		edits: hits.map((hit) => ({
			start: hit.index,
			end: hit.index + hit.match.length,
			text: `\${${reader.expand()}('{${hit.id}}')}`
		}))
	};
}

/** The edit of folder names among the arguments of a join. */
function pieceEdit(hit, { node, parents }, { reader, isJoin }) {
	const start = hit.index + hit.match.search(/['"]/);
	const isArgument = node.type === 'StringLiteral' && node.start === start;
	if (!isArgument || !isJoin(parents.at(-1))) return { reason: 'folder names outside a path join' };
	const end = hit.index + hit.match.length;
	return { edit: { start, end, text: `${reader.expand()}('{${hit.id}}')` } };
}

/** The innermost node around a place, with its parents. */
function nodeAt(nodes, index) {
	let best = null;
	for (const entry of nodes)
		if (entry.node.start <= index && index < entry.node.end)
			if (!best || entry.node.end - entry.node.start <= best.node.end - best.node.start)
				best = entry;
	return best;
}

/**
 * Plans the edits of the code of one source.
 * @param {object} file The file.
 * @param {string} file.rel Its repository-relative path.
 * @param {string} file.text Its text.
 * @param {string} file.specifier How it imports the paths module, or an empty text.
 * @param {object[]} hits The path literals outside its comments, each with its id.
 * @param {(target: string) => string|null} templateOf Path to `{id}/rest`.
 * @returns {{edits: object[], left: {hit: object, reason: string}[], done: number}}
 */
function planCode({ rel, text, specifier }, hits, templateOf) {
	const ast = parse(text);
	const left = [];
	const refuse = (group, reason) => group.forEach((hit) => left.push({ hit, reason }));
	if (!runsInNode(rel, ast)) {
		refuse(hits, 'a page script, which has no manifest to read');
		return { edits: [], left, done: 0 };
	}
	if (!specifier) {
		refuse(hits, 'a package of its own, which the paths import does not reach');
		return { edits: [], left, done: 0 };
	}
	const nodes = [...walk(ast.program)];
	const reader = makeReader({ text, ast, specifier });
	const isJoin = makeIsJoin(text);
	const context = { text, dir: path.posix.dirname(rel), templateOf, reader, isJoin };
	const edits = [];
	let done = 0;
	const groups = new Map();
	for (const hit of hits) {
		const names = hit.kind === 'piecewise' ? hit.match.search(/['"]/) : 0;
		const entry = nodeAt(nodes, hit.index + names);
		const climb = climbAround(entry, hit, context);
		const key = climb ?? (hit.kind === 'piecewise' ? hit : entry.node);
		if (!groups.has(key)) groups.set(key, { entry, hits: [] });
		groups.get(key).hits.push(hit);
	}
	for (const { entry, hits: group } of groups.values()) {
		const result = planGroup(entry, group, context);
		if (result.reason) refuse(group, result.reason);
		else {
			edits.push(...(result.edits ?? (result.edit ? [result.edit] : [])));
			done += group.length;
		}
	}
	return { edits: [...reader.edits(edits), ...edits], left, done };
}

/** The `path.join(__dirname, '..', …)` whose literal part holds a hit. */
function climbAround({ node, parents }, hit, { isJoin, text }) {
	const call = isJoin(node) ? node : parents.findLast(isJoin);
	if (!call || !isOwnFolder(call.arguments[0], text)) return null;
	const values = literalRun(call.arguments, 1);
	const last = call.arguments[values.length];
	const climbs = values.some((value) => value.split('/').includes('..'));
	return climbs && hit.index < last.end ? call : null;
}

/** Plans the hits that stand in one node. */
function planGroup(entry, group, context) {
	const { node, parents } = entry;
	const parent = parents.at(-1);
	const climb = climbAround(entry, group[0], context);
	if (climb) return climbEdit(climb, context);
	const unknown = group.find((hit) => !hit.id && hit.kind !== 'hop');
	if (unknown) return { reason: 'a former path, kept on purpose or stale' };
	if (group[0].kind === 'piecewise') return pieceEdit(group[0], entry, context);
	if (group.some((hit) => hit.kind === 'hop')) {
		if (node.type !== 'StringLiteral') return { reason: 'a climb written in code' };
		if (isRequire(parent)) return requireEdit(node, context);
		return { reason: 'a climb that does not start at __dirname' };
	}
	if (node.type === 'StringLiteral') {
		const reason = literalPlace(node, parent);
		if (reason) return { reason };
		return stringEdit(node, parent, group, context);
	}
	if (node.type === 'TemplateElement') return templateEdits(group, context);
	return { reason: 'a pattern or a name in code' };
}

module.exports = { makeReader, parse, planCode, walk };
