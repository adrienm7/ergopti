// tools/test/svelte-site/lib/site-lib-live-islands.test.mjs

/**
 * ==============================================================================
 * MODULE: Live Parts of the Static Pages
 * DESCRIPTION:
 * The frame around a tool of the Lab, a window of the app's statistics and the
 * board's words, on a page written here: the few objects each script reaches.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const ORIGIN = 'https://site.test';

/** An element that keeps its listeners and hears events. */
function element(extra = {}) {
	const heard = {};
	return {
		...extra,
		heard,
		addEventListener: (name, listener, options) => (heard[name] = { listener, options }),
		fire: (name, event) => heard[name].listener(event)
	};
}

/** The page of one tool, and the script of its frame run on it. */
async function labPage(tool, { search = '', hash = '', theme } = {}) {
	const posted = [];
	const assigned = [];
	const replaced = [];
	const frame = element({
		dataset: { tool, src: '/tool/' },
		contentWindow: { postMessage: (...args) => posted.push(args) }
	});
	const themes = element();
	const bar = { dataset: { hrefs: '{"labCompare":"/c","lab":"/l","labOptimize":"/o"}' } };
	const found = { '.lab-tool': frame, '.themes': themes, '.lab-bar': bar };
	const window = element();
	Object.assign(globalThis, {
		document: {
			querySelector: (selector) => found[selector],
			documentElement: { lang: 'fr', dataset: { theme } }
		},
		location: {
			origin: ORIGIN,
			href: `${ORIGIN}/lab/x?a=1`,
			search,
			hash,
			assign: (to) => assigned.push(to)
		},
		history: { state: 'kept', replaceState: (...args) => replaced.push(args) },
		addEventListener: window.addEventListener
	});
	await openSite().import('lib/islands/lab/index.js');
	const themed = (value) => [{ type: 'ergopti-theme', theme: value }, ORIGIN];
	return { frame, themes, window, posted, assigned, replaced, themed };
}

/** The tool's address, by tool. */
async function checkAddresses() {
	const search = '?layout=bepo&corpus=c&other=1';
	const address = async (tool, options) => (await labPage(tool, options)).frame.src;
	assert.equal(await address('labCompare', { search }), '/tool/?lang=fr&corpus=c');
	assert.equal(
		await address('labTry', { search, hash: '#input-text' }),
		'/tool/?lang=fr&layout=bepo#input-text'
	);
	assert.equal(
		await address('trainer', { search, hash: '#input-text' }),
		'/tool/?lang=fr&layout=bepo'
	);
	assert.equal(await address('lab', { search }), '/tool/?lang=fr');
}

/** The theme follows the page's choice, the system's, and another tab's. */
async function checkThemes() {
	const system = await labPage('lab');
	system.frame.fire('load');
	assert.deepEqual(system.posted, [system.themed('system')]);
	const dark = await labPage('lab', { theme: 'dark' });
	dark.frame.fire('load');
	dark.themes.fire('change', { target: { value: 'light' } });
	dark.window.fire('storage', { key: 'ergopti.studio.theme', newValue: 'dark' });
	dark.window.fire('storage', { key: 'ergopti.studio.theme', newValue: 'nonsense' });
	dark.window.fire('storage', { key: 'another', newValue: 'light' });
	assert.deepEqual(dark.posted, ['dark', 'light', 'dark', 'system'].map(dark.themed));
}

/** Only the site's own messages are heard. */
async function checkMessages() {
	const page = await labPage('lab');
	const say = (data, origin = ORIGIN) => page.window.fire('message', { origin, data });
	say({ type: 'ergopti-studio:open-comparer' }, 'https://else.test');
	say({ type: 'ergopti-studio:try-layout', layout: 'x' }, 'https://else.test');
	say(null);
	say({ type: 'unknown' });
	say({ type: 'ergopti-studio:try-layout', layout: 3 });
	say({ type: 'unknown', layout: 'x' });
	assert.deepEqual(page.assigned, []);
	assert.deepEqual(page.replaced, []);
	for (const type of ['open-comparer', 'open-editor', 'open-optimizer'])
		say({ type: `ergopti-studio:${type}` });
	assert.deepEqual(page.assigned, ['/c', '/l', '/o']);
	assert.deepEqual(page.replaced, []);
	say({ type: 'ergopti-studio:try-layout', layout: 'bepo' });
	const [[state, title, url]] = page.replaced;
	assert.equal(state, 'kept');
	assert.equal(title, '');
	assert.equal(url.href, `${ORIGIN}/lab/x?a=1&layout=bepo`);
}

/** A window of statistics: its frame, then its data once it has loaded. */
async function checkDashboard() {
	for (const [name, id] of [
		['typing', 'metrics_typing'],
		['apps', 'metrics_apps']
	]) {
		const hosted = [];
		let frame;
		globalThis.document = {
			createElement: (tag) => (frame = element({ tag, contentWindow: { window: name } }))
		};
		const site = openSite({
			stubs: {
				'../../js/driverWindowHost.js': {
					driverWindowSrc: (window, asset) => `${window}:${asset('a.json')}`,
					hostDriverWindow: async (win, window, options) =>
						void hosted.push([win, window, options.locale, options.animate, options.asset('b')])
				}
			}
		});
		const { open } = await site.import('lib/islands/dashboards/index.js');
		const shown = [];
		const target = { replaceChildren: (...children) => shown.push(...children) };
		const root = 'https://site.test/base/';
		const opened = open(target, { name, title: 'T', root, language: 'fr', animate: false });
		assert.equal(frame.tag, 'iframe');
		assert.equal(frame.title, 'T');
		assert.equal(frame.src, `${id}:${root}a.json`);
		assert.deepEqual(shown, [frame]);
		assert.deepEqual(frame.heard.load.options, { once: true });
		await new Promise((done) => setImmediate(done));
		assert.deepEqual(hosted, [], 'the window is filled only once loaded');
		frame.fire('load');
		assert.equal(await opened, frame);
		assert.deepEqual(hosted, [[{ window: name }, id, 'fr', false, `${root}b`]]);
	}
}

/** The board in the words of a page that is not in English. */
async function checkBoardWords() {
	const mounted = [];
	const site = openSite({
		stubs: {
			'@ergopti/keyviz': {
				platformGeometry: () => 'site',
				GEOMETRIES: { one: {} },
				getGeometry: (id) => id,
				parseKeylayout: () => 'model',
				mountKeyviz: (target, settings) => void mounted.push(settings)
			}
		}
	});
	const { start } = await site.import('lib/islands/keyviz/index.js');
	const target = { replaceChildren: () => {} };
	start(target, 'Name', { tap: 'Appui' });
	assert.equal(target.lang, undefined);
	assert.deepEqual(mounted[0].options, { name: 'Name', labels: { tap: 'Appui' } });
}

await run('live islands', async () => {
	await checkAddresses();
	await checkThemes();
	await checkMessages();
	await checkDashboard();
	await checkBoardWords();
});
