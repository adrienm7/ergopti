// apps/video/src/node/scripts/render.mjs
//
// Renders the film (the Promo composition) to <out>/<release asset name>, the
// name manifest/paths.json release_media gives it from manifest/products.json
// (the site's releaseMedia.js), so a product rename renames the file, the
// release asset and the page's URL together.
// The render goes to a draft file first and becomes the final file only once
// check-flicker passes, so a flickering film is never published. Run after
// prepare.mjs and make-audio.mjs (npm run render does both). Usage:
//   node src/node/scripts/render.mjs [--out <folder>]   (default: out/)

import { bundle } from '@remotion/bundler';
import { renderMedia, selectComposition } from '@remotion/renderer';
import { execFileSync } from 'node:child_process';
import { mkdirSync, renameSync, rmSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { products, repoPaths } from './repo-paths.mjs';
import { CHROMIUM_OPTIONS } from './chromium-options.mjs';
import { keyvizWebpack } from './keyviz-webpack.mjs';

const { releaseAsset } = await import(
	pathToFileURL(repoPaths.abs('site.lib', 'releaseMedia.js')).href
);

const VIDEO_ROOT = repoPaths.abs('video');
/** The film's file name: its release asset name. */
const FILM_NAME = releaseAsset(repoPaths.manifest, products.manifest, 'promo_film');

/**
 * Reads the --out folder, relative to the working directory, or out/ of the app.
 * @param {string[]} args
 * @returns {string} Absolute folder.
 */
function outFolder(args) {
	const at = args.indexOf('--out');
	if (at === -1) return join(VIDEO_ROOT, 'out');
	const value = args[at + 1];
	if (!value || value.startsWith('--')) throw new Error('--out needs a folder');
	return resolve(value);
}

const outDir = outFolder(process.argv.slice(2));
mkdirSync(outDir, { recursive: true });
const draft = join(outDir, FILM_NAME.replace(/\.mp4$/, '.draft.mp4'));
const film = join(outDir, FILM_NAME);
rmSync(film, { force: true });

const serveUrl = await bundle({
	entryPoint: join(VIDEO_ROOT, 'src/common/index.ts'),
	publicDir: join(VIDEO_ROOT, 'public'),
	webpackOverride: keyvizWebpack
});
// The bundle is a copy of the project in the temp folder; never leave it behind.
try {
	const composition = await selectComposition({
		serveUrl,
		id: 'Promo',
		chromiumOptions: CHROMIUM_OPTIONS
	});
	await renderMedia({
		serveUrl,
		composition,
		codec: 'h264',
		outputLocation: draft,
		// The CLI settings of remotion.config.ts, which the renderer API does not read.
		imageFormat: 'jpeg',
		jpegQuality: 92,
		chromiumOptions: CHROMIUM_OPTIONS,
		timeoutInMilliseconds: 60000
	});
} finally {
	rmSync(serveUrl, { recursive: true, force: true });
}
execFileSync(process.execPath, [join(VIDEO_ROOT, 'src/node/scripts/check-flicker.mjs'), draft], {
	stdio: 'inherit'
});
renameSync(draft, film);
console.log(`render: ${film}`);
