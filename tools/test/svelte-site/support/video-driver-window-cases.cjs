// tools/test/svelte-site/support/video-driver-window-cases.cjs

/**
 * ==============================================================================
 * MODULE: Video Live Driver Window Cases
 * DESCRIPTION:
 * The video component that hosts a driver window: theming, settling, per-frame
 * scripting and failures, over a content window with a manual clock.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('../../../lib/repo-paths.cjs');
const h = require('./video-harness.cjs');
const { load, chromeHeight } = require('./video-component-loader.cjs');

// ======= DriverWindow =======
const windowLog = [];
const hosted = { fail: null };
const driver = load('DriverWindow', {
	[h.specifier('components/DriverWindow.tsx', repoPaths.rel('site.lib', 'js/driverWindowHost.js'))]:
		{
			driverWindowSrc: (id, asset) => `${id}|${asset('x')}`,
			hostDriverWindow: async (win, id, options) => {
				if (hosted.fail) throw new Error(hosted.fail);
				windowLog.push(['host', id, options.locale, options.animate, options.asset('y')]);
			},
			settleDriverWindow: async (win, id) => windowLog.push(['settle', id])
		},
	remotion: {
		...h.remotion,
		delayRender: (label) => (windowLog.push(['delay', label]), label),
		continueRender: (handle) => windowLog.push(['continue', handle]),
		cancelRender: (error) => windowLog.push(['cancel', error.message])
	},
	'./OsWindow': { OsWindow: h.host('OsWindow'), chromeHeight }
});

/**
 * A content window with a manual clock: nothing happens until tick().
 */
function fakeWindow() {
	let now = 0;
	let timers = [];
	const observers = new Set();
	const media = (mediaText, cssRules = []) => ({ media: { mediaText }, cssRules });
	const inner = media('screen and (prefers-color-scheme: light)');
	const rules = [
		{ selectorText: 'a' },
		media('(prefers-color-scheme:dark)', [inner]),
		media('(prefers-color-scheme: light)'),
		media('print'),
		// A rule with only one of the two is not a media rule.
		{ cssRules: [media('(prefers-color-scheme: dark)')] },
		{ media: { mediaText: '(prefers-color-scheme: dark)' } },
		// The other spelling of each scheme: with a space and without.
		media('(prefers-color-scheme: dark)'),
		media('(prefers-color-scheme:light)')
	];
	const head = [];
	const queried = [];
	const win = {
		rules,
		inner,
		head,
		queried,
		frames: 0,
		Date: Date,
		Chart: { defaults: { animation: true } },
		matchMedia: (query) => (queried.push(query), query),
		document: {
			styleSheets: [{ cssRules: rules }],
			createElement: (tag) => ({ tag }),
			head: { appendChild: (node) => head.push(node) },
			documentElement: { style: {} },
			fonts: { ready: Promise.resolve() }
		},
		setTimeout: (fn, ms) => {
			const timer = { fn, due: now + ms };
			timers.push(timer);
			return timer;
		},
		clearTimeout: (timer) => (timers = timers.filter((t) => t !== timer)),
		requestAnimationFrame: (fn) => {
			win.frames++;
			queueMicrotask(fn);
		},
		observers,
		mutate: () => observers.forEach((o) => o.callback()),
		/** Advances the clock by ms, firing what falls due. */
		async tick(ms) {
			const end = now + ms;
			for (;;) {
				await settled();
				const next = timers.filter((t) => t.due <= end).sort((a, b) => a.due - b.due)[0];
				if (!next) break;
				timers = timers.filter((t) => t !== next);
				now = next.due;
				next.fn();
			}
			now = end;
			await settled();
		},
		pending: () => timers.length
	};
	return win;
}
const settled = () => new Promise((resolve) => setImmediate(resolve));

/** What the last observer was asked to watch. */
let observed;

/** A MutationObserver that fires when its window says it changed. */
class FakeObserver {
	constructor(callback) {
		this.callback = callback;
	}
	observe(target, options) {
		observed = [target, options];
		this.win.observers.add(this);
	}
	disconnect() {
		this.win.observers.delete(this);
	}
}

/** Mounts a window over a fake page and loads its frame. */
function loadWindow() {
	const win = fakeWindow();
	FakeObserver.prototype.win = win;
	const scripted = [];
	const readyWindows = [];
	const props = {
		id: 'editor',
		scale: 2,
		script: (w, f) => scripted.push([w, f]),
		onReady: (w) => readyWindows.push(w),
		overlay: 'OVER',
		style: { top: 7 }
	};
	const view = h.mount(driver.DriverWindow, props);
	let tree = view.at(3);
	assert.deepEqual(tree[0].props.style, { width: 800, height: 672, top: 7 });
	const os = h.one(tree, 'OsWindow').props;
	assert.deepEqual(
		[os.os, os.title, os.width, os.height, os.style.transform],
		['windows', 'editor', 400, 336, 'scale(2)']
	);
	assert.equal(h.text(tree), 'OVER');
	const frame = h.one(tree, 'IFrame').props;
	assert.equal(frame.src, 'editor|static:/x');
	assert.deepEqual([frame.style.width, frame.style.height], [400, 300]);
	assert.deepEqual(windowLog, [['delay', 'Driver window editor']]);
	view.flush();
	assert.deepEqual(scripted, [], 'nothing runs before the window is ready');

	frame.ref.current = { contentWindow: win };
	const early = h.mount(driver.DriverWindow, props);
	h.one(early.at(3), 'IFrame').props.ref.current = { contentWindow: win };
	early.flush();
	assert.deepEqual(scripted, [], 'a loaded frame that has no data yet is not scripted');
	windowLog.length = 1;
	frame.onLoad();
	return { win, view, frame, scripted, readyWindows };
}

function checkTheme({ win }) {
	// The window takes its dark theme before the host fills it.
	const [, dark, light, print, group, bare, spacedDark, tightLight] = win.rules;
	assert.deepEqual([spacedDark.media.mediaText, tightLight.media.mediaText], ['all', 'not all']);
	assert.equal(group.cssRules[0].media.mediaText, '(prefers-color-scheme: dark)');
	assert.equal(bare.media.mediaText, '(prefers-color-scheme: dark)');
	assert.deepEqual(
		[dark.media.mediaText, win.inner.media.mediaText, light.media.mediaText, print.media.mediaText],
		['all', 'not all', 'not all', 'print']
	);
	win.matchMedia('(prefers-color-scheme: dark)');
	win.matchMedia('(prefers-color-scheme: light)');
	win.matchMedia('(max-width: 3px)');
	assert.deepEqual(win.queried, ['all', 'not all', '(max-width: 3px)']);
	assert.equal(win.document.documentElement.style.colorScheme, 'dark');
	assert.deepEqual(win.head, [
		{
			tag: 'style',
			textContent: '*,*::before,*::after{transition:none!important;animation:none!important}'
		}
	]);
	assert.equal(win.Chart.defaults.animation, false);
	const noon = new win.Date();
	assert.deepEqual(
		[noon.getHours(), noon.getMinutes(), noon.getSeconds(), noon.getMilliseconds()],
		[12, 0, 0, 0]
	);
	assert.equal(noon.toDateString(), new Date().toDateString());
	assert.equal(win.Date.now(), noon.getTime());
	assert.equal(new win.Date(2001, 1, 3).getDate(), 3);
	assert.equal(new win.Date(5).getTime(), 5);
}

async function checkSettling({ win, readyWindows }, releases) {
	// Quiet for 800 ms, counted again from each change.
	await win.tick(799);
	assert.equal(win.observers.size, 1);
	assert.deepEqual(observed, [
		win.document,
		{ subtree: true, childList: true, attributes: true, characterData: true }
	]);
	win.mutate();
	await win.tick(799);
	assert.deepEqual(windowLog.slice(1), [['host', 'editor', 'en', false, 'static:/y']]);
	await win.tick(1);
	assert.deepEqual(windowLog.at(-1), ['settle', 'editor']);
	assert.deepEqual(readyWindows, []);
	assert.equal(win.frames, 0);
	await win.tick(800);
	assert.equal(win.frames, 4);
	assert.deepEqual(readyWindows, [win]);
	assert.equal(win.observers.size, 0);
	assert.equal(win.pending(), 0);
	assert.equal(releases.length, 1);
	assert.equal(releases[0][1], 50);
	releases[0][0]();
	assert.deepEqual(windowLog.at(-1), ['continue', 'Driver window editor']);
}

async function checkFrames({ win, view, scripted }) {
	// Ready: each frame runs the script, then holds the capture until quiet.
	windowLog.length = 0;
	view.at(3);
	view.flush();
	assert.deepEqual(scripted, [[win, 3]]);
	assert.deepEqual(windowLog, [['delay', 'Driver window editor frame 3']]);
	await win.tick(149);
	assert.equal(windowLog.length, 1);
	const painted = win.frames;
	await win.tick(1);
	assert.equal(win.frames - painted, 4, 'the scripted change is painted before the capture');
	assert.deepEqual(windowLog.at(-1), ['continue', 'Driver window editor frame 3']);
	view.at(3);
	view.flush();
	assert.equal(scripted.length, 1, 'the same frame is not scripted twice');
	view.at(4);
	view.flush();
	assert.deepEqual(scripted.at(-1), [win, 4]);
	// A window that never stops changing fails the render.
	for (let i = 0; i < 300; i++) {
		await win.tick(100);
		win.mutate();
	}
	await win.tick(0);
	assert.deepEqual(windowLog.at(-1), [
		'cancel',
		'Driver window editor at frame 4 kept changing for 30000 ms'
	]);
	assert.equal(win.observers.size, 0);
	assert.equal(win.pending(), 0);
}

async function checkNothingToScript({ view, frame }) {
	// Ready, but with its window gone or with nothing to script: no capture held.
	windowLog.length = 0;
	frame.ref.current = null;
	view.at(5);
	view.flush();
	assert.deepEqual(windowLog, []);
	const still = h.mount(driver.DriverWindow, { id: 'other' });
	const loading = h.one(still.at(0), 'IFrame').props;
	loading.ref.current = { contentWindow: fakeWindow() };
	loading.onLoad();
	await loading.ref.current.contentWindow.tick(2000);
	windowLog.length = 0;
	still.at(1);
	still.flush();
	assert.deepEqual(windowLog, []);
}

/** Mounts a window on a new page and starts its load. */
function startLoad(props, prepare = () => {}) {
	const win = fakeWindow();
	FakeObserver.prototype.win = win;
	prepare(win);
	const view = h.mount(driver.DriverWindow, props);
	const frame = h.one(view.at(0), 'IFrame').props;
	frame.ref.current = { contentWindow: win };
	return { win, view, frame };
}

/** Changes the page until the longest wait is over. */
async function neverQuiet(win) {
	for (let i = 0; i < 300; i++) {
		await win.tick(100);
		win.mutate();
	}
	await win.tick(0);
}

async function checkLoadOrder() {
	// The fonts settle before the window is watched; no onReady is needed.
	windowLog.length = 0;
	let fontsReady;
	const slow = startLoad({ id: 'other' }, (win) => {
		win.document.fonts.ready = new Promise((resolve) => (fontsReady = resolve));
	});
	slow.frame.onLoad();
	await slow.win.tick(2000);
	assert.ok(!windowLog.some(([what]) => what === 'settle'));
	assert.equal(slow.win.observers.size, 0);
	fontsReady();
	await slow.win.tick(2000);
	assert.ok(windowLog.some(([what]) => what === 'settle'));
	assert.ok(!windowLog.some(([what]) => what === 'cancel'));
}

async function checkRestlessLoad() {
	// Both waits of the load name the window when it never stops changing.
	for (const quietFirst of [0, 800]) {
		windowLog.length = 0;
		const restless = startLoad({ id: 'other' });
		restless.frame.onLoad();
		await restless.win.tick(quietFirst);
		assert.equal(
			windowLog.some(([what]) => what === 'settle'),
			quietFirst > 0
		);
		await neverQuiet(restless.win);
		assert.deepEqual(windowLog.at(-1), [
			'cancel',
			'Driver window other failed to populate: Driver window other kept changing for 30000 ms'
		]);
	}
}

async function checkNewCallback() {
	// A frame loaded after a new render reports to that render's onReady.
	const heard = [];
	const props = { id: 'other', onReady: () => heard.push('first') };
	const { win, view } = startLoad(props);
	props.onReady = () => heard.push('second');
	const frame = h.one(view.at(1), 'IFrame').props;
	frame.onLoad();
	await win.tick(2000);
	assert.deepEqual(heard, ['second']);
}

async function checkFailures() {
	// A host failure, and a frame with no window.
	windowLog.length = 0;
	hosted.fail = 'boom';
	const failing = h.mount(driver.DriverWindow, { id: 'other', os: 'macos', title: 'Named' });
	const failed = failing.at(0);
	assert.equal(h.one(failed, 'OsWindow').props.title, 'Named');
	assert.deepEqual(failed[0].props.style, { width: 10, height: 58 });
	h.one(failed, 'IFrame').props.ref.current = null;
	h.one(failed, 'IFrame').props.onLoad();
	assert.deepEqual(windowLog.at(-1), ['cancel', 'Driver window other has no content window']);
	const plain = fakeWindow();
	delete plain.Chart;
	h.one(failed, 'IFrame').props.ref.current = { contentWindow: plain };
	h.one(failed, 'IFrame').props.onLoad();
	await settled();
	assert.deepEqual(windowLog.at(-1), ['cancel', 'Driver window other failed to populate: boom']);
	hosted.fail = null;
	failing.flush();
}

async function driverWindow() {
	global.MutationObserver = FakeObserver;
	const realTimeout = global.setTimeout;
	const releases = [];
	global.setTimeout = (fn, ms) => releases.push([fn, ms]);
	try {
		const loaded = loadWindow();
		checkTheme(loaded);
		await checkSettling(loaded, releases);
		await checkFrames(loaded);
		await checkNothingToScript(loaded);
		await checkFailures();
		await checkLoadOrder();
		await checkRestlessLoad();
		await checkNewCallback();
	} finally {
		global.setTimeout = realTimeout;
		delete global.MutationObserver;
	}
}

module.exports = { driverWindow };
