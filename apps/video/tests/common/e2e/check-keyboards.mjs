// apps/video/tests/common/e2e/check-keyboards.mjs
//
// Fails when a scene of the film shows a keyboard @ergopti/keyviz did not draw:
// the same reading and judgement as the app's and the site's browser check
// (keyboard-sighting.cjs), on frames spread over every scene, the
// driver windows a scene embeds included. Usage:
//   node tests/common/e2e/check-keyboards.mjs [scene-id ...]
//
// A small script joins the bundle: it holds each frame (delayRender) until the
// scene stops changing, logs what the page shows and lets the frame go. The
// NavLayer scene draws a keyviz board, so a run that sees none read nothing.

import { bundle } from '@remotion/bundler';
import { renderStill, selectComposition } from '@remotion/renderer';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { availableParallelism, tmpdir } from 'node:os';
import { join } from 'node:path';
import { repoPaths } from '../../../src/node/scripts/repo-paths.mjs';
import { CHROMIUM_OPTIONS } from '../../../src/node/scripts/chromium-options.mjs';
import { keyvizWebpack } from '../../../src/node/scripts/keyviz-webpack.mjs';
import timeline from '../../../catalog/common/timeline.json' with { type: 'json' };

const require = createRequire(import.meta.url);
const { keyNames, pageScript, strangers } = require(
	repoPaths.abs('tools.test', 'lib', 'keyboard-sighting.cjs')
);

const VIDEO_ROOT = repoPaths.abs('video');
const FRACTIONS = [0.3, 0.6, 0.95];
const MARK = 'KEYBOARD-SIGHTING ';
const TIMEOUT_MS = 60000;
// The scene is read once its markup has not changed for this long.
const QUIET_MS = 500;

/** The script that joins the bundle: it reads the scene and the frames in it. */
function readerSource() {
	return `import { continueRender, delayRender } from 'remotion';
const read = ${JSON.stringify(pageScript())};
const handle = delayRender('Reading the keyboards shown');
let markup = '';
let since = performance.now();
const timer = setInterval(() => {
	const now = document.body.innerHTML;
	if (now !== markup) {
		markup = now;
		since = performance.now();
	}
	if (performance.now() - since < ${QUIET_MS}) return;
	clearInterval(timer);
	const windows = [window, ...[...document.querySelectorAll('iframe')].map((frame) => frame.contentWindow)];
	for (const shown of windows) console.log(${JSON.stringify(MARK)} + JSON.stringify(shown.eval(read)));
	continueRender(handle);
}, 50);
`;
}

const scratch = mkdtempSync(join(tmpdir(), 'ergopti-video-keyboards-'));
const reader = join(scratch, 'reader.js');
writeFileSync(reader, readerSource());

const only = process.argv.slice(2);
const scenes = timeline.scenes.map((scene) => scene.id);
const unknown = only.filter((id) => !scenes.includes(id));
if (unknown.length) throw new Error(`Unknown scene: ${unknown.join(', ')}`);

const serveUrl = await bundle({
	entryPoint: join(VIDEO_ROOT, 'src/common/index.ts'),
	publicDir: join(VIDEO_ROOT, 'public'),
	webpackOverride: (config) => {
		const own = keyvizWebpack(config);
		return {
			...own,
			entry: [...[own.entry].flat(), reader],
			resolve: {
				...own.resolve,
				modules: [...(own.resolve?.modules ?? ['node_modules']), join(VIDEO_ROOT, 'node_modules')]
			}
		};
	}
});

const names = keyNames();
const problems = [];
let boards = 0;
let frames = 0;
const queue = (only.length ? only : scenes).flatMap((id) =>
	FRACTIONS.map((fraction) => ({ id, fraction }))
);
const options = {
	logLevel: 'error',
	serveUrl,
	chromiumOptions: CHROMIUM_OPTIONS,
	browserExecutable: process.env.CHROMIUM_EXECUTABLE ?? null,
	timeoutInMilliseconds: TIMEOUT_MS
};

/** Renders one frame and judges what it logged. */
async function check({ id, fraction }) {
	const composition = await selectComposition({ ...options, id: `Scene-${id}` });
	const frame = Math.round(fraction * (composition.durationInFrames - 1));
	const pages = [];
	await renderStill({
		...options,
		composition,
		frame,
		output: null,
		imageFormat: 'jpeg',
		scale: 0.25,
		onBrowserLog: ({ text }) => {
			if (text.startsWith(MARK)) pages.push(JSON.parse(text.slice(MARK.length)));
		}
	});
	if (pages.length === 0) problems.push(`${id}, frame ${frame}: could not be read`);
	for (const page of pages) {
		boards += page.keyviz;
		for (const { where, shows } of strangers(page, names))
			problems.push(
				`${id}, frame ${frame}: ${where} shows a keyboard keyviz did not draw (${shows})`
			);
	}
	frames++;
}

try {
	const worker = async () => {
		while (queue.length) {
			const job = queue.shift();
			// A scene that no longer renders is a problem of its own; the others are still read.
			await check(job).catch((error) =>
				problems.push(`${job.id} at ${job.fraction}: does not render: ${error.message}`)
			);
		}
	};
	await Promise.all(Array.from({ length: availableParallelism() }, worker));
} finally {
	// The bundle is a copy of the project in the temp folder; never leave it behind.
	rmSync(serveUrl, { recursive: true, force: true });
	rmSync(scratch, { recursive: true, force: true });
}
if (!only.length && boards === 0)
	problems.push('no keyviz board was seen: the scenes did not draw');
for (const problem of problems) console.error(`  - ${problem}`);
if (problems.length) throw new Error(`${problems.length} keyboard problem(s) in the film`);
console.log(`[OK] ${frames} frames show no keyboard but keyviz's; ${boards} keyviz drawings seen.`);
