// tools/test/svelte-site/support/video-script-world.cjs

/**
 * ==============================================================================
 * MODULE: Video Render Script World
 * DESCRIPTION:
 * The recorded file system, renderer and process a video script runs against.
 * ==============================================================================
 */

'use strict';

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
const CHECK = `${VIDEO}/src/node/scripts/check-flicker.mjs`;
const CLEAN = ['rm', '/tmp/bundle', { recursive: true, force: true }];
const gl = { gl: 'angle', darkMode: true };

/** The manifest of a Remotion compositor package. */
const pkg = (platform, suffix) => `@remotion/compositor-${platform}-x64${suffix}/package.json`;

module.exports = {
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
};
