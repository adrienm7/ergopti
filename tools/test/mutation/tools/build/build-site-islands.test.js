// tools/test/mutation/tools/build/build-site-islands.test.js

/**
 * ==============================================================================
 * MODULE: Site Islands Build Tests
 * DESCRIPTION:
 * The aliases the islands import by and the exact configuration each island is
 * bundled with, against a fake bundler.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { fakeConsole, fakeProcess, load } = require('./lib/load-source.cjs');
const { fakeRepoPaths } = require('./lib/fake-tree.cjs');

const NAME = 'build-site-islands.cjs';
const ALIASES = {
	'@ergopti/hotstrings-web': '/repo/hotstrings_web/src/web/index.ts',
	'#layouts-registry': '/repo/layouts.registry',
	'#hotstrings-catalogue': '/repo/hotstrings/_generated/web/catalogue'
};

/** The configuration one island is built with. */
const config = (name) => ({
	configFile: false,
	root: '/repo',
	base: './',
	publicDir: false,
	logLevel: 'warn',
	resolve: { alias: ALIASES },
	plugins: [{ svelte: { configFile: false } }],
	build: {
		outDir: `/repo/build/js/${name}`,
		emptyOutDir: true,
		copyPublicDir: false,
		modulePreload: false,
		rollupOptions: {
			input: `/repo/site/lib/islands/${name}/index.js`,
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

/**
 * Runs the script with a fake bundler and waits for it to settle.
 * @param {{main?: boolean, failure?: Error}} options
 */
async function islands({ main = false, failure } = {}) {
	const built = [];
	const imports = [];
	const console = fakeConsole();
	const process = fakeProcess();
	const bundler = {
		vite: {
			build: async (given) => {
				// A build that starts before the previous one ended would show here.
				built.push(['start', given]);
				await new Promise(setImmediate);
				if (failure) throw failure;
				built.push(['end']);
			}
		},
		'@sveltejs/vite-plugin-svelte': { svelte: (options) => ({ svelte: options }) }
	};
	const modules = { '../lib/repo-paths.cjs': fakeRepoPaths };
	for (const [id, fake] of Object.entries(bundler))
		Object.defineProperty(modules, id, { get: () => imports.push(id) && fake });
	const loaded = load(NAME, {
		main,
		console,
		process,
		modules
	});
	for (let i = 0; i < 20; i++) await new Promise(setImmediate);
	return { api: loaded.exports, built, imports, console, process };
}

test('the islands import their data and outside packages by three names', async () => {
	const { api, built, imports } = await islands();
	assert.deepEqual(api.aliases(), ALIASES);
	assert.deepEqual(built, []);
	assert.deepEqual(imports, []);
});

test('the command line bundles each island in turn', async () => {
	const { built, imports, console, process } = await islands({ main: true });
	assert.deepEqual(imports, ['vite', '@sveltejs/vite-plugin-svelte']);
	assert.deepEqual(built, [
		['start', config('playground')],
		['end'],
		['start', config('keyviz')],
		['end'],
		['start', config('dashboards')],
		['end'],
		['start', config('lab')],
		['end']
	]);
	assert.deepEqual(console.errors, []);
	assert.equal(process.exitCode, undefined);
});

test('a failed bundle stops the build and sets the exit code', async () => {
	const failure = new Error('broken');
	const { built, console, process } = await islands({ main: true, failure });
	assert.equal(built.length, 1);
	assert.deepEqual(console.errors, [failure]);
	assert.equal(process.exitCode, 1);
});
