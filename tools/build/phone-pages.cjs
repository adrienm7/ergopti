// tools/build/phone-pages.cjs

/**
 * ==============================================================================
 * MODULE: Pages Of The Computers For The Phone Applications
 * DESCRIPTION:
 * Turns a page folder of the repository into the few files a phone application
 * carries: index.html, one script, one stylesheet and the texts of each
 * language. Android and iOS call it with the same list (PAGES), so both open the
 * same page.
 *
 * FEATURES & RATIONALE:
 * 1. The page is not written twice: its index.html names its scripts and
 *    stylesheets as on a computer, and they are read where they live.
 * 2. Only what it uses: a language keeps the texts whose name stands in the
 *    page's files, or starts as the page says for the names it builds.
 * 3. Smaller and faster to open: each kind of file is one request, and the
 *    scripts are minified, with the notices their licenses ask to keep.
 * 4. No inline script or style: the policy of the pages refuses them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const products = require('#products');
const repoPaths = require('#paths');

/**
 * The pages, by the name each application opens it with. index: its document. beside: the folders its other files are
 * found from when they are not next to it, that of the page on the computers first. texts: how the names of the texts it builds
 * begin.
 */
const PAGES = Object.freeze({
	// The Lab: brings a layout into the keyboard from any of its formats, and changes one.
	layout: {
		index: repoPaths.abs('lab', 'src', 'web', 'layout_phone', 'index.html'),
		beside: [
			repoPaths.abs('lab.ui', 'layout_phone'),
			repoPaths.abs('packages', 'features', 'touch-keyboard', 'src', 'common', 'engine')
		],
		texts: ['edit_history.step.', 'layout_analysis.formats.', 'layout_editor.fill.level.']
	}
});

const LOCALES = repoPaths.abs('i18n.package', 'locales');
/** What every page starts with: the frame's own side. */
const FRAME = repoPaths.abs('packages', 'features', 'touch-keyboard', 'src', 'web', 'app_page.js');

const SCRIPT = /[ \t]*<script\s+src="([^"]+)"\s*><\/script>\n?/g;
const STYLE = /[ \t]*<link\s+rel="stylesheet"\s+href="([^"]+)"\s*\/?>\n?/g;
/** A comment that a license asks to keep. */
const NOTICE = /\/\*!.*?\*\//gs;
const read = (file) => fs.readFileSync(file, 'utf8');

/** Where a file the document names is: next to it, else in the folders of `beside`. */
function found({ index, beside = [] }, name) {
	const file = [path.dirname(index), ...[beside].flat()]
		.map((folder) => path.resolve(folder, name))
		.find((candidate) => fs.existsSync(candidate));
	if (!file) throw new Error(`${index}: no ${name}`);
	return file;
}

/** The files a document names, in order, and the document without them. */
function split(page) {
	const files = { scripts: [FRAME], styles: [] };
	const take = (list) => (_, name) => {
		list.push(found(page, name));
		return '';
	};
	const html = read(page.index)
		.replace(SCRIPT, take(files.scripts))
		.replace(STYLE, take(files.styles));
	const inline = /<(script|style)\b|\son[a-z]+=|\sstyle=/i.exec(html);
	if (inline) throw new Error(`${page.index}: the policy of the pages refuses ${inline[0].trim()}`);
	if (!html.includes('</head>')) throw new Error(`${page.index}: no </head>`);
	return { ...files, html };
}

/** The names of the texts a page uses. */
function used(page, sources, all) {
	const written = new Set(sources.join('\n').match(/[a-z][\w-]*(?:\.[\w-]+)+/g));
	const names = Object.keys(all).filter(
		(name) => written.has(name) || (page.texts ?? []).some((start) => name.startsWith(start))
	);
	for (const start of page.texts ?? [])
		if (!names.some((name) => name.startsWith(start)))
			throw new Error(`${page.index}: no text starts with ${start}`);
	return names;
}

/** One file from several, each with a line of its own to end. */
const joined = (files) => files.map(read).join('\n');

/** The scripts as one, with what their licenses ask to keep in front. */
async function script(files) {
	const { minifySync } = await import(pathToFileURL(require.resolve('vite')).href);
	const text = joined(files);
	const { code, errors } = minifySync('page.js', text, { module: false });
	if (errors.length > 0) throw new Error(`page.js: ${errors[0].message}`);
	return [...new Set(text.match(NOTICE)), code].join('\n');
}

/**
 * Writes one page.
 * @param {{index: string, beside?: string | string[], texts?: string[]}} page - The page, as in PAGES.
 * @param {string} out - The folder it goes to.
 */
async function build(page, out) {
	const { html, scripts, styles } = split(page);
	const sources = [read(page.index), ...scripts.map(read)];
	fs.mkdirSync(path.join(out, 'texts'), { recursive: true });
	const names = used(page, sources, JSON.parse(read(path.join(LOCALES, 'en.json'))));
	for (const file of fs.readdirSync(LOCALES).filter((name) => name.endsWith('.json'))) {
		const texts = JSON.parse(read(path.join(LOCALES, file)));
		const kept = names.map((name) => [name, products.fillText(texts[name])]);
		fs.writeFileSync(path.join(out, 'texts', file), JSON.stringify(Object.fromEntries(kept)));
	}
	fs.writeFileSync(path.join(out, 'page.js'), await script(scripts));
	fs.writeFileSync(path.join(out, 'page.css'), joined(styles));
	const loads = '<link rel="stylesheet" href="page.css" /><script src="page.js"></script>';
	fs.writeFileSync(path.join(out, 'index.html'), html.replace('</head>', `${loads}</head>`));
}

/** Writes every page of the applications, each in a folder of its name. */
async function buildAll(out) {
	for (const [name, page] of Object.entries(PAGES)) await build(page, path.join(out, name));
}

/** The files the pages carry into the applications, the documents included. */
const served = () =>
	Object.values(PAGES).flatMap((page) => {
		const { scripts, styles } = split(page);
		return [page.index, ...scripts, ...styles];
	});

module.exports = Object.freeze({ PAGES, build, buildAll, found, served });
