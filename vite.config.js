import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { sveltekit } from '@sveltejs/kit/vite';
import { enhancedImages } from '@sveltejs/enhanced-img';
import adapter from '@sveltejs/adapter-static';
import repoPaths from '#paths';

const { pathAliases } = createRequire(import.meta.url)(
	repoPaths.abs('tools.lib', 'path-aliases.cjs')
);

// Allow overriding the base path at build time via the BASE_PATH environment variable.
// Useful when deploying the site under a subpath like /dev/ on GitHub Pages.
const base = process.env.BASE_PATH || '';

// The legal pages are in no build before their publisher approves them.
const legal = JSON.parse(readFileSync(repoPaths.abs('site', 'content/legal/facts.json'), 'utf8'));
const UNPUBLISHED = legal.reviewed ? [] : ['/(site)/[[lang=language]]/legal/[page]'];

const config = {
	resolve: { alias: pathAliases() },
	plugins: [
		enhancedImages(), // must come before the SvelteKit plugin
		sveltekit({
			adapter: adapter({
				// The local site gate reads no compressed copy; what is published has them.
				precompress: process.env.ERGOPTI_SITE_PRECOMPRESS !== 'off'
			}),
			paths: {
				base
			},
			// The site's source and public folders come from manifest/paths.json, so a
			// folder move ({tools.maintainer}/move-folder.cjs) needs no edit here.
			files: {
				src: repoPaths.rel('site'),
				// The public tree predev and prebuild assemble from the manifest's
				// public map, so a folder move keeps every URL.
				assets: repoPaths.manifest.public_tree
			},
			prerender: {
				handleUnseenRoutes: ({ routes, message }) => {
					if (routes.some((route) => !UNPUBLISHED.includes(route))) throw new Error(message);
				}
			},
			// The stylesheets of a page travel inside it: no request stands before the
			// first paint. The tools under /lab keep their larger ones as files.
			inlineStyleThreshold: 32768,
			// Nothing on the site reads updated.current, so keep the SvelteKit 2
			// behaviour of never polling _app/version.json.
			version: {
				pollInterval: 0
			}
		})
	],
	assetsInclude: ['**/*.toml', '**/*.keylayout', '**/*.kbe', '**/*.exe', '**/*.ahk']
};

export default config;
