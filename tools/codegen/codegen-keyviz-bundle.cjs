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
 * three app windows), so there is one path.
 *
 * FEATURES & RATIONALE:
 * 1. A projection, not a fork: the bundle is the package's public entry
 *    (its web entry) as rolldown, the bundler Vite already ships, writes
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

/** The package's browser entry, as its package.json exports it. */
const ENTRY = path.join(repoPaths.abs('keyviz'), 'src', 'web', 'index.js');

/** Where the shared pages read the bundle. */
const OUTPUT_REL = repoPaths.rel('lab.ui', '_generated', 'keyviz_bundle.js');

/** The global the bundle defines. */
const GLOBAL = 'KEYVIZ';

/** Exports a page uses, checked in the written bundle. */
const REQUIRED_EXPORTS = Object.freeze(['mountKeyviz', 'getGeometry', 'DEFAULT_LABELS']);

/**
 * Bundles the package's entry into a classic script.
 * @returns {Promise<string>} The script's text, header included.
 */
async function render() {
	const { rolldown } = await import('rolldown');
	const bundle = await rolldown({ input: ENTRY, logLevel: 'silent' });
	try {
		const { output } = await bundle.generate({ format: 'iife', name: GLOBAL });
		if (output.length !== 1) throw new Error(`keyviz bundle: ${output.length} chunks, expected 1`);
		const header = [
			`// ${path.relative(path.dirname(shared()), path.join(repoPaths.REPO_ROOT, OUTPUT_REL)).split(path.sep).join('/')}`,
			'',
			'// ==========================================',
			'// AUTO-GENERATED — do not edit manually',
			`// Source: ${path.relative(repoPaths.REPO_ROOT, ENTRY).split(path.sep).join('/')} (@ergopti/keyviz)`,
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

/** Checks that the bundle defines the global with the exports pages use. */
function verify(text) {
	const context = vm.createContext({});
	vm.runInContext(text, context);
	const value = vm.runInContext(`typeof ${GLOBAL} === 'object' ? ${GLOBAL} : null`, context);
	if (!value) throw new Error(`keyviz bundle: no global ${GLOBAL}`);
	for (const name of REQUIRED_EXPORTS)
		if (!(name in value)) throw new Error(`keyviz bundle: ${GLOBAL} has no ${name}`);
}

async function main(args = process.argv.slice(2)) {
	const text = await render();
	verify(text);
	const file = path.join(repoPaths.REPO_ROOT, OUTPUT_REL);
	if (args.includes('--check')) {
		const current = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null;
		if (current !== text) throw new Error(`${OUTPUT_REL} is stale: run this generator`);
		console.log(`[OK] ${OUTPUT_REL} is current.`);
		return;
	}
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, text, 'utf8');
	console.log(`wrote ${OUTPUT_REL}`);
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});

module.exports = { OUTPUT_REL, GLOBAL, render, verify };
