// apps/video/src/node/scripts/stills.mjs
//
// Renders a few frames of every scene into out/stills/ for a quick visual
// review without playing the film. Usage:
//   node src/node/scripts/stills.mjs [scene-id ...] [--at=0.3,0.6,0.95]

import { bundle } from '@remotion/bundler';
import { renderStill, selectComposition } from '@remotion/renderer';
import { mkdirSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { repoPaths } from './repo-paths.mjs';
import { CHROMIUM_OPTIONS } from './chromium-options.mjs';
import { keyvizWebpack } from './keyviz-webpack.mjs';

const VIDEO_ROOT = repoPaths.abs('video');
const OUT_DIR = join(VIDEO_ROOT, 'out/stills');

const args = process.argv.slice(2);
const atArg = args.find((a) => a.startsWith('--at='));
const fractions = atArg ? atArg.slice(5).split(',').map(Number) : [0.3, 0.6, 0.95];
const only = args.filter((a) => !a.startsWith('--'));

mkdirSync(OUT_DIR, { recursive: true });
const serveUrl = await bundle({
	entryPoint: join(VIDEO_ROOT, 'src/common/index.ts'),
	publicDir: join(VIDEO_ROOT, 'public'),
	webpackOverride: keyvizWebpack
});
// The bundle is a copy of the project in the temp folder; never leave it behind.
try {
	const timeline = (
		await import('../../../catalog/common/timeline.json', { with: { type: 'json' } })
	).default;
	const ids = only.length > 0 ? only : timeline.scenes.map((s) => s.id);

	for (const id of ids) {
		const composition = await selectComposition({
			serveUrl,
			id: `Scene-${id}`,
			chromiumOptions: CHROMIUM_OPTIONS
		});
		for (const fraction of fractions) {
			const frame = Math.min(
				composition.durationInFrames - 1,
				Math.round(fraction * composition.durationInFrames)
			);
			const output = join(OUT_DIR, `${id}-${String(frame).padStart(3, '0')}.jpeg`);
			await renderStill({
				serveUrl,
				composition,
				frame,
				output,
				imageFormat: 'jpeg',
				scale: 0.5,
				chromiumOptions: CHROMIUM_OPTIONS,
				timeoutInMilliseconds: 60000
			});
			console.log(`stills: ${output}`);
		}
	}
} finally {
	rmSync(serveUrl, { recursive: true, force: true });
}
