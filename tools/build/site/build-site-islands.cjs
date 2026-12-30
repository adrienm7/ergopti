// tools/build/site/build-site-islands.cjs

/**
 * ==============================================================================
 * MODULE: Site Islands Build
 * DESCRIPTION:
 * Bundles the live parts of the static pages into the built site, one folder
 * per island under js/. The pages themselves ship no client app: a page's
 * small starter imports its island when the visitor asks for it.
 *
 * FEATURES & RATIONALE:
 * 1. Runs after `vite build`, on the folder it wrote: the static tree takes
 *    tracked files only, and a bundle is not one.
 * 2. The entry keeps a fixed name, which the page links; what it loads later
 *    (a layout, a list of abbreviations) is a chunk named by its content.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const ISLANDS = Object.freeze(['playground', 'keyviz', 'dashboards', 'lab']);
const OUTPUT = path.join(repoPaths.REPO_ROOT, 'build', 'js');

/** The names the islands import their data and the packages outside the workspaces by. */
function aliases() {
	return {
		'@ergopti/hotstrings-web': repoPaths.abs('hotstrings_web', 'src', 'web', 'index.ts'),
		'#layouts-registry': repoPaths.abs('layouts.registry'),
		'#hotstrings-catalogue': repoPaths.abs('hotstrings', '_generated', 'web', 'catalogue')
	};
}

/** Bundles every island. */
async function main() {
	const { build } = await import('vite');
	const { svelte } = await import('@sveltejs/vite-plugin-svelte');
	for (const name of ISLANDS)
		await build({
			configFile: false,
			root: repoPaths.REPO_ROOT,
			base: './',
			publicDir: false,
			logLevel: 'warn',
			resolve: { alias: aliases() },
			plugins: [svelte({ configFile: false })],
			build: {
				outDir: path.join(OUTPUT, name),
				emptyOutDir: true,
				copyPublicDir: false,
				modulePreload: false,
				rollupOptions: {
					input: repoPaths.abs('site', 'lib', 'islands', name, 'index.js'),
					preserveEntrySignatures: 'exports-only',
					output: {
						format: 'es',
						entryFileNames: 'index.js',
						chunkFileNames: '[name]-[hash].js',
						assetFileNames: '[name]-[hash][extname]'
					}
				}
			}
		});
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});

module.exports = { aliases };
