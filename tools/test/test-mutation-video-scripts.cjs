// tools/test/test-mutation-video-scripts.cjs

/**
 * ==============================================================================
 * MODULE: Video Render Script Tests
 * DESCRIPTION:
 * The flicker check, the film, GIF, poster and still renders, the repository
 * path lookup and the keyviz aliases of apps/video, over a recorded file
 * system, renderer and ffmpeg. Nothing is rendered or written.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { fileURLToPath, pathToFileURL } = require('node:url');
const h = require('./support/video-harness.cjs');

const VIDEO = '/r/video';
const abs = (...parts) => `/r/${parts.join('/')}`;
const SCRIPTS = 'scripts';

/** What a script does to the outside world, in order. */
function world({
	argv = [],
	platform = 'linux',
	arch = 'x64',
	installed = ['-gnu', ''],
	files
} = {}) {
	const log = [];
	const out = [];
	const errors = [];
	class Exit extends Error {}
	const process = {
		argv: ['node', 'script', ...argv],
		platform,
		arch,
		execPath: '/bin/node',
		exit: (code) => {
			log.push(['exit', code]);
			throw new Exit();
		}
	};
	const console = { log: (m) => out.push(m), error: (m) => errors.push(m) };
	const fs = {
		existsSync: (file) => (files ? files(file) : true),
		mkdirSync: (dir, o) => log.push(['mkdir', dir, o.recursive]),
		renameSync: (a, b) => log.push(['rename', a, b]),
		rmSync: (file, o) => log.push(['rm', file, o])
	};
	const nodeModule = {
		createRequire: () => ({
			resolve: (name) => {
				log.push(['resolve', name]);
				const suffix = name.replace(/^.*compositor-[a-z0-9]+-[a-z0-9]+/, '').split('/')[0];
				if (!installed.includes(suffix)) throw new Error('not installed');
				return `/nm/comp${suffix}/package.json`;
			}
		})
	};
	return { log, out, errors, process, console, fs, nodeModule, Exit };
}

/** The bundler and renderer, recording their options. */
function remotionRender(w, { fail = false, duration = 100 } = {}) {
	return {
		'@remotion/bundler': {
			bundle: async (options) => (w.log.push(['bundle', options]), '/tmp/bundle')
		},
		'@remotion/renderer': {
			selectComposition: async (options) => {
				w.log.push(['select', options]);
				return { id: options.id, width: 1920, durationInFrames: duration };
			},
			renderMedia: async (options) => {
				w.log.push(['media', options]);
				if (fail) throw new Error('render failed');
			},
			renderStill: async (options) => {
				w.log.push(['still', options]);
				if (fail) throw new Error('render failed');
			}
		}
	};
}

const webpack = () => 'webpack';
const common = {
	'./repo-paths.mjs': { repoPaths: { abs, manifest: 'PATHS' }, products: { manifest: 'PRODUCTS' } },
	'./keyviz-webpack.mjs': { keyvizWebpack: webpack }
};
const bundled = [
	'bundle',
	{
		entryPoint: `${VIDEO}/src/common/index.ts`,
		publicDir: `${VIDEO}/public`,
		webpackOverride: webpack
	}
];
const CHECK = `${VIDEO}/src/common/scripts/check-flicker.mjs`;
const CLEAN = ['rm', '/tmp/bundle', { recursive: true, force: true }];
const gl = { gl: 'angle' };

// =====================================
// ======= check-flicker.mjs ===========
// =====================================

const SIZE = 240 * 135;
/** A frame at a grey level, with `changed` of its pixels one level brighter. */
const frame = (level, changed = 0) => Buffer.alloc(SIZE, level).fill(level + 1, 0, changed);

/** Runs the check over videos given as lists of frames. */
function check(videos, options = {}) {
	const w = world({ argv: Object.keys(videos), ...options });
	const stubs = {
		'node:module': w.nodeModule,
		'node:fs': w.fs,
		'node:child_process': {
			execFileSync: (bin, args, o) => {
				w.log.push(['exec', bin, args, o]);
				return videos[args[3]];
			}
		}
	};
	try {
		h.load(`${SCRIPTS}/check-flicker.mjs`, {
			stubs,
			globals: { process: w.process, console: w.console }
		});
	} catch (error) {
		if (!(error instanceof w.Exit)) throw error;
	}
	return w;
}
const video = (...frames) => Buffer.concat(frames);
const A = frame(10);
const B = frame(200);
const C = frame(100);

const clean = check({ 'ok.mp4': video(A, A, B, B, B, B, B, A) });
assert.deepEqual(clean.out, ['check-flicker: ok.mp4 OK']);
assert.deepEqual(clean.errors, []);
assert.ok(!clean.log.some(([what]) => what === 'exit'));
assert.deepEqual(clean.log.find(([what]) => what === 'exec').slice(1), [
	'/nm/comp-gnu/ffmpeg',
	[
		'-loglevel',
		'error',
		'-i',
		'ok.mp4',
		'-vf',
		'scale=240:135',
		'-pix_fmt',
		'gray',
		'-c:v',
		'rawvideo',
		'-f',
		'image2pipe',
		'-'
	],
	{ maxBuffer: 1024 * 1024 * 1024 }
]);

/** The number of flickering frames reported for one video. */
const count = (...frames) => {
	const w = check({ v: video(...frames) });
	if (w.out.length) return 0;
	assert.deepEqual(w.log.at(-1), ['exit', 1]);
	return Number(w.errors[0].match(/flickers at (\d+) frame/)[1]);
};
assert.equal(count(A, B, A), 1);
assert.equal(count(A, B, B, B, A), 1, 'three frames away');
assert.equal(count(A, B, B, B, B, A), 0, 'four frames is a scene');
assert.equal(count(A, B, C), 0);
assert.equal(count(A, B), 0);
assert.equal(count(A), 0);
// A step of exactly 0.25 is a change; a smaller one is not.
assert.equal(count(A, frame(10, 8100), A), 1);
assert.equal(count(A, frame(10, 8099), A), 0);
// Back within less than 0.03 counts as the same picture.
assert.equal(count(A, B, frame(10, 971)), 1);
assert.equal(count(A, B, frame(10, 972)), 0);
// A trailing partial frame is dropped.
assert.equal(count(A, B, A.subarray(0, SIZE - 1)), 0);

/** A video flickering once at each listed frame. */
const spikes = (length, ...at) =>
	video(...Array.from({ length }, (_, i) => (at.includes(i) ? B : A)));
const two = check({ 'a.mp4': spikes(100, 15, 45, 76), 'b.mp4': spikes(3), 'c.mp4': spikes(9, 3) });
assert.deepEqual(two.errors, [
	'check-flicker: a.mp4 flickers at 3 frame(s), in 0.5-1.5 s, 2.5-2.5 s',
	'check-flicker: c.mp4 flickers at 1 frame(s), in 0.1-0.1 s'
]);
assert.deepEqual(two.out, ['check-flicker: b.mp4 OK']);
assert.deepEqual(two.log.at(-1), ['exit', 1]);
assert.throws(() => check({}), {
	message: 'Usage: node src/common/scripts/check-flicker.mjs <video.mp4> [...]'
});

/** The ffmpeg chosen on a system, and the packages looked for. */
function ffmpeg(options) {
	const w = check({ v: A }, options);
	return [
		w.log.find(([what]) => what === 'exec')[1],
		w.log.filter(([what]) => what === 'resolve').map(([, name]) => name)
	];
}
const pkg = (platform, suffix) => `@remotion/compositor-${platform}-x64${suffix}/package.json`;
assert.deepEqual(ffmpeg({ installed: ['-musl'] }), [
	'/nm/comp-musl/ffmpeg',
	[pkg('linux', '-gnu'), pkg('linux', '-musl')]
]);
assert.deepEqual(ffmpeg({ platform: 'win32', installed: ['-msvc'] }), [
	'/nm/comp-msvc/ffmpeg.exe',
	[pkg('win32', '-msvc')]
]);
assert.deepEqual(ffmpeg({ platform: 'darwin' }), ['/nm/comp/ffmpeg', [pkg('darwin', '')]]);
// A package without its binary is passed over.
assert.equal(
	ffmpeg({ installed: ['-gnu', '-musl'], files: (f) => !f.includes('comp-gnu') })[0],
	'/nm/comp-musl/ffmpeg'
);
assert.throws(() => ffmpeg({ platform: 'aix' }), { message: 'No Remotion compositor for aix' });
for (const options of [{ installed: [] }, { files: () => false }])
	assert.throws(() => ffmpeg(options), {
		message: 'Remotion compositor ffmpeg not found; run npm install in video/'
	});

// ==============================
// ======= render.mjs ===========
// ==============================

async function renderFilm(argv, { fail = false, flicker = false } = {}) {
	const w = world({ argv });
	const releaseUrl = pathToFileURL(abs('site.lib', 'releaseMedia.js')).href;
	const stubs = {
		...common,
		...remotionRender(w, { fail }),
		'node:fs': w.fs,
		'node:child_process': {
			execFileSync: (bin, args, o) => {
				w.log.push(['exec', bin, args, o]);
				if (flicker) throw new Error('flicker');
			}
		},
		[releaseUrl]: {
			releaseAsset: (...args) => (
				assert.deepEqual(args, ['PATHS', 'PRODUCTS', 'promo_film']),
				'F.mp4.mp4'
			)
		}
	};
	const run = h.load(`${SCRIPTS}/render.mjs`, {
		stubs,
		script: true,
		globals: { process: w.process, console: w.console }
	});
	return { w, run };
}

async function renders() {
	const { w, run } = await renderFilm([]);
	await run;
	const draft = `${VIDEO}/out/F.mp4.draft.mp4`;
	const film = `${VIDEO}/out/F.mp4.mp4`;
	assert.deepEqual(w.log, [
		['mkdir', `${VIDEO}/out`, true],
		['rm', film, { force: true }],
		bundled,
		['select', { serveUrl: '/tmp/bundle', id: 'Promo', chromiumOptions: gl }],
		[
			'media',
			{
				serveUrl: '/tmp/bundle',
				composition: { id: 'Promo', width: 1920, durationInFrames: 100 },
				codec: 'h264',
				outputLocation: draft,
				imageFormat: 'jpeg',
				jpegQuality: 92,
				chromiumOptions: gl,
				timeoutInMilliseconds: 60000
			}
		],
		CLEAN,
		['exec', '/bin/node', [CHECK, draft], { stdio: 'inherit' }],
		['rename', draft, film]
	]);
	assert.deepEqual(w.out, [`render: ${film}`]);

	const elsewhere = await renderFilm(['--out', 'there']);
	await elsewhere.run;
	assert.equal(elsewhere.w.log[0][1], path.resolve('there'));

	for (const argv of [['--out'], ['--out', '--x']]) {
		const bad = await renderFilm(argv);
		await assert.rejects(bad.run, { message: '--out needs a folder' });
		assert.deepEqual(bad.w.log, []);
	}
	const failed = await renderFilm([], { fail: true });
	await assert.rejects(failed.run, { message: 'render failed' });
	assert.deepEqual(failed.w.log.at(-1), CLEAN);
	const flickering = await renderFilm([], { flicker: true });
	await assert.rejects(flickering.run, { message: 'flicker' });
	assert.ok(!flickering.w.log.some(([what]) => what === 'rename'));
}

// ===================================
// ======= render-gifs.mjs ===========
// ===================================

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
	const media = `${abs('site_media', 'ergopti_plus')}`;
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

// ======================================
// ======= poster.mjs and stills.mjs ====
// ======================================

async function stillScript(name, argv, { fail = false, duration } = {}) {
	const w = world({ argv });
	const stubs = {
		...common,
		...remotionRender(w, { fail, duration }),
		'node:fs': w.fs,
		'../../../catalog/common/timeline.json': {
			__esModule: true,
			default: { scenes: [{ id: 'one' }, { id: 'two' }] }
		}
	};
	const run = h.load(`${SCRIPTS}/${name}.mjs`, {
		stubs,
		script: true,
		globals: { process: w.process, console: w.console }
	});
	return { w, run };
}

async function stills() {
	const poster = await stillScript('poster', []);
	await poster.run;
	const output = abs('site_media', 'film', 'poster.jpg');
	const composition = { id: 'Promo', width: 1920, durationInFrames: 100 };
	assert.deepEqual(poster.w.log, [
		['mkdir', abs('site_media', 'film'), true],
		bundled,
		['select', { serveUrl: '/tmp/bundle', id: 'Promo', chromiumOptions: gl }],
		[
			'still',
			{
				serveUrl: '/tmp/bundle',
				composition,
				frame: 125,
				output,
				imageFormat: 'jpeg',
				jpegQuality: 85,
				chromiumOptions: gl,
				timeoutInMilliseconds: 60000
			}
		],
		CLEAN
	]);
	assert.deepEqual(poster.w.out, [`poster: ${output}`]);
	const failed = await stillScript('poster', [], { fail: true });
	await assert.rejects(failed.run, { message: 'render failed' });
	assert.deepEqual(failed.w.log.at(-1), CLEAN);
	assert.deepEqual(failed.w.out, []);

	const shots = await stillScript('stills', [], { duration: 210 });
	await shots.run;
	const dir = `${VIDEO}/out/stills`;
	assert.deepEqual(shots.w.log.slice(0, 2), [['mkdir', dir, true], bundled]);
	assert.deepEqual(shots.w.log[2], [
		'select',
		{ serveUrl: '/tmp/bundle', id: 'Scene-one', chromiumOptions: gl }
	]);
	assert.deepEqual(shots.w.log[3], [
		'still',
		{
			serveUrl: '/tmp/bundle',
			composition: { id: 'Scene-one', width: 1920, durationInFrames: 210 },
			frame: 63,
			output: `${dir}/one-063.jpeg`,
			imageFormat: 'jpeg',
			scale: 0.5,
			chromiumOptions: gl,
			timeoutInMilliseconds: 60000
		}
	]);
	const names = ['one-063', 'one-126', 'one-200', 'two-063', 'two-126', 'two-200'];
	assert.deepEqual(
		shots.w.out,
		names.map((n) => `stills: ${dir}/${n}.jpeg`)
	);
	assert.deepEqual(shots.w.log.at(-1), CLEAN);
	const chosen = await stillScript('stills', ['two', '--at=0,0.5,1']);
	await chosen.run;
	assert.deepEqual(
		chosen.w.log.filter(([what]) => what === 'still').map(([, o]) => o.frame),
		[0, 50, 99]
	);
	assert.deepEqual(
		chosen.w.out,
		['two-000', 'two-050', 'two-099'].map((n) => `stills: ${dir}/${n}.jpeg`)
	);
	const broken = await stillScript('stills', [], { fail: true });
	await assert.rejects(broken.run, { message: 'render failed' });
	assert.deepEqual(broken.w.log.at(-1), CLEAN);
}

// ====================================================
// ======= repo-paths.mjs and keyviz-webpack.mjs ======
// ====================================================

const scriptFile = path.join(h.ROOT, 'apps/video/src/common/scripts/repo-paths.mjs');
const levels = [];
for (let dir = path.dirname(scriptFile); ; dir = path.dirname(dir)) {
	levels.push(dir);
	if (dir === path.dirname(dir)) break;
}
/** repo-paths.mjs where the manifest sits in `root` only. */
function repoPathsAt(root) {
	const asked = [];
	return {
		asked,
		load: () =>
			h.load(`${SCRIPTS}/repo-paths.mjs`, {
				stubs: {
					'node:fs': {
						existsSync: (f) => (asked.push(f), f === path.join(root ?? '?', 'manifest/paths.json'))
					},
					'node:module': {
						createRequire: (from) => (id) => `${from} ${id}`
					}
				}
			})
	};
}
for (const level of [0, 3, levels.length - 1]) {
	const found = repoPathsAt(levels[level]);
	const module = found.load();
	const anchor = path.join(levels[level], 'package.json');
	assert.equal(module.repoPaths, `${anchor} #paths`);
	assert.equal(module.products, `${anchor} #products`);
	assert.equal(found.asked.length, level + 1);
}
assert.throws(repoPathsAt(null).load, {
	message: `No manifest/paths.json above ${scriptFile}.`
});
assert.equal(fileURLToPath(pathToFileURL(scriptFile)), scriptFile);

const manifest = {
	name: '@x/kv',
	exports: { '.': './src/index.js', './keyviz.css': './k.css' }
};
const { keyvizWebpack } = h.load(`${SCRIPTS}/keyviz-webpack.mjs`, {
	stubs: {
		'node:fs': {
			readFileSync: (file, encoding) => {
				assert.deepEqual([file, encoding], ['/r/keyviz/package.json', 'utf8']);
				return JSON.stringify(manifest);
			}
		},
		'./repo-paths.mjs': { repoPaths: { abs } }
	}
});
const aliases = { '@x/kv$': '/r/keyviz/src/index.js', '@x/kv/keyviz.css$': '/r/keyviz/k.css' };
assert.deepEqual(keyvizWebpack({ mode: 'm' }), { mode: 'm', resolve: { alias: aliases } });
assert.deepEqual(keyvizWebpack({ resolve: { extensions: [1], alias: { a: 'b' } } }), {
	resolve: { extensions: [1], alias: { a: 'b', ...aliases } }
});
assert.deepEqual(keyvizWebpack({ resolve: {} }), { resolve: { alias: aliases } });

let done = false;
process.on('exit', () => {
	if (!done) process.exitCode = 1;
});
renders()
	.then(gifs)
	.then(stills)
	.then(
		() => {
			done = true;
			console.log('video render scripts: OK');
		},
		(error) => {
			console.error(error);
			process.exit(1);
		}
	);
