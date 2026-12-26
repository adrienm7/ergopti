// tools/test/svelte-site/static/site-static-dashboards.test.mjs

/**
 * ==============================================================================
 * MODULE: Dashboards Starter Behaviour
 * DESCRIPTION:
 * A window of statistics is fetched when its button is pressed, the page says
 * how far it is, and a window that cannot open leaves the page as it was.
 * ==============================================================================
 */

import repoPaths from '../../../lib/repo-paths.cjs';
import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const WORDS = JSON.stringify({ loading: 'Loading', opened: 'Opened', failed: 'Failed' });
const HTML = `<div data-dashboards="js/windows.js" data-root="/base/" data-words='${WORDS}'>
	<p role="status"></p>
	<button type="button" value="typing" aria-pressed="false" hidden>Typing</button>
	<button type="button" value="apps" aria-pressed="false" hidden>Apps</button>
	<div style="height: 3000px"></div>
	<div data-window></div>
	<div style="height: 3000px"></div>
</div>`;

/** The module the button fetches: it keeps what it is asked and lets the test settle it. */
const WINDOWS = `export function open(place, options) {
	window.asked = options;
	return new Promise((resolve, reject) => {
		window.opens = () => {
			const frame = document.createElement('iframe');
			frame.title = options.name;
			place.replaceChildren(frame);
			resolve(frame);
		};
		window.refuses = () => {
			place.append(document.createElement('iframe'));
			reject(new Error('no window'));
		};
	});
}`;

const state = (view) =>
	view.page.evaluate(() => ({
		status: document.querySelector('[role=status]').textContent,
		buttons: [...document.querySelectorAll('button')].map((button) => [
			button.hidden,
			button.disabled,
			button.getAttribute('aria-pressed')
		]),
		frames: document.querySelectorAll('[data-window] iframe').length,
		focused: document.activeElement.tagName,
		scrolled: window.scrollY > 0
	}));

/** The starter's page, nothing of the dashboards fetched until a button is pressed. */
async function openStarter() {
	const view = await openSite().open({
		html: HTML,
		modules: [repoPaths.abs('site.assets', 'js', 'dashboards.js')],
		routes: { '/base/js/windows.js': { contentType: 'text/javascript', body: WINDOWS } },
		allowErrors: true
	});
	assert.deepEqual((await state(view)).buttons, [
		[false, false, 'false'],
		[false, false, 'false']
	]);
	assert.equal(view.requests.filter((request) => request.url.endsWith('windows.js')).length, 0);
	return view;
}

/** The window asked for is opened, takes the focus and is scrolled to. */
async function opensTheWindow(view) {
	await view.page.click('button[value=typing]');
	await view.page.waitForFunction(() => window.opens);
	assert.deepEqual(await state(view), {
		status: 'Loading',
		buttons: [
			[false, true, 'true'],
			[false, true, 'false']
		],
		frames: 0,
		focused: 'BODY',
		scrolled: false
	});
	const asked = await view.page.evaluate(() => window.asked);
	assert.deepEqual(asked, {
		name: 'typing',
		title: 'Typing',
		root: 'https://site.test/base/',
		language: 'en',
		animate: true
	});
	// The window takes the focus without a jump of its own: the page scrolls it once.
	await view.page.evaluate(() => {
		const focus = HTMLElement.prototype.focus;
		HTMLIFrameElement.prototype.focus = function (options) {
			window.focusOptions = options;
			focus.call(this, options);
		};
	});
	await view.page.evaluate(() => window.opens());
	await view.page.waitForFunction(() => document.querySelector('button').disabled === false);
	assert.deepEqual(await state(view), {
		status: 'Opened',
		buttons: [
			[false, false, 'true'],
			[false, false, 'false']
		],
		frames: 1,
		focused: 'IFRAME',
		scrolled: true
	});
	assert.deepEqual(await view.page.evaluate(() => window.focusOptions), { preventScroll: true });
	const offset = await view.page.evaluate(() => {
		const box = document.querySelector('iframe').getBoundingClientRect();
		return Math.abs(box.top + box.height / 2 - innerHeight / 2);
	});
	assert.ok(offset < 2, 'the window is brought to the middle of the screen');
}

/** A window that cannot open leaves the page as it was, and says so. */
async function refusesTheWindow(view) {
	await view.page.emulateMedia({ reducedMotion: 'reduce' });
	await view.page.evaluate(() => (window.refuses = undefined));
	await view.page.click('button[value=apps]');
	await view.page.waitForFunction(() => window.refuses);
	assert.equal((await view.page.evaluate(() => window.asked)).animate, false);
	await view.page.evaluate(() => window.refuses());
	await view.page.waitForFunction(() => document.querySelector('button').disabled === false);
	const failed = await state(view);
	assert.equal(failed.status, 'Failed');
	assert.equal(failed.frames, 0);
	assert.deepEqual(failed.buttons, [
		[false, false, 'false'],
		[false, false, 'false']
	]);
	assert.deepEqual(
		view.errors.map((error) => error.message),
		['no window'],
		'the failure is not hidden'
	);
}

await run('dashboards starter', async () => {
	const view = await openStarter();
	await opensTheWindow(view);
	await refusesTheWindow(view);
});
