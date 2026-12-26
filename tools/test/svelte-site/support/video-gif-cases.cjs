// tools/test/svelte-site/support/video-gif-cases.cjs

/**
 * ==============================================================================
 * MODULE: Video GIF Render Cases
 * DESCRIPTION:
 * render-gifs.mjs: the steps of each GIF, its choices and its encoder.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./video-harness.cjs');
const { PUBLISHED_FOLDER } = require('./video-fixtures.cjs');
const {
	VIDEO,
	abs,
	SCRIPTS,
	world,
	remotionRender,
	common,
	bundled,
	CHECK,
	CLEAN,
	gl,
	pkg
} = require('./video-script-world.cjs');

// ===================================
// ======= render-gifs.mjs ===========
// ===================================

const media = abs('site_media', PUBLISHED_FOLDER);

const gifScenes = {
	scenes: [
		{ id: 'a', gif: true },
		{ id: 'b', gif: false },
		{ id: 'c', gif: true, gifFps: 8, gifColors: 96 }
	]
};

async function renderGifs(argv, { size = 1024 * 1024, fail = false, ...options } = {}) {
	const w = world({ argv, ...options });
	const stubs = {
		...common,
		...remotionRender(w, { fail }),
		'node:module': w.nodeModule,
		'node:fs': {
			...w.fs,
			readFileSync: (file, encoding) => {
				assert.deepEqual([file, encoding], [`${VIDEO}/catalog/common/timeline.json`, 'utf-8']);
				return JSON.stringify(gifScenes);
			},
			statSync: (file) => (w.log.push(['stat', file]), { size })
		},
		'node:child_process': {
			execFileSync: (bin, args, o) => void w.log.push(['exec', bin, args, o])
		}
	};
	const run = h.load(`${SCRIPTS}/render-gifs.mjs`, {
		stubs,
		script: true,
		globals: { process: w.process, console: w.console }
	});
	return { w, run };
}

async function gifs() {
	const work = `${VIDEO}/out/gif-work`;
	const { w, run } = await renderGifs([]);
	await run;
	/** The steps of one scene's GIF. */
	const steps = (id, fps, colors) => [
		['select', { serveUrl: '/tmp/bundle', id: `Scene-${id}`, chromiumOptions: gl }],
		[
			'media',
			{
				serveUrl: '/tmp/bundle',
				composition: { id: `Scene-${id}`, width: 1920, durationInFrames: 100 },
				codec: 'h264',
				outputLocation: `${work}/${id}.mp4`,
				scale: 800 / 1920,
				crf: 12,
				muted: true,
				chromiumOptions: gl,
				timeoutInMilliseconds: 60000
			}
		],
		['exec', '/bin/node', [CHECK, `${work}/${id}.mp4`], { stdio: 'inherit' }],
		[
			'exec',
			'/nm/comp-gnu/ffmpeg',
			[
				'-y',
				'-loglevel',
				'error',
				'-i',
				`${work}/${id}.mp4`,
				'-r',
				fps,
				'-filter_complex',
				`[0:v]split[a][b];[a]palettegen=max_colors=${colors}:stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle`,
				'-loop',
				'0',
				`${work}/${id}.gif`
			],
			undefined
		],
		['stat', `${work}/${id}.gif`],
		['rename', `${work}/${id}.gif`, `${media}/${id}.gif`]
	];
	assert.deepEqual(
		w.log.filter(([what]) => what !== 'resolve'),
		[
			['mkdir', media, true],
			['mkdir', work, true],
			bundled,
			...steps('a', '12', 192),
			...steps('c', '8', 96),
			['rm', work, { recursive: true, force: true }],
			CLEAN
		]
	);
	assert.deepEqual(w.out, [`gifs: ${media}/a.gif 1.00 MB`, `gifs: ${media}/c.gif 1.00 MB`]);
}

/** Chosen scenes, unknown names and the size budget. */
async function gifChoices() {
	const named = await renderGifs(['c']);
	await named.run;
	assert.deepEqual(named.w.out, [`gifs: ${media}/c.gif 1.00 MB`]);
	for (const argv of [['b'], ['a', 'zz']]) {
		const bad = await renderGifs(argv);
		await assert.rejects(bad.run, { message: `Unknown or non-GIF scene in: ${argv.join(', ')}` });
		assert.deepEqual(bad.w.log, []);
	}
	const limit = await renderGifs(['a'], { size: 3 * 1024 * 1024 });
	await limit.run;
	assert.deepEqual(limit.w.out, [`gifs: ${media}/a.gif 3.00 MB`]);
	const heavy = await renderGifs(['a'], { size: 3 * 1024 * 1024 + 1 });
	await assert.rejects(heavy.run, { message: 'a.gif is 3.00 MB, over the README budget' });
	assert.ok(!heavy.w.log.some(([what]) => what === 'rename'));
	assert.deepEqual(heavy.w.log.at(-1), CLEAN);
}

/** The ffmpeg each system encodes with. */
async function gifEncoders() {
	const mac = await renderGifs(['a'], { platform: 'darwin' });
	await mac.run;
	assert.ok(mac.w.log.some(([what, bin]) => what === 'exec' && bin === '/nm/comp/ffmpeg'));
	const windows = await renderGifs(['a'], { platform: 'win32', installed: ['-msvc'] });
	await windows.run;
	assert.ok(windows.w.log.some(([, bin]) => bin === '/nm/comp-msvc/ffmpeg.exe'));
	const musl = await renderGifs(['a'], { installed: ['-musl'] });
	await musl.run;
	assert.deepEqual(
		musl.w.log.filter(([what]) => what === 'resolve').map(([, name]) => name),
		[pkg('linux', '-gnu'), pkg('linux', '-musl')]
	);
	const partial = await renderGifs(['a'], {
		installed: ['-gnu', '-musl'],
		files: (f) => !f.includes('comp-gnu')
	});
	await partial.run;
	assert.ok(partial.w.log.some(([, bin]) => bin === '/nm/comp-musl/ffmpeg'));
	await assert.rejects((await renderGifs([], { platform: 'aix' })).run, {
		message: 'No Remotion compositor for aix'
	});
	await assert.rejects((await renderGifs([], { installed: [] })).run, {
		message: 'Remotion compositor ffmpeg not found; run npm install in video/'
	});
}

module.exports = async () => {
	await gifs();
	await gifChoices();
	await gifEncoders();
};
