// tools/lib/site-js-api.cjs

/**
 * ==============================================================================
 * MODULE: Site JavaScript API Reader
 * DESCRIPTION:
 * Reads the public API of a JavaScript or TypeScript entry file for the
 * website's generated content model (codegen-site-content.cjs): its exports,
 * followed through relative re-exports, and their JSDoc comments. It takes text
 * or a reader, never the disk, so the gate feeds it planted sources.
 *
 * FEATURES & RATIONALE:
 * 1. Exports decide the API: only what an entry exports (CommonJS, ES module
 *    or the object a classic script returns) is public; a documented helper
 *    the entry keeps to itself stays out.
 * 2. Fail fast: a JSDoc tag the reader does not know or an export list it
 *    cannot read throws with the place, rather than publishing a half-read
 *    API.
 * ==============================================================================
 */

'use strict';

// ==============================
// ======= 1/ Doc comments =======
// ==============================

/** The JSDoc tags the reader understands; any other stops the build. */
const KNOWN_TAGS = new Set([
	'param',
	'returns',
	'return',
	'throws',
	'type',
	'typedef',
	'property',
	'template',
	'example',
	'see',
	'deprecated',
	'private',
	'internal',
	'override',
	'callback',
	'default',
	'const',
	'readonly',
	'yields',
	'async',
	'this',
	'link',
	'satisfies',
	'description',
	'module',
	'file'
]);

/**
 * Reads one type in braces at the start of a tag body, braces nested.
 * @param {string} body The tag's text, its whitespace collapsed.
 * @returns {{type: string|null, rest: string}} The type and what follows it.
 */
function leadingType(body) {
	if (!body.startsWith('{')) return { type: null, rest: body };
	let depth = 0;
	for (let i = 0; i < body.length; i++) {
		if (body[i] === '{') depth++;
		else if (body[i] === '}' && --depth === 0)
			return { type: body.slice(1, i).trim(), rest: body.slice(i + 1).trim() };
	}
	return { type: null, rest: body };
}

/**
 * Cuts the inside of a JSDoc block into its description and its tags.
 * @param {string} block The text between « /** » and « *\/ ».
 * @returns {{description: string, tags: {name: string, body: string}[]}} The parts, each tag's
 *   body holding its continuation lines.
 */
function docParts(block) {
	const description = [];
	const tags = [];
	for (const raw of block.split('\n')) {
		const line = raw.replace(/^\s*\*\s?/, '').replace(/\s+$/, '');
		const tag = /^@(\w+)\s*(.*)$/.exec(line.trim());
		if (tag) tags.push({ name: tag[1], body: tag[2] });
		else if (tags.length) tags[tags.length - 1].body += `\n${line}`;
		else description.push(line);
	}
	return { description: description.join('\n').trim(), tags };
}

/**
 * Reads one @param: a bracketed name is optional, its default dropped.
 * @param {string|null} type The type read before it.
 * @param {string} rest The name and description.
 * @param {string} where The place, for errors.
 * @returns {{name: string, type: string|null, optional: boolean, description: string}} The parameter.
 * @throws {Error} On a tag without a name.
 */
function docParam(type, rest, where) {
	const match = /^(\[[^\]]+\]|[\w$.]+)\s*(?:-\s*)?([\s\S]*)$/.exec(rest);
	if (!match) throw new Error(`${where}: @param without a name`);
	const optional = match[1].startsWith('[');
	const name = optional ? match[1].slice(1, -1).split('=')[0].trim() : match[1];
	return { name, type, optional, description: match[2].trim() };
}

/**
 * Parses the inside of one JSDoc block.
 * @param {string} block The text between « /** » and « *\/ ».
 * @param {string} where The place, for errors.
 * @returns {{description: string, params: {name: string, type: string|null, description: string}[],
 *   returns: {type: string|null, description: string}|null, throws: string[], deprecated: boolean,
 *   type: string|null}} The parsed comment.
 * @throws {Error} On an unknown tag.
 */
function parseJsDoc(block, where) {
	const { description, tags } = docParts(block);
	const out = { description, params: [], returns: null, throws: [], deprecated: false, type: null };
	for (const tag of tags) {
		if (!KNOWN_TAGS.has(tag.name)) throw new Error(`${where}: unknown JSDoc tag @${tag.name}`);
		const { type, rest } = leadingType(tag.body.replace(/\s+/g, ' ').trim());
		if (tag.name === 'param') out.params.push(docParam(type, rest, where));
		else if (tag.name === 'returns' || tag.name === 'return')
			out.returns = { type, description: rest };
		else if (tag.name === 'throws') out.throws.push(rest || type || '');
		else if (tag.name === 'deprecated') out.deprecated = true;
		else if (tag.name === 'type') out.type = type;
	}
	return out;
}

/**
 * Lists every documented declaration of a JavaScript or TypeScript text.
 * @param {string} text The source.
 * @returns {Map<string, {block: string, kind: string, signature: string}>} By name.
 */
function documentedDeclarations(text) {
	const found = new Map();
	const pattern =
		/\/\*\*((?:(?!\*\/)[\s\S])*)\*\/\s*(?:export\s+)?(?:declare\s+)?(?:(async\s+)?function\s*\*?\s*([\w$]+)\s*(<[^>]*>)?\s*\(([^)]*)\)|(?:const|let|var)\s+([\w$]+)|class\s+([\w$]+)|(?:type|interface)\s+([\w$]+)|([\w$]+)\s*(?::|=)\s*(?:async\s+)?(?:function\b|\(([^)]*)\)\s*=>))/g;
	for (const match of text.matchAll(pattern)) {
		const [, block, , fnName, , fnParams, varName, className, typeName, propName, arrowParams] =
			match;
		const name = fnName || varName || className || typeName || propName;
		if (found.has(name)) continue;
		let kind = 'value';
		let signature = name;
		if (fnName) {
			kind = 'function';
			signature = `${name}(${fnParams.replace(/\s+/g, ' ').trim()})`;
		} else if (className) kind = 'class';
		else if (typeName) kind = 'type';
		else if (propName && arrowParams !== undefined) {
			kind = 'function';
			signature = `${name}(${arrowParams.replace(/\s+/g, ' ').trim()})`;
		} else if (propName) {
			kind = 'function';
			signature = `${name}()`;
		}
		found.set(name, { block, kind, signature });
	}
	return found;
}

// =========================
// ======= 2/ Exports =======
// =========================

/** A string, or a line comment: neither ends an item of a list at its commas or its brackets. */
const OPAQUE = /'(?:\\.|[^'\\\n])*'|"(?:\\.|[^"\\\n])*"|`(?:\\.|[^`\\])*`|\/\/[^\n]*/g;

/**
 * Splits the names of an export or object literal list, nested braces skipped.
 * @param {string} list The text between the braces, its block comments blanked.
 * @returns {{name: string, local: string, type: boolean}[]} Each exported name.
 */
function listNames(list) {
	const names = [];
	let depth = 0;
	let item = '';
	const flush = () => {
		const text = item.trim();
		item = '';
		// An empty item or a spread matches no shape below and names nothing.
		const type = /^type\s+/.test(text);
		const bare = text.replace(/^type\s+/, '');
		const alias = /^([\w$]+)\s+as\s+([\w$]+)$/.exec(bare);
		const pair = /^([\w$]+)\s*:\s*([\s\S]+)$/.exec(bare);
		if (alias) names.push({ name: alias[2], local: alias[1], type });
		else if (pair) {
			const local = /^([\w$]+)$/.exec(pair[2].trim());
			names.push({ name: pair[1], local: local ? local[1] : pair[1], type });
		} else if (/^[\w$]+$/.test(bare)) names.push({ name: bare, local: bare, type });
		else {
			const method = /^(?:async\s+)?([\w$]+)\s*\(/.exec(bare);
			if (method) names.push({ name: method[1], local: method[1], type });
		}
	};
	for (const char of list.replace(OPAQUE, (found) => (found.startsWith('/') ? '' : "''"))) {
		if ('({['.includes(char)) depth++;
		else if (')}]'.includes(char)) depth--;
		if (char === ',' && depth === 0) flush();
		else item += char;
	}
	flush();
	return names;
}

/**
 * The text between a brace and its match.
 * @param {string} text The source.
 * @param {number} open The index of the opening brace.
 * @param {string} where The place, for errors.
 * @returns {string} The inside.
 * @throws {Error} On an unbalanced brace.
 */
function braced(text, open, where) {
	let depth = 0;
	for (let i = open; i < text.length; i++) {
		if (text[i] === '{') depth++;
		else if (text[i] === '}' && --depth === 0) return text.slice(open + 1, i);
	}
	throw new Error(`${where}: unbalanced export list`);
}

/**
 * Reads the ES module exports of a source.
 * @param {string} code The source, its block comments blanked.
 * @param {string} where Its path, for errors.
 * @returns {{found: boolean, reexportAll: string[],
 *   names: {name: string, local: string, type: boolean, from: string|null}[]}} Whether the source
 *   exports anything this way, the modules re-exported whole and the names, lists first.
 */
function esmExports(code, where) {
	const names = [];
	const reexportAll = [...code.matchAll(/^export\s*\*\s*from\s*['"]([^'"]+)['"]/gm)].map(
		(match) => match[1]
	);
	const lists = [...code.matchAll(/^export\s+(type\s+)?\{/gm)];
	for (const match of lists) {
		const open = match.index + match[0].length - 1;
		const inside = braced(code, open, where);
		const after = code.slice(open + inside.length + 2, open + inside.length + 200);
		const from = /^\s*from\s*['"]([^'"]+)['"]/.exec(after);
		for (const entry of listNames(inside))
			names.push({ ...entry, type: entry.type || Boolean(match[1]), from: from ? from[1] : null });
	}
	for (const match of code.matchAll(
		/^export\s+(?:declare\s+)?(?:default\s+)?(?:async\s+)?(function\*?|const|let|var|class|type|interface)\s+([\w$]+)/gm
	))
		names.push({
			name: match[2],
			local: match[2],
			type: match[1] === 'type' || match[1] === 'interface',
			from: null
		});
	return { found: names.length + lists.length + reexportAll.length > 0, names, reexportAll };
}

/**
 * Reads the CommonJS exports of a source.
 * @param {string} code The source, its block comments blanked.
 * @param {string} where Its path, for errors.
 * @returns {{names: object[]}|null} The names, null when the source has none.
 */
function commonJsExports(code, where) {
	const names = [];
	const object = /^module\.exports\s*=\s*(?:Object\.freeze\(\s*)?\{/m.exec(code);
	if (object)
		for (const entry of listNames(braced(code, object.index + object[0].length - 1, where)))
			names.push({ ...entry, from: null });
	const single = [...code.matchAll(/^(?:module\.)?exports\.([\w$]+)\s*=/gm)];
	for (const match of single)
		names.push({ name: match[1], local: match[1], type: false, from: null });
	return object || single.length ? { names } : null;
}

/**
 * Reads a classic script: its public API is the object its wrapper returns last.
 * @param {string} code The source, its block comments blanked.
 * @param {string} where Its path, for errors.
 * @returns {{style: string, names: object[]}|null} The global and its names, null for another shape.
 * @throws {Error} On a wrapper that returns no object literal.
 */
function globalExports(code, where) {
	const global = /^var\s+([A-Z][\w$]*)\s*=\s*\(function\s*\(\)\s*\{/m.exec(code);
	if (!global) return null;
	const body = braced(code, global.index + global[0].length - 1, where);
	const last = body.lastIndexOf('\n\treturn {');
	if (last < 0) throw new Error(`${where}: ${global[1]} returns no object literal`);
	const names = listNames(braced(body, body.indexOf('{', last), where));
	return { style: `global ${global[1]}`, names: names.map((entry) => ({ ...entry, from: null })) };
}

/**
 * Reads what a JavaScript or TypeScript entry exports.
 * @param {string} text The source.
 * @param {string} where Its path, for errors.
 * @returns {{style: string, names: {name: string, local: string, type: boolean, from: string|null}[],
 *   reexportAll: string[]}} The export style, the names and the modules re-exported whole.
 */
function exportsOf(text, where) {
	const code = text.replace(/\/\*[\s\S]*?\*\//g, (comment) => comment.replace(/[^\n]/g, ' '));
	const esm = esmExports(code, where);
	const cjs = commonJsExports(code, where);
	const { reexportAll } = esm;
	if (cjs) return { style: 'commonjs', names: [...esm.names, ...cjs.names], reexportAll };
	if (esm.found) return { style: 'esm', names: esm.names, reexportAll };
	const global = globalExports(code, where);
	if (!global) throw new Error(`${where}: no export the reader knows`);
	return { ...global, reexportAll };
}

// ============================
// ======= 3/ Public API =======
// ============================

/**
 * Finds the file a relative re-export names.
 * @param {string} from The file that re-exports.
 * @param {string} spec The module specifier.
 * @param {(rel: string) => string|null} read Reads a repository file, null when absent.
 * @returns {string} Its repository-relative path.
 * @throws {Error} When no candidate exists.
 */
function resolveReexport(from, spec, read) {
	const dir = from.split('/').slice(0, -1);
	for (const part of spec.split('/')) {
		if (part === '..') dir.pop();
		else if (part !== '.') dir.push(part);
	}
	const base = dir.join('/');
	for (const candidate of [base, base.replace(/\.js$/, '.ts'), `${base}.js`, `${base}.ts`])
		if (read(candidate) !== null) return candidate;
	throw new Error(`${from}: cannot read the re-exported ${spec}`);
}

/** What an exported name without a doc comment documents. */
const UNDOCUMENTED = Object.freeze({
	description: '',
	params: [],
	returns: null,
	throws: [],
	deprecated: false
});

/**
 * One item of the public API.
 * @param {{local: string, type: boolean}} entry The export.
 * @param {string} name Its public name.
 * @param {{block: string, kind: string, signature: string}|undefined} doc Its documented
 *   declaration.
 * @param {string} file The file that declares it.
 * @returns {object} The item.
 */
function apiItem(entry, name, doc, file) {
	const { description, params, returns, throws, deprecated } = doc
		? parseJsDoc(doc.block, `${file} ${entry.local}`)
		: UNDOCUMENTED;
	const declaredKind = doc ? doc.kind : 'value';
	return {
		name,
		kind: entry.type ? 'type' : declaredKind,
		signature: doc ? doc.signature.replace(entry.local, name) : name,
		description,
		params: [...params],
		returns,
		throws: [...throws],
		deprecated,
		source: file
	};
}

/**
 * Reads the public API of a JavaScript or TypeScript entry, following its
 * relative re-exports.
 * @param {string} rel The entry's repository-relative path.
 * @param {(rel: string) => string|null} read Reads a repository file, null when absent.
 * @returns {{style: string, items: object[]}} The style and each exported item.
 * @throws {Error} On an unreadable re-export.
 */
function jsApi(rel, read) {
	const items = [];
	const seen = new Set();
	let rootStyle = null;
	// `only` maps a name the file exports to the public name it is re-exported under.
	const visit = (file, only) => {
		const text = read(file);
		if (text === null) throw new Error(`${file}: missing`);
		const { style, names, reexportAll } = exportsOf(text, file);
		if (rootStyle === null) rootStyle = style;
		const docs = documentedDeclarations(text);
		for (const entry of names) {
			if (only && !only.has(entry.name)) continue;
			const publicName = only ? only.get(entry.name) : entry.name;
			if (entry.from && entry.from.startsWith('.')) {
				visit(resolveReexport(file, entry.from, read), new Map([[entry.local, publicName]]));
				continue;
			}
			if (seen.has(publicName)) continue;
			seen.add(publicName);
			items.push(apiItem(entry, publicName, docs.get(entry.local), file));
		}
		for (const spec of reexportAll)
			if (spec.startsWith('.')) visit(resolveReexport(file, spec, read), only);
	};
	visit(rel, null);
	return { style: rootStyle, items };
}

module.exports = Object.freeze({ parseJsDoc, exportsOf, jsApi });
