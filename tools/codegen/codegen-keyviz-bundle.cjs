// tools/codegen/codegen-keyviz-bundle.cjs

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
 * global, the same functions, no shipped geometry (keyviz_drawing.js).
 *
 * FEATURES & RATIONALE:
 * 1. A projection, not a fork: a bundle is one of the package's entries
 *    (its web entry, its drawing entry) as rolldown, the bundler Vite already ships, writes
 *    it; it is regenerated when the package changes, and the no-drift gate
 *    refuses a hand edit.
 * 2. Deterministic: no minification, no source map, no timestamp; the
 *    lockfile pins rolldown, so the same sources give the same bytes.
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
const repoPaths = require('../lib/repo-paths.cjs');
const { shared } = require('../lib/paths.cjs');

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
		absent: ['mountKeyviz', 'getGeometry', 'parseKeylayout']
	}
]);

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
		const { output } = await bundle.generate({ format: 'iife', name: GLOBAL });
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
	for (const target of BUNDLES) {
		const text = await render(target);
		verify(text, target);
		const file = path.join(repoPaths.REPO_ROOT, target.output);
		if (args.includes('--check')) {
			const current = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null;
			if (current !== text) throw new Error(`${target.output} is stale: run this generator`);
			console.log(`[OK] ${target.output} is current.`);
			continue;
		}
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text, 'utf8');
		console.log(`wrote ${target.output}`);
	}
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});

module.exports = { BUNDLES, GLOBAL, render, verify };
