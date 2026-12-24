// tools/test/test-mutation-video-components.cjs

/**
 * ==============================================================================
 * MODULE: Video Drawing Component Tests
 * DESCRIPTION:
 * The logic of apps/video's components: captions, keys, pointer, window chrome,
 * stage, keyboard model, sounds, tooltips and the live driver window.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./support/video-harness.cjs');
const { driverData, libraries, styles } = require('./support/video-fixtures.cjs');

const lib = libraries();
const common = { '../lib/data': lib.data, '../lib/motion': lib.motion, '../styles': styles };
const load = (name, stubs = {}) =>
	h.load(`components/${name}.tsx`, { stubs: { ...common, ...stubs } });

// ======= Caption =======
const { Caption } = load('Caption');
const full = h.render(Caption, 30, {
	title: 'One two three',
	chapter: 'Chap',
	icon: 'I',
	sub: 'Sub',
	delay: 4
});
const chip = h.styled(full, (s) => s.textTransform === 'uppercase')[0];
assert.equal(h.text(chip), 'IChap');
assert.equal(chip.children[0].type, 'span');
assert.equal(chip.props.style.opacity, h.ramp(30, 4, 18));
assert.equal(chip.props.style.transform, `translateY(${(1 - h.ramp(30, 4, 18)) * 16}px)`);
const words = h.styled(full, (s) => s.marginRight === '0.26em');
assert.deepEqual(words.map(h.text), ['One', 'two', 'three']);
words.forEach((w, i) => {
	const p = h.popped(30, 4 + 6 + i * 3);
	assert.equal(w.props.style.opacity, p);
	assert.equal(w.props.style.transform, `translateY(${(1 - p) * 28}px)`);
});
const sub = h.styled(full, (s) => s.maxWidth === 900)[0];
assert.equal(sub.props.style.opacity, h.ramp(30, 4 + 14 + 9, 20));
assert.equal(sub.props.style.transform, `translateY(${(1 - sub.props.style.opacity) * 18}px)`);
assert.equal(sub.props.style.fontSize, 64 * 0.42);
assert.equal(full[0].props.style.alignItems, 'flex-start');
assert.equal(full[0].props.style.textAlign, 'left');
const bare = h.render(Caption, 5, { title: 'T', align: 'center', size: 10 });
assert.equal(h.text(bare), 'T');
assert.equal(bare[0].children.length, 1);
assert.equal(bare[0].props.style.alignItems, 'center');
assert.equal(h.styled(bare, (s) => s.fontSize === 10).length, 1);
assert.equal(h.styled(bare, (s) => s.marginRight === '0.26em')[0].props.style.opacity, 0);
assert.equal(h.styled(h.render(Caption, 999, { title: 'T' }), (s) => s.opacity > 1).length, 0);
assert.equal(h.render(Caption, 9, { title: 'T', chapter: 'C' })[0].children[0].children.length, 1);

// ======= Keycap =======
const { Keycap, Pill } = load('Keycap');
const key = (props) => h.render(Keycap, 0, { label: 'K', ...props })[0];
const up = key();
assert.equal(h.text(up), 'K');
assert.deepEqual(
	[up.props.style.width, up.props.style.height, up.props.style.fontSize, up.props.style.transform],
	[120, 110, 30, 'translateY(0px)']
);
assert.match(
	up.props.style.boxShadow,
	/^0 10px 0 #121318, 0 18px 30px .* 0 0 0px .* 0%, transparent\)$/
);
assert.equal(up.props.style.color, 'rgba(255,255,255,0.86)');
const down = key({
	press: 1,
	lit: 0.6,
	accent: 'red',
	width: 1,
	height: 2,
	fontSize: 3,
	style: { top: 4 }
});
assert.match(
	down.props.style.boxShadow,
	/^0 3px 0 #121318, 0 8px 30px .* 0 0 24px color-mix\(in srgb, red 48%/
);
assert.equal(down.props.style.transform, 'translateY(7px)');
assert.equal(
	down.props.style.border,
	'2px solid color-mix(in srgb, red 60%, rgba(255,255,255,0.08))'
);
assert.equal(down.props.style.color, '#fff');
assert.equal(key({ lit: 0.5 }).props.style.color, 'rgba(255,255,255,0.86)');
assert.deepEqual([down.props.style.width, down.props.style.top], [1, 4]);
const pill = h.render(Pill, 0, { children: 'P', style: { fontSize: 1 } })[0];
assert.equal(h.text(pill), 'P');
assert.equal(pill.props.style.fontSize, 1);
assert.match(pill.props.style.border, /var\(--accent-blue\) 45%/);
assert.match(h.render(Pill, 0, { color: 'red' })[0].props.style.border, /red 45%/);

// ======= Cursor =======
const C = load('Cursor');
const way = [
	{ frame: 0, x: 0, y: 0 },
	{ frame: 30, x: 100, y: 200, click: true },
	{ frame: 100, x: 300, y: 100 }
];
assert.throws(() => C.cursorAt([], 0), { message: 'A cursor needs at least one waypoint' });
const where = (frame, travel) => C.cursorAt(way, frame, travel);
assert.deepEqual(where(0), { x: 0, y: 0 });
assert.deepEqual(where(15), { x: 0, y: 0 });
assert.deepEqual(where(16), { x: 0, y: 0 });
assert.deepEqual(where(23), { x: 25, y: 50 });
assert.deepEqual(where(30), { x: 100, y: 200 });
assert.deepEqual(where(86), { x: 100, y: 200 });
assert.deepEqual(where(93), { x: 150, y: 175 });
assert.deepEqual(where(100), { x: 300, y: 100 });
assert.deepEqual(where(500), { x: 300, y: 100 });
assert.deepEqual(where(25, 10), { x: 25, y: 50 });
assert.deepEqual(C.cursorAt([{ frame: 9, x: 1, y: 2 }], 0), { x: 1, y: 2 });

const pointer = (frame, props = {}) =>
	h.render(C.Cursor, frame, { waypoints: way, frame, ...props })[0];
const idle = pointer(29);
assert.equal(idle.children.length, 1, 'no ripple before the click');
assert.deepEqual([idle.props.style.left, idle.props.style.opacity], [C.cursorAt(way, 29).x, 1]);
const svg = (node) => node.children.at(-1);
assert.deepEqual([svg(idle).props.width, svg(idle).props.height], [28, 40]);
assert.equal(svg(idle).props.style.transform, 'scale(1)');
const clicked = pointer(30, { scale: 2, opacity: 0.5 });
assert.equal(clicked.props.style.opacity, 0.5);
assert.deepEqual([clicked.props.style.left, clicked.props.style.top], [100, 200]);
assert.equal(svg(clicked).props.style.transform, 'scale(0.85)');
assert.deepEqual([svg(clicked).props.width, svg(clicked).props.height], [56, 80]);
const ring = clicked.children[0].props.style;
assert.deepEqual(
	[ring.left, ring.top, ring.width, ring.height, ring.border, ring.transform],
	[-56, -56, 112, 112, '6px solid rgba(49,190,255,1)', 'scale(0.3)']
);
assert.equal(svg(pointer(33)).props.style.transform, 'scale(0.85)');
assert.equal(svg(pointer(34)).props.style.transform, 'scale(1)');
const faded = pointer(37).children[0].props.style;
assert.equal(faded.border, '3px solid rgba(49,190,255,0.5)');
assert.equal(faded.transform, `scale(${0.3 + 0.5 * 1.1})`);
assert.equal(pointer(43).children.length, 2);
assert.equal(pointer(44).children.length, 1);
assert.equal(pointer(100).children.length, 1, 'a waypoint without click has no ripple');

// ======= OsWindow =======
const W = load('OsWindow');
assert.deepEqual(['windows', 'macos', 'linux'].map(W.chromeHeight), [36, 38, 44]);
const osw = (os) =>
	h.render(W.OsWindow, 0, {
		os,
		title: 'T',
		width: 5,
		height: 6,
		children: 'body',
		style: { top: 1 },
		bodyStyle: { left: 2 }
	})[0];
for (const [os, radius, chrome, justify, padding, background, weight, controls] of [
	['windows', 8, 36, 'flex-start', 14, '#242428', 500, '─▢✕'],
	['macos', 12, 38, 'center', 0, '#242428', 500, ''],
	['linux', 12, 44, 'center', 0, '#2b2b2f', 700, '─▢✕']
]) {
	const win = osw(os);
	const [bar, body] = win.children;
	assert.equal(win.props.style.borderRadius, radius, os);
	assert.deepEqual([win.props.style.width, win.props.style.height, win.props.style.top], [5, 6, 1]);
	const s = bar.props.style;
	assert.deepEqual(
		[s.height, s.flex, s.justifyContent, s.paddingLeft, s.background, s.fontWeight, s.borderRadius],
		[chrome, `0 0 ${chrome}px`, justify, padding, background, weight, `${radius}px ${radius}px 0 0`]
	);
	assert.equal(h.text(bar), `${controls}T`);
	assert.equal(body.props.style.borderRadius, `0 0 ${radius}px ${radius}px`);
	assert.equal(body.props.style.left, 2);
	assert.equal(h.text(body), 'body');
}
assert.deepEqual(
	osw('macos').children[0].children[0].children.map((c) => c.props.style.background),
	['#ff5f57', '#febc2e', '#28c840']
);
assert.equal(osw('linux').children[0].children[0].props.style.right, 12);
assert.equal(osw('windows').children[0].children[0].props.style.right, 0);

// ======= Stage =======
const { Stage } = load('Stage');
const stage = (frame, props) => h.render(Stage, frame, { children: 'in', ...props })[0];
const root = stage(300);
assert.equal(root.props.className, 'bg tokens');
assert.equal(h.text(root), 'in');
for (const [frame, drift] of [
	[0, 0],
	[300, 0.5],
	[900, 1.5]
]) {
	const [a, b] = stage(frame)
		.children.slice(0, 2)
		.map((n) => n.props.style.background);
	assert.ok(
		a.startsWith(
			`radial-gradient(40% 50% at ${30 + Math.sin(drift * 3) * 8}% ${35 + Math.cos(drift * 2) * 6}%,`
		),
		a
	);
	assert.ok(
		b.startsWith(
			`radial-gradient(35% 45% at ${75 + Math.cos(drift * 2.5) * 6}% ${70 + Math.sin(drift * 2) * 6}%,`
		),
		b
	);
}
assert.match(root.children[0].props.style.background, /var\(--accent-blue\) 22%/);
assert.match(stage(0, { bloom: 'red' }).children[0].props.style.background, /red 22%/);

// ======= KeyvizBoard =======
const built = [];
const { KeyvizBoard } = load('KeyvizBoard', {
	'@ergopti/keyviz/keyviz.css': {},
	'@ergopti/keyviz': {
		getGeometry: (id) => `geometry:${id}`,
		buildViewModel: (...args) => (built.push(args), 'view'),
		renderSvg: (view, options) => `<svg ${view} ${options.id}>`
	}
});
const board = h.render(KeyvizBoard, 0, {
	name: 'Board',
	geometry: 'iso',
	width: 9,
	style: { top: 3 },
	keys: {
		a: { text: 'A', lit: 0.5, pressed: true },
		b: { caption: 'Cap' }
	}
})[0];
assert.equal(board.props.dangerouslySetInnerHTML.__html, '<svg view video_iso>');
assert.deepEqual([board.props.style.width, board.props.style.top], [9, 3]);
const paint = (lit, accent) => ({
	'--keyviz-key-bg': `color-mix(in srgb, ${accent} ${lit}%, #2b2e36)`,
	'--keyviz-key-border': `color-mix(in srgb, ${accent} ${lit}%, rgba(255, 255, 255, 0.12))`
});
assert.deepEqual(built[0], [
	{
		name: 'Board',
		convention: 'iso',
		layers: [{ id: 'base', index: 0, modifiers: [] }],
		combinations: { base: 'base' },
		keys: { a: { base: { kind: 'text', text: 'A' } } },
		deadKeys: {},
		unmappedCodes: []
	},
	'geometry:iso',
	{
		single: 'base',
		only: ['a', 'b'],
		name: 'Board',
		keys: {
			a: { pressed: true, style: paint(50, 'var(--accent-blue)') },
			b: { caption: 'Cap', style: paint(0, 'var(--accent-blue)') }
		}
	}
]);
h.render(KeyvizBoard, 0, {
	name: 'n',
	geometry: 'g',
	width: 1,
	accent: 'red',
	keys: { a: { lit: 1 } }
});
assert.deepEqual(built[1][2].keys.a, { style: paint(100, 'red') });

// ======= Sound =======
const S = load('Sound');
const sound = (props) => h.render(S.Sfx, 0, props)[0];
const pop = sound({ name: 'pop', at: 10.6 });
assert.deepEqual(
	[pop.type, pop.props.from, pop.props.durationInFrames, pop.props.layout],
	['Sequence', 11, 45, 'none']
);
assert.deepEqual(pop.children[0].props, { src: 'static:/audio/pop.wav', volume: 0.5 });
assert.deepEqual(
	['key', 'whoosh', 'thock', 'chime'].map(
		(name) => sound({ name, at: 0 }).children[0].props.volume
	),
	[0.22, 0.35, 0.6, 0.45]
);
assert.equal(sound({ name: 'pop', at: 0, volume: 0 }).children[0].props.volume, 0);
const clicks = h.render(S.KeySounds, 0, { keys: [3, 4, 6, 7, 30, 40, 50] });
assert.deepEqual(
	clicks.map((n) => [n.props.from, n.children[0].props.volume, n.children[0].props.src]),
	// Kept: the first, then each key two frames or more after the one before it.
	[6, 30, 40, 50].reduce(
		(out, at, i) => [
			...out,
			[at, 0.22 * (0.75 + (((i + 1) * 37) % 10) / 40), 'static:/audio/key.wav']
		],
		[[3, 0.22 * 0.75, 'static:/audio/key.wav']]
	)
);
assert.deepEqual(h.render(S.Soundtrack)[0].props, {
	src: 'static:/audio/soundtrack.wav',
	volume: 0.55
});

// ======= Tooltips =======
const Tips = load('Tooltips');
const tipOf = (color, props = {}) =>
	h.render(Tips.DriverTooltip, 0, { text: 'a\nb\nc', color, age: 9, remaining: 9, ...props })[0];
const hue = (color) => tipOf(color).props.style.background;
for (const [color, degrees] of [
	['#808080', 0],
	['#ff0000', 0],
	['#00ff00', 120],
	['#0000ff', 240],
	['#ff8000', (128 / 255) * 60],
	['#ff0080', 360 - (128 / 255) * 60],
	['#40ff00', (-64 / 255 + 2) * 60],
	['#0040ff', (-64 / 255 + 4) * 60]
]) {
	const got = Number(hue(color).match(/^hsl\(([\d.]+), 50%, 25%\)$/)[1]);
	assert.ok(Math.abs(got - degrees) < 1e-9, `${color}: ${got} is not ${degrees}`);
}
const tip = tipOf('#ff0000');
assert.equal(h.text(tip), 'a ⏎ b ⏎ c');
assert.deepEqual(
	[
		tip.props.style.left,
		tip.props.style.top,
		tip.props.style.borderRadius,
		tip.props.style.padding
	],
	[6, 28, 12, `${6 * 2 * 0.8}px ${10 * 2 * 0.8}px`]
);
assert.equal(tip.props.style.border, '1px solid rgba(255,255,255,0.2)');
const presence = (age, remaining) => tipOf('#000000', { age, remaining }).props.style;
assert.deepEqual([presence(9, 9).opacity, presence(9, 9).transform], [1, 'translateY(0px)']);
assert.deepEqual([presence(2, 9).opacity, presence(9, 3).opacity], [0.4, 0.5]);
assert.equal(presence(0, 9).transform, 'translateY(8px)');
assert.equal(presence(3, 9).transform, 'translateY(4px)');
assert.equal(tip.children[0].props.style.boxShadow, '0 0 12px #ff0000');

const prediction = (props) =>
	h.render(Tips.PredictionTooltip, 0, {
		context: 'ctx ',
		lines: [{ correction: 'fix ', continuation: 'more' }, { continuation: 'plain' }],
		active: 0,
		revealed: 6,
		hint: 'H',
		info: 'I',
		opacity: 0.4,
		...props
	})[0];
const box = prediction();
assert.equal(box.props.style.opacity, 0.4);
assert.equal(box.props.style.transform, 'translateY(6px)');
assert.equal(box.props.style.gap, 4);
assert.equal(box.props.style.background, '#101010');
const [first, second, rule, hint, info] = box.children;
const parts = (line) => line.children.map((c) => [h.text(c), c.props.style.color]);
assert.deepEqual(parts(first), [
	['> ', '#444444'],
	['ctx ', '#111111'],
	['fix ', '#555555'],
	['mo', '#666666']
]);
assert.deepEqual(parts(second).slice(2), [
	['', '#333333'],
	['plain', '#333333']
]);
assert.deepEqual([first.props.style.color, second.props.style.color], ['#fff', '#333333']);
assert.deepEqual(
	[first, second].map((l) => l.children[0].props.style.opacity),
	[1, 0]
);
assert.equal(rule.props.style.background, 'rgba(255,255,255,0.3)');
assert.deepEqual([h.text(hint), h.text(info)], ['H', 'I']);
const short = prediction({ revealed: 2, active: 1 }).children[0];
assert.deepEqual(parts(short).slice(2), [
	['fi', '#333333'],
	['', '#333333']
]);

// ======= DriverWindow =======
const windowLog = [];
const hosted = { fail: null };
const driver = load('DriverWindow', {
	'../../../../site/src/web/lib/js/driverWindowHost.js': {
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
	'./OsWindow': { OsWindow: h.host('OsWindow'), chromeHeight: W.chromeHeight }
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
		{ media: { mediaText: '(prefers-color-scheme: dark)' } }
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

async function driverWindow() {
	let observed;
	global.MutationObserver = class {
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
	};
	const realTimeout = global.setTimeout;
	const releases = [];
	global.setTimeout = (fn, ms) => releases.push([fn, ms]);
	try {
		const win = fakeWindow();
		global.MutationObserver.prototype.win = win;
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
		// The window takes its dark theme before the host fills it.
		const [, dark, light, print, group, bare] = win.rules;
		assert.equal(group.cssRules[0].media.mediaText, '(prefers-color-scheme: dark)');
		assert.equal(bare.media.mediaText, '(prefers-color-scheme: dark)');
		assert.deepEqual(
			[
				dark.media.mediaText,
				win.inner.media.mediaText,
				light.media.mediaText,
				print.media.mediaText
			],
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

		// Ready: each frame runs the script, then holds the capture until quiet.
		windowLog.length = 0;
		view.at(3);
		view.flush();
		assert.deepEqual(scripted, [[win, 3]]);
		assert.deepEqual(windowLog, [['delay', 'Driver window editor frame 3']]);
		await win.tick(149);
		assert.equal(windowLog.length, 1);
		await win.tick(1);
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
		failing.flush();
	} finally {
		global.setTimeout = realTimeout;
		delete global.MutationObserver;
	}
}

// A promise that never settles ends the process with nothing left to run, or
// hits the watchdog: both must fail.
let done = false;
const watchdog = setTimeout(() => {
	console.error('video components: a promise never settled');
	process.exit(1);
}, 20000);
process.on('exit', () => {
	if (!done) process.exitCode = 1;
});
driverWindow().then(
	() => {
		done = true;
		clearTimeout(watchdog);
		console.log('video components: OK');
	},
	(error) => {
		console.error(error);
		process.exit(1);
	}
);
