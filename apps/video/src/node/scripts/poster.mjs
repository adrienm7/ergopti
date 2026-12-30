// apps/video/src/node/scripts/poster.mjs
//
// Renders the film's poster: one still of the opening scene, once its title
// and tagline are on screen, to the site's film folder ({site_media}/film/
// poster.jpg). The site shows it before the film plays and in place of the
// film when a build has no release to play from, so it is committed with the
// captions and redone only when the opening scene changes. Run after
// prepare.mjs (npm run poster does both).

import { bundle } from '@remotion/bundler';
import { renderStill, selectComposition } from '@remotion/renderer';
import { mkdirSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { repoPaths } from './repo-paths.mjs';
import { CHROMIUM_OPTIONS } from './chromium-options.mjs';
import { keyvizWebpack } from './keyviz-webpack.mjs';

const VIDEO_ROOT = repoPaths.abs('video');
/** The opening scene's frame where the name and tagline have settled. */
const POSTER_FRAME = 125;
const output = repoPaths.abs('site_media', 'film', 'poster.jpg');

mkdirSync(join(output, '..'), { recursive: true });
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
	await renderStill({
		serveUrl,
		composition,
		frame: POSTER_FRAME,
		output,
		imageFormat: 'jpeg',
		jpegQuality: 85,
		chromiumOptions: CHROMIUM_OPTIONS,
		timeoutInMilliseconds: 60000
	});
} finally {
	rmSync(serveUrl, { recursive: true, force: true });
}
console.log(`poster: ${output}`);
