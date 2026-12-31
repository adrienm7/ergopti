// tools/build/site/site-page-bundles.cjs

/**
 * ==============================================================================
 * MODULE: Bundles of the Published Lab Pages
 * DESCRIPTION:
 * A shared page names each of its scripts and style sheets, up to sixty: read
 * from the application's own folder they cost nothing, over a network each is a
 * request. The site's copy of a page names a few bundles instead, each one the
 * files that followed one another, whole and in the same order.
 *
 * FEATURES & RATIONALE:
 * 1. Made when the site is built, never committed. Every file keeps its own
 *    address too: workers and pages loaded on demand read them there.
 * 2. A script stays alone when joining it would change it: one that asks for
 *    its own address (`currentScript`), or whose first statement makes the whole
 *    file strict.
 * 3. A bundle stops growing at BUNDLE_MAX_BYTES: the browser runs a script in
 *    one go, and a page cannot answer meanwhile.
 * 4. The style sheets become one, at the place of the first: their order is
 *    kept, and none names another file.
 * ==============================================================================
 */

'use strict';

const path = require('node:path').posix;

/** Below this, a script runs well within the 50 ms a page may be busy. */
const BUNDLE_MAX_BYTES = 400_000;
const SCRIPT = /<script( defer)? src="([^"]+)"><\/script>/g;
const SHEET = /<link rel="stylesheet" href="([^"]+)" \/>/g;
const COMMENT = String.raw`\/\/[^\n]*\n|\/\*[\s\S]*?\*\/`;
const STRICT = new RegExp(`^(?:\\s|${COMMENT})*(['"])use strict\\1`);
const FOLDER = '_bundles';

/** Whether a script means the same once others stand before it in one file. */
const joins = (text) => !/\bcurrentScript\b/.test(text) && !STRICT.test(text);

/**
 * The scripts of a page in groups, in order.
 * @param {Array<{tag: string, defer: string, file: string, gap: string}>} scripts
 *   Each script, and the markup between it and the one before.
 * @param {(file: string) => string} read A published file's text.
 * @returns {Array<typeof scripts>} Groups of one or more.
 */
function groupsOf(scripts, read) {
	const groups = [];
	let size = 0;
	let open = false;
	for (const script of scripts) {
		const text = read(script.file);
		const fits = joins(text);
		const last = groups.at(-1);
		if (
			open &&
			fits &&
			last[0].defer === script.defer &&
			/^\s*$/.test(script.gap) &&
			size + text.length <= BUNDLE_MAX_BYTES
		) {
			last.push(script);
			size += text.length;
		} else {
			groups.push([script]);
			size = text.length;
		}
		open = fits;
	}
	return groups;
}

/**
 * A page with its files joined.
 * @param {string} name The page's folder name.
 * @param {string} html Its published markup.
 * @param {(file: string) => string} read The text of a file, by its address in the page.
 * @returns {{html: string, files: Map<string, string>}} The markup, and each
 *   bundle by its path in the page's folder.
 * @throws {Error} When a style sheet names another file: moved, it would not find it.
 */
function bundlePage(name, html, read) {
	const files = new Map();
	const sheets = [...html.matchAll(SHEET)];
	let page = html;
	if (sheets.length > 1) {
		const texts = sheets.map(([, file]) => read(file));
		texts.forEach((text, index) => {
			if (/@import|url\((?!\s*['"]?(?:data:|#))/.test(text))
				throw new Error(`site-page-bundles: ${name}: ${sheets[index][1]} names another file`);
		});
		const file = `${FOLDER}/${name}.css`;
		files.set(file, texts.join('\n'));
		let first = true;
		page = page.replace(SHEET, () => {
			const kept = first ? `<link rel="stylesheet" href="${file}" />` : '';
			first = false;
			return kept;
		});
	}
	let end = 0;
	const scripts = [...page.matchAll(SCRIPT)].map((match) => {
		const gap = page.slice(end, match.index);
		end = match.index + match[0].length;
		return { tag: match[0], defer: match[1] ?? '', file: match[2], gap };
	});
	let count = 0;
	for (const group of groupsOf(scripts, read)) {
		if (group.length === 1) continue;
		const file = `${FOLDER}/${name}_${++count}.js`;
		// A line that ends without its semicolon must not run into the next file.
		files.set(file, group.map((script) => read(script.file)).join('\n;\n'));
		const [head, ...rest] = group;
		page = page.replace(head.tag, `<script${head.defer} src="${file}"></script>`);
		for (const script of rest) page = page.replace(script.gap + script.tag, '');
	}
	return { html: page, files };
}

/**
 * The bundles of several pages of the shared tree.
 * @param {string[]} pages Their folder names.
 * @param {(file: string) => string} read A published file's text, by its path in the shared tree.
 * @returns {Map<string, string>} Path in the shared tree → text.
 */
function pageBundles(pages, read) {
	const out = new Map();
	for (const name of pages) {
		const folder = `ui/${name}`;
		const { html, files } = bundlePage(name, read(`${folder}/index.html`), (file) =>
			read(path.join(folder, file))
		);
		out.set(`${folder}/index.html`, html);
		for (const [file, text] of files) out.set(`${folder}/${file}`, text);
	}
	return out;
}

module.exports = { BUNDLE_MAX_BYTES, bundlePage, pageBundles };
