// apps/site/src/web/lib/server/packages.server.js

/**
 * ==============================================================================
 * MODULE: Developer Reference — Build-Time Package Reader
 * DESCRIPTION:
 * Reads every module of the repository at build time and returns what the
 * developer pages show: its manifest (package.json, module.json), its README
 * split into sections, its latest changelog entries and, for a JavaScript
 * entry, every exported name with the summary and parameters of its doc
 * comment. Nothing on those pages is written by hand, so they follow the
 * code at each deploy.
 *
 * FEATURES & RATIONALE:
 * 1. One discovery rule: a module is a folder whose module.json the workspace
 *    globs of the root package.json reach; the video app, left out of the
 *    workspaces, stays out.
 * 2. Re-exports followed: `export * from` and `export { a } from` are
 *    resolved to the file that defines each name, so a public entry made of
 *    re-exports still documents every function.
 * 3. Fail fast: a module without README, a README without a title or a
 *    re-export of a missing file stops the build.
 * ==============================================================================
 */

import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { renderMarkdown, splitSections } from '../js/markdown.js';

const ROOT = process.cwd();
const REPOSITORY = 'https://github.com/adrienm7/ergopti';
// The branch the reference links point at: the site is deployed from it.
const BRANCH = 'dev';

// ===================================
// ======= 1/ Module discovery =======
// ===================================

/**
 * Read and parse a JSON file, failing the build on malformed input.
 * @param {string} path Absolute path.
 * @returns {any} The parsed document.
 */
function readJson(path) {
	return JSON.parse(readFileSync(path, 'utf8'));
}

/**
 * Turn a workspace glob of the root package.json into a matcher.
 * @param {string} glob A pattern such as `packages/**` or `!apps/video`.
 * @returns {RegExp} Matches repository-relative folder paths.
 */
function globMatcher(glob) {
	const body = glob
		.replace(/[.+^${}()|[\]\\]/g, '\\$&')
		.replace(/\*\*/g, '\u0000')
		.replace(/\*/g, '[^/]*')
		.replace(/\u0000/g, '.*');
	return new RegExp(`^${body}$`);
}

/**
 * Every module folder the root workspaces include, as repository-relative paths.
 * @returns {string[]} Sorted folder paths.
 */
export function moduleFolders() {
	const globs = readJson(join(ROOT, 'package.json')).workspaces;
	const include = globs.filter((g) => !g.startsWith('!')).map(globMatcher);
	const exclude = globs.filter((g) => g.startsWith('!')).map((g) => globMatcher(g.slice(1)));
	const found = [];
	for (const top of ['apps', 'packages']) {
		const walk = (rel, depth) => {
			if (existsSync(join(ROOT, rel, 'module.json'))) found.push(rel);
			if (depth === 0) return;
			for (const name of readdirSync(join(ROOT, rel))) {
				if (name === 'node_modules' || name.startsWith('.')) continue;
				const child = `${rel}/${name}`;
				if (statSync(join(ROOT, child)).isDirectory()) walk(child, depth - 1);
			}
		};
		walk(top, 2);
	}
	return found
		.filter((rel) => include.some((re) => re.test(rel)) && !exclude.some((re) => re.test(rel)))
		.sort();
}

// =====================================
// ======= 2/ Exported API reader =======
// =====================================

/**
 * Parse one JSDoc block into its summary, parameters and return line.
 * @param {string} block The comment text between `/**` and `*\/`.
 * @returns {{summary: string, params: {name: string, type: string, text: string}[], returns: string}}
 */
export function parseDocComment(block) {
	const lines = block
		.split('\n')
		.map((line) => line.replace(/^\s*\*\s?/, ''))
		.join('\n')
		.trim();
	const [head, ...tags] = lines.split(/\n(?=@)/);
	const params = [];
	let returns = '';
	for (const tag of head.startsWith('@') ? [head, ...tags] : tags) {
		const flat = tag.replace(/\s+/g, ' ').trim();
		const param = flat.match(/^@param\s+(\{.*?\})?\s*\[?([\w.$]+)[^\s\]]*\]?\s*(?:-\s*)?(.*)$/);
		if (param) params.push({ type: (param[1] ?? '').slice(1, -1), name: param[2], text: param[3] });
		const ret = flat.match(/^@returns?\s+(\{.*?\})?\s*(.*)$/);
		if (ret) returns = [ret[1]?.slice(1, -1), ret[2]].filter(Boolean).join(' — ');
	}
	const summary = head.startsWith('@') ? '' : head.replace(/\s+/g, ' ').trim();
	return { summary, params, returns };
}

/**
 * The names a file publishes through a list rather than a declaration:
 * `export { a, b }`, `module.exports = { a, b: … }` and the object a classic
 * script's module pattern returns (`var NAME = (function () { … return { a } })()`).
 * @param {string} text The file's source.
 * @returns {string[]} The published names, in source order.
 */
function listedNames(text) {
	// Top-level entries only: a nested object's keys are not published names.
	const keys = (body) => {
		const parts = [];
		let depth = 0;
		let start = 0;
		for (let i = 0; i < body.length; i++) {
			const c = body[i];
			if ('({['.includes(c)) depth++;
			else if (')}]'.includes(c)) depth--;
			else if (c === ',' && depth === 0) {
				parts.push(body.slice(start, i));
				start = i + 1;
			}
		}
		parts.push(body.slice(start));
		return parts
			.map(
				(part) =>
					part
						.replace(/\/\/.*$/gm, '')
						.trim()
						.match(/^(?:\.\.\.)?([A-Za-z_$][\w$]*)/)?.[1]
			)
			.filter(Boolean);
	};
	const names = [];
	for (const m of text.matchAll(/export\s*\{([^}]+)\}\s*;/g))
		names.push(
			...keys(m[1]).map(
				(n, i) =>
					m[1]
						.split(',')
						[i]?.split(/\s+as\s+/)[1]
						?.trim() ?? n
			)
		);
	const cjs = text.match(/module\.exports\s*=\s*(?:Object\.freeze\()?\{([\s\S]*?)\}\)?;/);
	if (cjs) names.push(...keys(cjs[1]));
	if (/^var\s+[A-Z_]+\s*=\s*\(function/m.test(text)) {
		const last = text.lastIndexOf('\n\treturn {');
		if (last !== -1) names.push(...keys(text.slice(last + 10, text.indexOf('\n\t}', last))));
	}
	return [...new Set(names)];
}

/**
 * One published name with the doc comment of its definition in the file.
 * @param {string} text The file's source.
 * @param {string} name The published name.
 * @param {string} file The file, repository-relative.
 * @returns {{name: string, kind: string, signature: string, doc: ReturnType<typeof parseDocComment>, file: string}}
 */
function documented(text, name, file) {
	const escaped = name.replace(/\$/g, '\\$');
	const fn = text.match(
		new RegExp(
			`(?:\\/\\*\\*((?:(?!\\*\\/)[\\s\\S])*)\\*\\/\\s*)?(?:async\\s+)?function\\*?\\s+${escaped}\\s*(\\([^)]*\\))`
		)
	);
	if (fn)
		return {
			name,
			kind: 'function',
			signature: `${name}${fn[2].replace(/\s+/g, ' ')}`,
			doc: parseDocComment(fn[1] ?? ''),
			file
		};
	const value = text.match(
		new RegExp(
			`(?:\\/\\*\\*((?:(?!\\*\\/)[\\s\\S])*)\\*\\/\\s*)?(?:const|let|var)\\s+${escaped}\\s*=`
		)
	);
	return { name, kind: 'const', signature: name, doc: parseDocComment(value?.[1] ?? ''), file };
}

/**
 * The names a JavaScript file exports, each with its kind, signature and doc,
 * following re-exports to their defining files.
 * @param {string} file Absolute path of the entry.
 * @param {Set<string>} [seen] Files already read (re-export cycles).
 * @returns {{name: string, kind: string, signature: string, doc: ReturnType<typeof parseDocComment>, file: string}[]}
 * @throws {Error} When a re-exported file does not exist.
 */
export function exportedApi(file, seen = new Set()) {
	if (seen.has(file)) return [];
	seen.add(file);
	const text = readFileSync(file, 'utf8');
	const out = [];
	const local = new Map();
	const declaration =
		/(?:\/\*\*((?:(?!\*\/)[\s\S])*)\*\/\s*)?export\s+(async\s+function|function\*?|class|const|let)\s+([\w$]+)\s*(\([^)]*\))?/g;
	for (const m of text.matchAll(declaration)) {
		const kind = m[2].includes('function') ? 'function' : m[2];
		local.set(m[3], {
			name: m[3],
			kind,
			signature: kind === 'function' ? `${m[3]}${(m[4] ?? '()').replace(/\s+/g, ' ')}` : m[3],
			doc: parseDocComment(m[1] ?? ''),
			file: relative(ROOT, file).replaceAll('\\', '/')
		});
	}
	out.push(...local.values());
	for (const name of listedNames(text))
		if (!local.has(name))
			out.push(documented(text, name, relative(ROOT, file).replaceAll('\\', '/')));
	for (const m of text.matchAll(/export\s+\*\s+from\s+['"](.+?)['"]/g)) {
		const target = resolve(dirname(file), m[1]);
		if (!existsSync(target)) throw new Error(`exportedApi: ${file} re-exports missing ${m[1]}`);
		out.push(...exportedApi(target, seen));
	}
	for (const m of text.matchAll(/export\s*\{([^}]+)\}\s*from\s*['"](.+?)['"]/g)) {
		const target = resolve(dirname(file), m[2]);
		if (!existsSync(target)) throw new Error(`exportedApi: ${file} re-exports missing ${m[2]}`);
		const names = m[1]
			.split(',')
			.map((n) => n.trim())
			.filter(Boolean);
		const defined = new Map(exportedApi(target, new Set(seen)).map((entry) => [entry.name, entry]));
		for (const spec of names) {
			const [from, as = from] = spec.split(/\s+as\s+/);
			const entry = defined.get(from);
			out.push(
				entry
					? { ...entry, name: as }
					: {
							name: as,
							kind: 'export',
							signature: as,
							doc: parseDocComment(''),
							file: relative(ROOT, target)
						}
			);
		}
	}
	const unique = new Map(out.map((entry) => [entry.name, entry]));
	return [...unique.values()];
}

// ===================================
// ======= 3/ Module reference =======
// ===================================

/**
 * The Markdown link rewriter of one module: relative links go to GitHub.
 * @param {string} folder The module folder, repository-relative.
 * @returns {(href: string) => string} The rewriter.
 */
function githubLinks(folder) {
	return (href) => {
		if (/^[a-z]+:|^#/.test(href)) return href;
		const target = join(folder, href).replaceAll('\\', '/');
		return `${REPOSITORY}/blob/${BRANCH}/${target}`;
	};
}

/**
 * The newest entries of a CHANGELOG: its first level-two section.
 * @param {string} folder The module folder, repository-relative.
 * @returns {{heading: string, html: string} | null} Null when the module keeps no changelog.
 */
function latestChanges(folder) {
	const path = join(ROOT, folder, 'CHANGELOG.md');
	if (!existsSync(path)) return null;
	const { sections } = splitSections(readFileSync(path, 'utf8'));
	if (!sections.length) return null;
	return {
		heading: sections[0].heading,
		html: renderMarkdown(sections[0].body, { link: githubLinks(folder), headingShift: 1 })
	};
}

/**
 * Everything the developer pages show about one module.
 * @param {string} folder The module folder, repository-relative.
 * @returns {object} The module's reference.
 * @throws {Error} When the module has no README or its README no title.
 */
export function moduleReference(folder) {
	const manifest = readJson(join(ROOT, folder, 'module.json'));
	const pkg = readJson(join(ROOT, folder, 'package.json'));
	const readmePath = join(ROOT, folder, 'README.md');
	if (!existsSync(readmePath)) throw new Error(`moduleReference: ${folder} has no README.md`);
	const readme = splitSections(readFileSync(readmePath, 'utf8'));
	if (!readme.title) throw new Error(`moduleReference: ${folder}/README.md has no title`);
	const link = githubLinks(folder);
	const entry = join(ROOT, folder, manifest.entry);
	const api = /\.(m?js|cjs)$/.test(manifest.entry) && existsSync(entry) ? exportedApi(entry) : [];
	const internal = Object.keys({ ...pkg.dependencies, ...pkg.peerDependencies }).filter((d) =>
		d.startsWith('@ergopti/')
	);
	return {
		slug: manifest.name,
		folder,
		kind: manifest.kind,
		name: pkg.name,
		version: pkg.version ?? null,
		description: manifest.description,
		license: pkg.license ?? null,
		published: pkg.private !== true,
		type: pkg.type ?? 'commonjs',
		exports: pkg.exports ? Object.keys(pkg.exports) : [],
		keywords: pkg.keywords ?? [],
		engines: pkg.engines ?? {},
		internal,
		platforms: manifest.platforms,
		entry: manifest.entry,
		test: manifest.test,
		where: manifest.where ?? [],
		source: `${REPOSITORY}/tree/${BRANCH}/${folder}`,
		intro: renderMarkdown(readme.intro, { link }),
		sections: readme.sections.map((s) => ({
			heading: s.heading,
			html: renderMarkdown(s.body, { link, headingShift: 1 })
		})),
		changes: latestChanges(folder),
		api: api.map((a) => ({ ...a, source: `${REPOSITORY}/blob/${BRANCH}/${a.file}` }))
	};
}

/**
 * The reference of every module, packages first, then apps.
 * @returns {object[]} One reference per module.
 */
export function allModules() {
	return moduleFolders()
		.map(moduleReference)
		.sort((a, b) =>
			a.kind === b.kind ? a.slug.localeCompare(b.slug) : a.kind === 'package' ? -1 : 1
		);
}
