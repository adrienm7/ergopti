// tools/lib/site-content.cjs

/**
 * ==============================================================================
 * MODULE: Site Content Extractors
 * DESCRIPTION:
 * The pure readers behind the website's generated content model
 * (tools/codegen/codegen-site-content.cjs): a module README cut into its
 * sections and code examples, a package changelog cut into its releases, and
 * the public API of an entry file read from its exports and their JSDoc (or
 * LuaDoc) comments. Each takes text, never a path, so the gate feeds them
 * planted sources.
 *
 * FEATURES & RATIONALE:
 * 1. Documentation is read, never retyped: the site shows what the README,
 *    the changelog and the doc comments of the code say, so a change there
 *    reaches the site through the drift gate instead of a second copy.
 * 2. Exports decide the API: only what an entry exports (CommonJS, ES module
 *    or the object a classic script returns) is public; a documented helper
 *    the entry keeps to itself stays out.
 * 3. Fail fast: a JSDoc tag the reader does not know, an unterminated code
 *    fence or an export list it cannot read throws with the place, rather
 *    than publishing a half-read API.
 * ==============================================================================
 */

'use strict';

// =====================================
// ======= 1/ README and changes =======
// =====================================

/** The fence that opens and closes a Markdown code block. */
const FENCE = /^(```|~~~)\s*([\w+-]*)\s*$/;

/**
 * Cuts a Markdown text into its title, summary and level-two sections.
 * @param {string} text The README.
 * @param {string} where Its path, for errors.
 * @returns {{title: string, summary: string, sections: {heading: string, markdown: string}[],
 *   examples: {section: string, language: string, code: string}[]}} The parts.
 * @throws {Error} On a README without a title or with an unterminated fence.
 */
function readmeParts(text, where) {
	const lines = text.replace(/\r\n/g, '\n').split('\n');
	let title = null;
	const intro = [];
	const sections = [];
	const examples = [];
	let current = null;
	let fence = null;
	for (const line of lines) {
		const fenceMatch = FENCE.exec(line);
		if (fence) {
			if (fenceMatch && fenceMatch[1] === fence.marker) {
				examples.push({
					section: current ? current.heading : '',
					language: fence.language,
					code: fence.code.join('\n')
				});
				fence = null;
			} else fence.code.push(line);
			(current ? current.lines : intro).push(line);
			continue;
		}
		if (fenceMatch) {
			fence = { marker: fenceMatch[1], language: fenceMatch[2] || 'text', code: [] };
			(current ? current.lines : intro).push(line);
			continue;
		}
		if (/^<!--.*-->$/.test(line.trim()) && title === null) continue;
		if (title === null && line.startsWith('# ')) {
			title = line.slice(2).trim();
			continue;
		}
		if (line.startsWith('## ')) {
			current = { heading: line.slice(3).trim(), lines: [] };
			sections.push(current);
			continue;
		}
		(current ? current.lines : intro).push(line);
	}
	if (fence) throw new Error(`${where}: unterminated code fence`);
	if (title === null) throw new Error(`${where}: no « # » title`);
	return {
		title,
		summary: intro.join('\n').trim(),
		sections: sections.map((section) => ({
			heading: section.heading,
			markdown: section.lines.join('\n').trim()
		})),
		examples
	};
}

/** A release heading of a changelog: « ## Unreleased », « ## 1.2.0 » or « ## 1.2.0 (2026-12-01) ». */
const RELEASE_HEADING =
	/^## (Unreleased|v?\d+\.\d+\.\d+(?:-[\w.]+)?)(?:\s+[-—(]\s*(\d{4}-\d{2}-\d{2})\)?)?\s*$/;

/**
 * Cuts a changelog into its releases, newest first as written.
 * @param {string} text The CHANGELOG.md.
 * @param {string} where Its path, for errors.
 * @returns {{version: string, date: string|null, entries: string[]}[]} Each release
 *   with its top-level bullet entries (Markdown, continuation lines joined).
 * @throws {Error} On a level-two heading that names no release.
 */
function changelogReleases(text, where) {
	const releases = [];
	let current = null;
	let fenced = false;
	for (const line of text.replace(/\r\n/g, '\n').split('\n')) {
		if (FENCE.test(line)) fenced = !fenced;
		if (!fenced && line.startsWith('## ')) {
			const match = RELEASE_HEADING.exec(line);
			if (!match) throw new Error(`${where}: « ${line} » names no release`);
			current = { version: match[1], date: match[2] || null, entries: [] };
			releases.push(current);
			continue;
		}
		if (!current) continue;
		if (/^[-*] /.test(line)) current.entries.push(line.slice(2).trim());
		else if (/^\s+\S/.test(line) && current.entries.length && !fenced)
			current.entries[current.entries.length - 1] += ` ${line.trim()}`;
	}
	return releases;
}

// ==============================
// ======= 2/ Doc comments =======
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
 * @param {string} body The tag's text.
 * @returns {{type: string|null, rest: string}} The type and what follows it.
 */
function leadingType(body) {
	if (!body.startsWith('{')) return { type: null, rest: body };
	let depth = 0;
	for (let i = 0; i < body.length; i++) {
		if (body[i] === '{') depth++;
		else if (body[i] === '}' && --depth === 0)
			return { type: body.slice(1, i).replace(/\s+/g, ' ').trim(), rest: body.slice(i + 1).trim() };
	}
	return { type: null, rest: body };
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
	const lines = block.split('\n').map((line) => line.replace(/^\s*\*\s?/, '').replace(/\s+$/, ''));
	const description = [];
	const tags = [];
	for (const line of lines) {
		const tag = /^@(\w+)\s*(.*)$/.exec(line.trim());
		if (tag) tags.push({ name: tag[1], body: tag[2] });
		else if (tags.length) tags[tags.length - 1].body += `\n${line}`;
		else description.push(line);
	}
	const out = {
		description: description.join('\n').trim(),
		params: [],
		returns: null,
		throws: [],
		deprecated: false,
		type: null
	};
	for (const tag of tags) {
		if (!KNOWN_TAGS.has(tag.name)) throw new Error(`${where}: unknown JSDoc tag @${tag.name}`);
		const body = tag.body.replace(/\s+/g, ' ').trim();
		const { type, rest } = leadingType(body);
		if (tag.name === 'param') {
			const match = /^(\[[^\]]+\]|[\w$.]+)\s*(?:-\s*)?([\s\S]*)$/.exec(rest);
			if (!match) throw new Error(`${where}: @param without a name`);
			const optional = match[1].startsWith('[');
			const name = optional ? match[1].slice(1, -1).split('=')[0].trim() : match[1];
			out.params.push({ name, type, optional, description: match[2].trim() });
		} else if (tag.name === 'returns' || tag.name === 'return') {
			out.returns = { type, description: rest };
		} else if (tag.name === 'throws') out.throws.push(rest || type || '');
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

/**
 * Splits the names of an export or object literal list, nested braces skipped.
 * @param {string} list The text between the braces.
 * @returns {{name: string, local: string, type: boolean}[]} Each exported name.
 */
function listNames(list) {
	const names = [];
	let depth = 0;
	let item = '';
	const flush = () => {
		const text = item.replace(/\/\/[^\n]*|\/\*[\s\S]*?\*\//g, '').trim();
		item = '';
		if (!text || text.startsWith('...')) return;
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
	for (const char of list) {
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
 * Reads what a JavaScript or TypeScript entry exports.
 * @param {string} text The source.
 * @param {string} where Its path, for errors.
 * @returns {{style: string, names: {name: string, local: string, type: boolean, from: string|null}[],
 *   reexportAll: string[]}} The export style, the names and the modules re-exported whole.
 */
function exportsOf(text, where) {
	const names = [];
	const reexportAll = [];
	let style = null;
	const code = text.replace(/\/\*[\s\S]*?\*\//g, (comment) => comment.replace(/[^\n]/g, ' '));
	for (const match of code.matchAll(/^export\s*\*\s*from\s*['"]([^'"]+)['"]/gm)) {
		style = 'esm';
		reexportAll.push(match[1]);
	}
	for (const match of code.matchAll(/^export\s+(type\s+)?\{/gm)) {
		style = 'esm';
		const open = match.index + match[0].length - 1;
		const inside = braced(code, open, where);
		const after = code.slice(open + inside.length + 2, open + inside.length + 200);
		const from = /^\s*from\s*['"]([^'"]+)['"]/.exec(after);
		for (const entry of listNames(inside))
			names.push({ ...entry, type: entry.type || Boolean(match[1]), from: from ? from[1] : null });
	}
	for (const match of code.matchAll(
		/^export\s+(?:declare\s+)?(?:default\s+)?(?:async\s+)?(function\*?|const|let|var|class|type|interface)\s+([\w$]+)/gm
	)) {
		style = 'esm';
		names.push({
			name: match[2],
			local: match[2],
			type: match[1] === 'type' || match[1] === 'interface',
			from: null
		});
	}
	const cjs = /^module\.exports\s*=\s*(?:Object\.freeze\(\s*)?\{/m.exec(code);
	if (cjs) {
		style = 'commonjs';
		const inside = braced(code, cjs.index + cjs[0].length - 1, where);
		for (const entry of listNames(inside)) names.push({ ...entry, from: null });
	}
	for (const match of code.matchAll(/^(?:module\.)?exports\.([\w$]+)\s*=/gm)) {
		style = 'commonjs';
		names.push({ name: match[1], local: match[1], type: false, from: null });
	}
	const global = /^var\s+([A-Z][\w$]*)\s*=\s*\(function\s*\(\)\s*\{/m.exec(code);
	if (!style && global) {
		// A classic script: its public API is the object its wrapper returns last.
		style = `global ${global[1]}`;
		const body = braced(code, global.index + global[0].length - 1, where);
		const last = body.lastIndexOf('\n\treturn {');
		if (last < 0) throw new Error(`${where}: ${global[1]} returns no object literal`);
		const open = body.indexOf('{', last);
		for (const entry of listNames(braced(body, open, where))) names.push({ ...entry, from: null });
	}
	if (!style) throw new Error(`${where}: no export the reader knows`);
	return { style, names, reexportAll };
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
	const resolve = (from, spec) => {
		const dir = from.split('/').slice(0, -1);
		for (const part of spec.split('/')) {
			if (part === '..') dir.pop();
			else if (part !== '.') dir.push(part);
		}
		const base = dir.join('/');
		for (const candidate of [base, base.replace(/\.js$/, '.ts'), `${base}.js`, `${base}.ts`])
			if (read(candidate) !== null) return candidate;
		throw new Error(`${from}: cannot read the re-exported ${spec}`);
	};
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
				visit(resolve(file, entry.from), new Map([[entry.local, publicName]]));
				continue;
			}
			if (seen.has(publicName)) continue;
			seen.add(publicName);
			const doc = docs.get(entry.local);
			const parsed = doc ? parseJsDoc(doc.block, `${file} ${entry.local}`) : null;
			items.push({
				name: publicName,
				kind: entry.type ? 'type' : doc ? doc.kind : 'value',
				signature: doc ? doc.signature.replace(entry.local, publicName) : publicName,
				description: parsed ? parsed.description : '',
				params: parsed ? parsed.params : [],
				returns: parsed ? parsed.returns : null,
				throws: parsed ? parsed.throws : [],
				deprecated: parsed ? parsed.deprecated : false,
				source: file
			});
		}
		for (const spec of reexportAll) if (spec.startsWith('.')) visit(resolve(file, spec), only);
	};
	visit(rel, null);
	return { style: rootStyle, items };
}

/**
 * Reads the public API of a Lua module: every « function M.name(...) » with
 * the « --- » comment lines above it.
 * @param {string} text The source.
 * @param {string} rel Its path.
 * @returns {{style: string, items: object[]}} The style and each function.
 */
function luaApi(text, rel) {
	const items = [];
	const lines = text.replace(/\r\n/g, '\n').split('\n');
	lines.forEach((line, index) => {
		const match = /^function\s+([A-Za-z_]\w*)[.:]([A-Za-z_]\w*)\s*\(([^)]*)\)/.exec(line);
		if (!match) return;
		const doc = [];
		for (let i = index - 1; i >= 0 && /^\s*---/.test(lines[i]); i--)
			doc.unshift(lines[i].replace(/^\s*---\s?/, ''));
		const params = [];
		const description = [];
		let returns = null;
		for (const entry of doc) {
			const param = /^@param\s+([\w.]+)\??\s+(\S+)\s*(.*)$/.exec(entry);
			const ret = /^@return\s+(\S+)\s*(.*)$/.exec(entry);
			if (param)
				params.push({ name: param[1], type: param[2], optional: false, description: param[3] });
			else if (ret) returns = { type: ret[1], description: ret[2] };
			else if (!entry.startsWith('@')) description.push(entry);
		}
		items.push({
			name: match[2],
			kind: 'function',
			signature: `${match[2]}(${match[3].replace(/\s+/g, ' ').trim()})`,
			description: description.join('\n').trim(),
			params,
			returns,
			throws: [],
			deprecated: false,
			source: rel
		});
	});
	return { style: 'lua', items };
}

module.exports = Object.freeze({
	readmeParts,
	changelogReleases,
	parseJsDoc,
	documentedDeclarations,
	exportsOf,
	jsApi,
	luaApi
});
