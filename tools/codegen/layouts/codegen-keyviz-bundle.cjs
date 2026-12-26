// tools/codegen/layouts/codegen-keyviz-bundle.cjs

/**
 * ==============================================================================
 * MODULE: Keyviz Classic Bundle Generator
 * DESCRIPTION:
 * Writes @ergopti/keyviz as one classic script that defines the global
 * KEYVIZ, for the shared pages the app windows open: the macOS and Linux
 * hosts inline every script of a page into its HTML and load it without a
 * base URL, so an ES module and its import map cannot run there. The typing
 * trainer reads keyviz through this bundle on every host (site, Lab, the
 * three app windows), so there is one path. A page that draws a board of its
 * own and mounts nothing loads the drawing alone, half the weight: the same
 * global, the same functions, no shipped geometry (keyviz_drawing.js), with
 * the package's rules for what it draws (keyviz_drawing.css), without those of
 * the magnifier, the legend and the toolbar it cannot write.
 *
 * FEATURES & RATIONALE:
 * 1. A projection, not a fork: a bundle is one of the package's entries
 *    (its web entry, its drawing entry) as rolldown, the bundler Vite already ships, writes
 *    it; it is regenerated when the package changes, and the no-drift gate
 *    refuses a hand edit.
 * 2. Deterministic: no minification, no source map, no timestamp; the
 *    lockfile pins rolldown, so the same sources give the same bytes.
 *    The comments stay in the package: they type its API, and no page reads them.
 * 3. Fail fast: a bundle that does not define KEYVIZ with the package's
 *    entries throws.
 *
 * USAGE:  npm run gen (the generator registry runs this script; --check
 *         compares instead of writing)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../lib/repo-paths.cjs');
const { shared } = require('../../lib/paths.cjs');

/**
 * The bundles: the entry of the package's exports, where the shared pages read it, the exports
 * a page uses and those it must not carry.
 */
const BUNDLES = Object.freeze([
	{
		entry: '.',
		output: repoPaths.rel('lab.ui', '_generated', 'keyviz_bundle.js'),
		required: ['mountKeyviz', 'getGeometry', 'DEFAULT_LABELS'],
		absent: []
	},
	{
		entry: './drawing',
		output: repoPaths.rel('lab.ui', '_generated', 'keyviz_drawing.js'),
		required: ['buildViewModel', 'renderSvg', 'validateGeometry', 'nearestKey', 'rowEdge'],
		absent: ['mountKeyviz', 'getGeometry', 'parseKeylayout'],
		style: repoPaths.rel('lab.ui', '_generated', 'keyviz_drawing.css')
	}
]);

// The package's stylesheet, and the two classes of a board that the page which
// draws it writes itself, as mountKeyviz does.
const STYLESHEET = Object.freeze(['src', 'web', 'keyviz.css']);
const PAGE_CLASSES = Object.freeze(['keyviz-root', 'keyviz-board']);

/** The global a bundle defines; a page loads one of them. */
const GLOBAL = 'KEYVIZ';

/**
 * Bundles an entry of the package into a classic script.
 * @param {{entry: string, output: string}} target - One of BUNDLES.
 * @returns {Promise<string>} The script's text, header included.
 */
async function render({ entry, output: file }) {
	const { rolldown } = await import('rolldown');
	const root = repoPaths.abs('keyviz');
	// Read here: the lint asks for the names of the bundles where the package is not checked out.
	const manifest = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
	const input = path.join(root, manifest.exports[entry]);
	const bundle = await rolldown({ input, logLevel: 'silent' });
	try {
		const { output } = await bundle.generate({ format: 'iife', name: GLOBAL, comments: false });
		if (output.length !== 1) throw new Error(`keyviz bundle: ${output.length} chunks, expected 1`);
		const header = [
			`// ${path.relative(path.dirname(shared()), path.join(repoPaths.REPO_ROOT, file)).split(path.sep).join('/')}`,
			'',
			'// ==========================================',
			'// AUTO-GENERATED — do not edit manually',
			`// Source: ${path.relative(repoPaths.REPO_ROOT, input).split(path.sep).join('/')} (@ergopti/keyviz)`,
			'// Run: npm run gen',
			'// ==========================================',
			'',
			`// @ergopti/keyviz as one classic script defining ${GLOBAL}, for the pages`,
			'// an app host inlines without a base URL.',
			'// eslint-disable-next-line no-unused-vars',
			''
		].join('\n');
		return header + output[0].code;
	} finally {
		await bundle.close();
	}
}

/** The generated notice of a file, in its own comment marks. */
function notice(file, source, open, close) {
	const shown = path.relative(path.dirname(shared()), path.join(repoPaths.REPO_ROOT, file));
	return [
		shown.split(path.sep).join('/'),
		'',
		'==========================================',
		'AUTO-GENERATED — do not edit manually',
		`Source: ${source}`,
		'Run: npm run gen',
		'=========================================='
	]
		.map((line) => (line === '' ? '' : `${open}${line}${close}`))
		.join('\n');
}

/**
 * The package's stylesheet for a bundle that does not carry every part: a
 * selector goes when it names a class the whole bundle writes and this one
 * does not, or one of a family it alone builds.
 * @param {string} script - The bundle's text.
 * @param {string} whole - The text of the bundle that carries every part.
 * @param {{style: string}} target - One of BUNDLES.
 * @returns {string} The stylesheet's text, header included.
 */
function renderStyle(script, whole, { style }) {
	// Read here, like rolldown: the lint reads this module without the packages.
	const postcss = require('postcss');
	const names = (text) => new Set(text.match(/keyviz-[a-z0-9-]+/g));
	const written = names(script);
	const absent = names(whole);
	for (const name of [...written, ...PAGE_CLASSES]) absent.delete(name);
	// A name cut at its last dash is built with a value after it (keyviz-mag-<area>).
	const families = [...absent].filter((name) => name.endsWith('-'));
	const missing = (name) => absent.has(name) || families.some((family) => name.startsWith(family));
	const root = postcss.parse(fs.readFileSync(repoPaths.abs('keyviz', ...STYLESHEET), 'utf8'));
	let dropped = 0;
	root.walkComments((comment) => comment.remove());
	root.walkRules((rule) => {
		if (rule.parent.type === 'atrule' && rule.parent.name.endsWith('keyframes')) return;
		const kept = rule.selectors.filter((selector) =>
			(selector.match(/\.keyviz-[a-z0-9-]+/g) || []).every((name) => !missing(name.slice(1)))
		);
		dropped += rule.selectors.length - kept.length;
		if (kept.length === 0) rule.remove();
		else if (kept.length < rule.selectors.length) rule.selectors = kept;
	});
	root.walkAtRules((rule) => {
		if (rule.nodes && rule.nodes.length === 0) rule.remove();
	});
	if (dropped === 0) throw new Error(`${style}: the drawing leaves out no rule of the package`);
	const source = `${repoPaths.rel('keyviz', ...STYLESHEET)} (@ergopti/keyviz)`;
	return `${notice(style, source, '/* ', ' */')}\n\n${root.toString().trim()}\n`;
}

/** Writes a generated file, or refuses one that differs from its source. */
function settle(output, text, check) {
	const file = path.join(repoPaths.REPO_ROOT, output);
	if (check) {
		const current = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null;
		if (current !== text) throw new Error(`${output} is stale: run this generator`);
		console.log(`[OK] ${output} is current.`);
		return;
	}
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, text, 'utf8');
	console.log(`wrote ${output}`);
}

/** Checks that a bundle defines the global with the exports pages use, and no other part. */
function verify(text, { output, required, absent }) {
	const context = vm.createContext({});
	vm.runInContext(text, context);
	const value = vm.runInContext(`typeof ${GLOBAL} === 'object' ? ${GLOBAL} : null`, context);
	if (!value) throw new Error(`${output}: no global ${GLOBAL}`);
	for (const name of required)
		if (!(name in value)) throw new Error(`${output}: ${GLOBAL} has no ${name}`);
	for (const name of absent)
		if (name in value) throw new Error(`${output}: ${GLOBAL} carries ${name}`);
}

async function main(args = process.argv.slice(2)) {
	// The first bundle carries every part of the package.
	let whole = null;
	for (const target of BUNDLES) {
		const text = await render(target);
		verify(text, target);
		settle(target.output, text, args.includes('--check'));
		if (!whole) whole = text;
		if (target.style)
			settle(target.style, renderStyle(text, whole, target), args.includes('--check'));
	}
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});

module.exports = { BUNDLES, GLOBAL, render, verify };
