// tools/lib/site-content.cjs

/**
 * ==============================================================================
 * MODULE: Site Content Extractors
 * DESCRIPTION:
 * The pure readers behind the website's generated content model
 * ({tools.codegen}/codegen-site-content.cjs): a module README cut into its
 * sections and code examples, a package changelog cut into its releases, and
 * the public API of a Lua module read from its LuaDoc comments. The API of a
 * JavaScript entry is read by site-js-api.cjs. Each takes text, never a path,
 * so the gate feeds them planted sources.
 *
 * FEATURES & RATIONALE:
 * 1. Documentation is read, never retyped: the site shows what the README,
 *    the changelog and the doc comments of the code say, so a change there
 *    reaches the site through the drift gate instead of a second copy.
 * 2. Fail fast: an unterminated code fence or a heading that names no release
 *    throws with the place, rather than publishing a half-read page.
 * ==============================================================================
 */

'use strict';

// =====================================
// ======= 1/ README and changes =======
// =====================================

/** The fence that opens and closes a Markdown code block. */
const FENCE = /^(```|~~~)\s*([\w+-]*)\s*$/;

/**
 * Follows the code fences of a Markdown text, one line at a time.
 * @param {{marker: string, language: string, code: string[]}|null} fence The open fence.
 * @param {string} line The next line.
 * @param {(fence: {language: string, code: string[]}) => void} onClose Takes a fence once closed.
 * @returns {{marker: string, language: string, code: string[]}|null} The fence open after the line.
 */
function nextFence(fence, line, onClose) {
	const match = FENCE.exec(line);
	if (!fence) return match ? { marker: match[1], language: match[2] || 'text', code: [] } : null;
	if (match && match[1] === fence.marker) {
		onClose(fence);
		return null;
	}
	fence.code.push(line);
	return fence;
}

/**
 * Cuts a Markdown text into its title, summary and level-two sections.
 * @param {string} text The README.
 * @param {string} where Its path, for errors.
 * @returns {{title: string, summary: string, sections: {heading: string, markdown: string}[],
 *   examples: {section: string, language: string, code: string}[]}} The parts.
 * @throws {Error} On a README without a title or with an unterminated fence.
 */
function readmeParts(text, where) {
	let title = null;
	const intro = [];
	const sections = [];
	const examples = [];
	let current = null;
	let fence = null;
	const keepLine = (line) => (current ? current.lines : intro).push(line);
	const keepExample = ({ language, code }) =>
		examples.push({ section: current ? current.heading : '', language, code: code.join('\n') });
	for (const line of text.replace(/\r\n/g, '\n').split('\n')) {
		const wasFenced = fence !== null;
		fence = nextFence(fence, line, keepExample);
		if (wasFenced || fence) keepLine(line);
		else if (title === null && /^<!--.*-->$/.test(line.trim())) continue;
		else if (title === null && line.startsWith('# ')) title = line.slice(2).trim();
		else if (line.startsWith('## ')) {
			current = { heading: line.slice(3).trim(), lines: [] };
			sections.push(current);
		} else keepLine(line);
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

/** A line of the recipes' index: « - [Add a layout](add-a-layout.md): … ». */
const RECIPE_LINK = /^- \[[^\]]+\]\(([a-z0-9-]+)\.md\)/gm;

/**
 * The how-to recipes, in the order their index lists them.
 * @param {string} dir Their folder, whose README.md is the index.
 * @param {(rel: string) => string|null} read The text of a repository file, null when absent.
 * @returns {{name: string, source: string, title: string, summary: string, sections: object[]}[]}
 *   The recipes; a short one has its whole text in its summary.
 * @throws {Error} When the index lists none or names a missing one.
 */
function recipes(dir, read) {
	const index = read(`${dir}/README.md`) ?? '';
	const names = [...index.matchAll(RECIPE_LINK)].map((match) => match[1]);
	if (names.length === 0) throw new Error(`${dir}/README.md: lists no recipe`);
	return names.map((name) => {
		const source = `${dir}/${name}.md`;
		const text = read(source);
		if (text === null) throw new Error(`${source}: missing`);
		const { title, summary, sections } = readmeParts(text, source);
		return { name, source, title, summary, sections };
	});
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
// ======= 2/ Lua modules =======
// ==============================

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
	recipes,
	readmeParts,
	changelogReleases,
	luaApi
});
