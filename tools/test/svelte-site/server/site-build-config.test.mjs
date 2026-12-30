// tools/test/svelte-site/server/site-build-config.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Build Settings Test
 * DESCRIPTION:
 * What the root's Vite configuration asks SvelteKit: the folders of the site,
 * the base path of a deployment, and which pages the build may leave out.
 *
 * ROOT CAUSE ENCODED:
 * SvelteKit stops a build that prerendered no page of a route. The one exception
 * is the legal pages before they are approved: a wider one would publish a site
 * without a section and stay green.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { registerHooks } from 'node:module';
import path from 'node:path';
import test, { after } from 'node:test';
import { pathToFileURL } from 'node:url';
import repoPaths from '#paths';

const CONFIG = pathToFileURL(path.join(repoPaths.REPO_ROOT, 'vite.config.js')).href;
const LEGAL = '/(site)/[[lang=language]]/legal/[page]';
let facts = {};

/** What each module of the build answers here: its own arguments. */
const STAND_INS = {
	'@sveltejs/kit/vite': 'export const sveltekit = (options) => ({ name: "kit", options });',
	'@sveltejs/enhanced-img': 'export const enhancedImages = () => ({ name: "images" });',
	'@sveltejs/adapter-static': 'export default (options) => ({ adapter: "static", options });',
	'node:fs': 'export const readFileSync = (file) => globalThis.__readFacts(file);'
};
const asModule = (text) => `data:text/javascript,${encodeURIComponent(text)}`;
const hooks = registerHooks({
	resolve(specifier, context, next) {
		if (context.parentURL?.startsWith(CONFIG) && Object.hasOwn(STAND_INS, specifier))
			return { url: asModule(STAND_INS[specifier]), shortCircuit: true };
		return next(specifier, context);
	}
});
globalThis.__readFacts = (file) => {
	assert.ok(fs.existsSync(file), 'the facts the configuration reads are in the site');
	return JSON.stringify(facts);
};
after(() => {
	hooks.deregister();
	delete globalThis.__readFacts;
});

let runs = 0;
/** The configuration, read again with these facts and this base path. */
async function configuration({ reviewed, base }) {
	facts = { reviewed };
	const kept = process.env.BASE_PATH;
	if (base === undefined) delete process.env.BASE_PATH;
	else process.env.BASE_PATH = base;
	try {
		const { default: config } = await import(`${CONFIG}?run=${++runs}`);
		return { config, kit: config.plugins.find(({ name }) => name === 'kit').options };
	} finally {
		if (kept === undefined) delete process.env.BASE_PATH;
		else process.env.BASE_PATH = kept;
	}
}

test('a build may leave out the legal pages only, and only before they are approved', async () => {
	const unseen = (kit, routes) => () =>
		kit.prerender.handleUnseenRoutes({ routes, message: 'no page of a route' });
	const { kit: before } = await configuration({ reviewed: false });
	assert.doesNotThrow(unseen(before, [LEGAL]));
	assert.throws(unseen(before, [LEGAL, '/other']), /no page of a route/);
	assert.throws(unseen(before, ['/other']), /no page of a route/);
	const { kit: approved } = await configuration({ reviewed: true });
	assert.throws(unseen(approved, [LEGAL]), /no page of a route/);
});

test('the route a build may leave out is one the site has', () => {
	const route = path.join(repoPaths.abs('site'), 'routes', ...LEGAL.split('/').filter(Boolean));
	assert.ok(fs.existsSync(route), route);
});

test('a deployment below a path says so, any other is at the root', async () => {
	assert.equal((await configuration({ base: '/dev' })).kit.paths.base, '/dev');
	assert.equal((await configuration({})).kit.paths.base, '');
});

test('the site is read from its folder, and its images are prepared before it', async () => {
	const { config, kit } = await configuration({});
	assert.ok(fs.existsSync(path.join(repoPaths.REPO_ROOT, kit.files.src, 'app.html')));
	assert.equal(kit.files.assets, repoPaths.manifest.public_tree);
	assert.deepEqual(
		config.plugins.map(({ name }) => name),
		['images', 'kit']
	);
	assert.deepEqual(kit.adapter, { adapter: 'static', options: { precompress: true } });
});
