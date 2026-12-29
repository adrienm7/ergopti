// tools/test/svelte-site/video/video-lib.test.cjs

/**
 * ==============================================================================
 * MODULE: Video Library, Film Assembly And Typing Tests
 * DESCRIPTION:
 * lib/data.ts, lib/motion.ts, the composition registry, the film assembly and
 * the typing engine of the video app, on fixed data.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('../support/video-harness.cjs');
const { driverData, timeline, libraries, styles } = require('../support/video-fixtures.cjs');

const data = driverData();
data.shortcuts.push({ action: 'other', label: 'O', windows: 'W', macos: null });
const lib = libraries(data);
const D = lib.data;
const M = lib.motion;

// ======= data.ts =======
for (const [name, key] of [
	['FACTS', 'facts'],
	['TOOLTIP', 'tooltip'],
	['WEBVIEWS', 'webviews'],
	['TAP_HOLDS', 'tapHolds'],
	['WINDOWS_ACTIONS', 'windowsActions'],
	['TAP_HOLD_KEYS', 'tapHoldCatalog'],
	['TAP_HOLD_OPTIONS', 'tapHoldOptions'],
	['WRAP_SYMBOLS', 'wrapSymbols'],
	['MENU', 'menu'],
	['PRODUCT', 'product'],
	['BEST_OF', 'bestOf'],
	['NAV_LAYER', 'navLayer'],
	['SHORTCUTS', 'shortcuts']
])
	assert.equal(D[name], data[key], name);

assert.equal(D.shortcut('other'), data.shortcuts.at(-1));
assert.equal(D.shortcut('select_line'), data.shortcuts[1]);
assert.throws(() => D.shortcut('nope'), { message: 'No recommended shortcut runs "nope"' });

assert.equal(D.bareLabel('Open [configurable]'), 'Open');
assert.equal(D.bareLabel('Open  [x y]'), 'Open');
assert.equal(D.bareLabel('Open[x]'), 'Open');
assert.equal(D.bareLabel('[a] Open'), '[a] Open', 'only a trailing note goes');
assert.equal(D.bareLabel('Open []'), 'Open []', 'an empty bracket is not a note');
assert.equal(D.bareLabel('Open [a] [b]'), 'Open [a]');

assert.equal(D.actionLabel('a3'), 'Action 3');
assert.equal(D.actionLabel('llm_screen_error'), 'L:llm_screen_error');
assert.throws(() => D.actionLabel('zz'), { message: 'Action "zz" is not available on Windows' });

assert.equal(D.TIMELINE.fps, 30);
assert.equal(D.FPS, 30);
assert.deepEqual(
	D.FILM_SCENES.map((s) => s.id),
	['hook', 'real', 'outro', 'private']
);

assert.equal(D.hotstring('chatgpt'), data.hotstrings.chatgpt);
assert.throws(() => D.hotstring('zz'), {
	message: 'Trigger "zz" is not in catalog/common/demo-script.json'
});
assert.equal(D.webviewSize('other'), data.webviews[1]);
assert.equal(D.webviewSize('editor'), data.webviews[0]);
assert.throws(() => D.webviewSize('zz'), { message: 'Unknown driver window "zz"' });
assert.equal(D.fmt(1234567.5), '1,234,567.5');

// ======= motion.ts =======
assert.deepEqual(h.calls.bezier.at(-1), [0.16, 1, 0.3, 1]);
assert.equal(M.EASE_OUT(0.5), 0.25);
assert.equal(M.progress(5, 10, 20), 0);
assert.equal(M.progress(20, 10, 20), 0.25);
assert.equal(M.progress(50, 10, 20), 1);

h.calls.spring.length = 0;
M.pop(40, 25, 10);
M.pop(40, 25);
assert.deepEqual(h.calls.spring, [
	{ frame: 30, fps: 25, config: { damping: 14, stiffness: 120, mass: 0.7 } },
	{ frame: 40, fps: 25, config: { damping: 14, stiffness: 120, mass: 0.7 } }
]);
assert.equal(M.pop(12, 30, 2), h.popped(12, 2));

assert.deepEqual(M.rise(0.25), { opacity: 0.25, transform: 'translateY(30px)' });
assert.deepEqual(M.rise(0.5, 10), { opacity: 0.5, transform: 'translateY(5px)' });
assert.equal(M.outro(0, 100), 1);
assert.equal(M.outro(88, 100), 1);
assert.equal(M.outro(94, 100), 0.5);
assert.equal(M.outro(100, 100), 0);
assert.equal(M.outro(130, 100), 0);
assert.equal(M.outro(90, 100, 20), 0.5);

// ======= Root, Promo, SceneFrame, index =======
const SceneA = () => null;
const scenesFor = (ids) => Object.fromEntries(ids.map((id) => [id, SceneA]));
const allIds = ['hook', 'menu', 'real', 'outro', 'private'];
const TransitionSeries = Object.assign(h.host('TransitionSeries'), {
	Sequence: h.host('Seq'),
	Transition: h.host('Transition')
});
const sceneFrame = h.load('SceneFrame.tsx', {
	stubs: {
		'./components/Stage': { Stage: h.host('Stage') },
		'./scenes': { SCENES: { hook: h.host('Hook') } }
	}
});
const framed = h.render(sceneFrame.SceneFrame, 0, { id: 'hook' });
assert.equal(h.one(framed, 'Stage').children[0].type, 'Hook');
assert.throws(() => h.render(sceneFrame.SceneFrame, 0, { id: 'zz' }), {
	message: 'Unknown scene "zz"'
});

/** Promo.tsx over a film of the given scenes. */
function promo(line) {
	return h.load('Promo.tsx', {
		stubs: {
			'@remotion/transitions/fade': { fade: () => 'fade' },
			'@remotion/transitions/slide': { slide: (o) => `slide:${o.direction}` },
			'@remotion/transitions': { TransitionSeries, linearTiming: (o) => o },
			'./lib/data': libraries(driverData(), line).data,
			'./SceneFrame': { SceneFrame: h.host('SceneFrame') },
			'./components/Sound': { Soundtrack: h.host('Soundtrack') }
		}
	});
}
// 60 + 300 + 121 + 30 frames, three overlaps of 15.
assert.equal(promo(timeline()).promoDuration(), 466);
const five = timeline();
five.scenes = ['a', 'b', 'c', 'd', 'e', 'f', 'g'].map((id, i) => ({ id, seconds: 1 + i }));
const film = h.render(promo(five).Promo);
const series = h.one(film, 'TransitionSeries').children;
assert.deepEqual(
	series.map((n) =>
		n.type === 'Seq'
			? [n.key, n.props.durationInFrames, n.children[0].type, n.children[0].props.id]
			: [n.key, n.props.presentation, n.props.timing.durationInFrames]
	),
	[
		['a', 30, 'SceneFrame', 'a'],
		['a-out', 'fade', 15],
		['b', 60, 'SceneFrame', 'b'],
		['b-out', 'fade', 15],
		['c', 90, 'SceneFrame', 'c'],
		['c-out', 'slide:from-right', 15],
		['d', 120, 'SceneFrame', 'd'],
		['d-out', 'fade', 15],
		['e', 150, 'SceneFrame', 'e'],
		['e-out', 'fade', 15],
		['f', 180, 'SceneFrame', 'f'],
		['f-out', 'slide:from-right', 15],
		['g', 210, 'SceneFrame', 'g']
	]
);
h.one(film, 'Soundtrack');

/** Root.tsx with a timeline, the scenes drawn and the clips' length. */
function root(line, ids = allIds) {
	return h.load('Root.tsx', {
		stubs: {
			'./lib/data': libraries(driverData(), line).data,
			'./Promo': { Promo: SceneA, promoDuration: () => 777 },
			'./SceneFrame': { SceneFrame: SceneA },
			'./scenes': { SCENES: scenesFor(ids) },
			'./scenes/Real': { REAL_LEAD_FRAMES: 20, realClipFrames: (fps) => fps * 9 }
		}
	});
}
const registry = h.render(root(timeline()).Root);
const compositions = h.all(registry, 'Composition').map((n) => n.props);
assert.deepEqual(compositions[0], {
	id: 'Promo',
	component: SceneA,
	durationInFrames: 777,
	fps: 30,
	width: 1920,
	height: 1080
});
assert.equal(h.one(registry, 'Folder').props.name, 'Scenes');
assert.deepEqual(compositions[2], {
	id: 'Scene-menu',
	component: SceneA,
	defaultProps: { id: 'menu', audio: true },
	durationInFrames: 90,
	fps: 30,
	width: 1920,
	height: 1080
});
assert.equal(compositions[4].durationInFrames, 121);
assert.equal(compositions.length, 6);

assert.throws(() => root(timeline(), ['hook']), {
	message: 'timeline.json lists "menu" but no scene draws it'
});
// The real scene needs 20 + 270 frames: 290 is enough, 289 is not.
const withReal = (seconds) => ({ fps: 30, transitionFrames: 1, scenes: [{ id: 'real', seconds }] });
root(withReal(290 / 30));
assert.throws(() => root(withReal(289 / 30)), /timeline\.json gives the real scene .* s, shorter/);
root({ fps: 30, transitionFrames: 1, scenes: [{ id: 'hook', seconds: 0.1 }] });

const RootStub = () => null;
const page = { documentElement: { dataset: {} } };
h.load('index.ts', { stubs: { './Root': { Root: RootStub } }, globals: { document: page } });
assert.equal(h.calls.registerRoot.at(-1), RootStub);
assert.equal(page.documentElement.dataset.theme, 'dark');

// ======= scene map =======
const sceneImports = {
	'./AiActions': 'AiActions',
	'./AiEverywhere': 'AiEverywhere',
	'./AiLocal': 'AiLocal',
	'./AiPredictions': 'AiPredictions',
	'./ExtremeHotstrings': 'ExtremeHotstrings',
	'./Gestures': 'Gestures',
	'./Hook': 'Hook',
	'./Menu': 'Menu',
	'./Metrics': 'Metrics',
	'./NavLayer': 'NavLayer',
	'./Outro': 'Outro',
	'./PersonalHotstrings': 'PersonalHotstrings',
	'./Private': 'Private',
	'./Real': 'Real',
	'./ScreenTime': 'ScreenTime',
	'./ShortcutAny': 'ShortcutAny',
	'./Shortcuts': 'Shortcuts',
	'./TapHolds': 'TapHolds',
	'./ThreeOs': 'ThreeOs'
};
const sceneStubs = Object.fromEntries(
	Object.entries(sceneImports).map(([spec, name]) => [spec, { [name]: name }])
);
const shortcutScenes = ['Case', 'Color', 'Search', 'SelectLine', 'Teleport', 'Wrap'];
sceneStubs['./ShortcutActions'] = Object.fromEntries(
	shortcutScenes.map((n) => [`Shortcut${n}`, `Shortcut${n}`])
);
assert.deepEqual(
	h.load('scenes/index.ts', { stubs: sceneStubs }).SCENES,
	// Scene id, then the component that draws it.
	Object.fromEntries(
		[
			'hook Hook',
			'menu Menu',
			'three-os ThreeOs',
			'extreme-hotstrings ExtremeHotstrings',
			'personal-hotstrings PersonalHotstrings',
			'ai-predictions AiPredictions',
			'ai-everywhere AiEverywhere',
			'ai-local AiLocal',
			'ai-actions AiActions',
			'tap-holds TapHolds',
			'nav-layer NavLayer',
			'shortcuts Shortcuts',
			'shortcut-teleport ShortcutTeleport',
			'shortcut-any ShortcutAny',
			'shortcut-select-line ShortcutSelectLine',
			'shortcut-case ShortcutCase',
			'shortcut-color ShortcutColor',
			'shortcut-search ShortcutSearch',
			'shortcut-wrap ShortcutWrap',
			'gestures Gestures',
			'metrics Metrics',
			'screen-time ScreenTime',
			'private Private',
			'real Real',
			'outro Outro'
		].map((pair) => pair.split(' '))
	)
);

// ======= Typewriter =======
const T = h.load('components/Typewriter.tsx', {
	stubs: {
		'../lib/data': D,
		'../styles': styles,
		'./Tooltips': { DriverTooltip: h.host('DriverTooltip') }
	}
});

/** Frame gaps the engine gives `count` keys at a speed, from a seed. */
function gaps(count, cps, seed, fps = 30, first = 0) {
	return Array.from({ length: count }, (_, i) =>
		Math.max(1, Math.round((fps / cps) * (0.6 + h.random(`${seed}-${first + i}`) * 0.8)))
	);
}
const sums = (start, list) =>
	list.map(
		(
			(at) => (gap) =>
				(at += gap)
		)(start)
	);

const plain = T.compileTyping([{ type: 'abc' }], 30);
assert.deepEqual(plain.keys, sums(0, gaps(3, 14, 'type')));
assert.equal(plain.end, plain.keys[2]);
assert.deepEqual(plain.tips, []);
assert.deepEqual(plain.expansions, []);
assert.deepEqual(plain.marks, {});
assert.deepEqual(plain.keyframes[0], { frame: 0, runs: [] });
assert.deepEqual(plain.keyframes.at(-1), {
	frame: plain.end,
	runs: [{ text: 'abc', at: plain.keys[0] }]
});

// Speed, seed, start; a very fast key still takes one frame.
const fast = T.compileTyping([{ type: 'abcd', cps: 10000 }], 30, 7, 's');
assert.deepEqual(fast.keys, [8, 9, 10, 11]);
assert.equal(fast.keyframes[0].frame, 7);
const slow = T.compileTyping([{ type: 'abcdefgh', cps: 2 }], 60, 100, 'seed');
assert.deepEqual(slow.keys, sums(100, gaps(8, 2, 'seed', 60)));

const marked = T.compileTyping(
	[{ pause: 5 }, { mark: 'm' }, { insert: 'XY', color: 'red' }, { type: 'z', cps: 10000 }],
	30,
	10
);
assert.deepEqual(marked.marks, { m: 15 });
assert.deepEqual(marked.keyframes[1], { frame: 16, runs: [{ text: 'XY', color: 'red', at: 16 }] });
// A typed key never joins a colored run.
assert.deepEqual(marked.keyframes[2].runs, [
	{ text: 'XY', color: 'red', at: 16 },
	{ text: 'z', at: 17 }
]);

// Erasing crosses runs, counts code points and stops on an empty document.
const erased = (count) =>
	T.compileTyping([{ insert: 'ab' }, { insert: 'c😀', color: 'r' }, { erase: count }], 30)
		.keyframes.at(-1)
		.runs.map((r) => r.text);
assert.deepEqual(erased(0), ['ab', 'c😀']);
assert.deepEqual(erased(1), ['ab', 'c']);
assert.deepEqual(erased(2), ['ab']);
assert.deepEqual(erased(3), ['a']);
assert.deepEqual(erased(99), []);
const untouched = T.compileTyping([{ insert: 'ab' }, { erase: 1 }], 30);
assert.equal(untouched.keyframes[1].runs[0].text, 'ab', 'earlier keyframes keep their text');

// A ★ trigger: preview, the ★ fires, the output replaces the trigger.
const star = T.compileTyping([{ hotstring: 'ecq★' }], 30, 0, 'h');
const g = gaps(4, 14, 'h');
const bodyEnd = g[0] + g[1] + g[2];
const fired = bodyEnd + 10 + g[3];
assert.deepEqual(star.keys, [g[0], g[0] + g[1], bodyEnd, fired]);
assert.deepEqual(star.expansions, [fired + 1]);
assert.equal(star.end, fired + 1);
assert.deepEqual(star.tips, [
	{ text: 'est-ce que', color: '#e53935', since: bodyEnd, until: fired + 1 + 28 }
]);
assert.deepEqual(star.keyframes.at(-1).runs, [
	{ text: 'est-ce que', color: '#e53935', at: fired + 1 }
]);
// Exactly the trigger is erased, not the character before it.
const before = T.compileTyping([{ type: 'x ' }, { hotstring: 'ecq★' }], 30);
assert.deepEqual(
	before.keyframes.at(-1).runs.map((r) => r.text),
	['x ', 'est-ce que']
);

// A word trigger: a space fires it and stays; the rest of `end` follows.
const word = T.compileTyping([{ type: 'x ' }, { hotstring: 'chatgpt' }], 30);
assert.deepEqual(
	word.keyframes.at(-1).runs.map((r) => r.text),
	['x ', 'ChatGPT', ' ']
);
assert.equal(word.keys.length, 10);
assert.equal(word.keyframes.at(-1).runs[2].at, word.expansions[0]);
const ended = T.compileTyping([{ type: 'x ' }, { hotstring: 'chatgpt', end: '. Ok' }], 30);
assert.deepEqual(
	ended.keyframes.at(-1).runs.map((r) => r.text),
	['x ', 'ChatGPT', '. Ok']
);
const starEnd = T.compileTyping([{ hotstring: 'ecq★', end: ' !' }], 30);
assert.deepEqual(
	starEnd.keyframes.at(-1).runs.map((r) => r.text),
	['est-ce que', ' !']
);
assert.throws(() => T.compileTyping([{ hotstring: 'chatgpt', end: '' }], 30), {
	message: 'Hotstring chatgpt needs an end character'
});

// A personal hotstring brings its own output; case follows the typed keys.
const output = (step) => T.compileTyping([step], 30).tips[0].text;
const demo = { output: 'hello you', color: 'blue' };
assert.equal(output({ hotstring: 'ty★', demo }), 'hello you');
assert.equal(output({ hotstring: 'ty★', demo, typed: 'Ty★' }), 'Hello you');
assert.equal(output({ hotstring: 'ty★', demo, typed: 'tY★' }), 'hello you');
assert.equal(output({ hotstring: 'Ty★', demo }), 'hello you', 'the trigger’s own capital');
assert.equal(output({ hotstring: 'Ty★', demo, typed: 'ty★' }), 'hello you', 'lowered first key');
assert.equal(output({ hotstring: 'pex★', typed: 'Pex★' }), 'Par exemple');
assert.equal(D.hotstring('pex★').output, 'par exemple', 'the source is not modified');
assert.throws(() => T.compileTyping([{ hotstring: 'ecq★', typed: 'abc★' }], 30), {
	message: 'Typed abc★ is not the trigger ecq★'
});

// ======= typingStats =======
const stats = T.compileTyping(
	[{ type: 'ab' }, { pause: 9 }, { insert: 'cd😀', color: 'r' }],
	30,
	5
);
const [k1, k2] = stats.keys;
const inserted = stats.keyframes.at(-1).frame;
for (const [frame, keys, chars] of [
	[0, 0, 0],
	[5, 0, 0],
	[k1 - 1, 0, 0],
	[k1, 1, 1],
	[k2 - 1, 1, 1],
	[k2, 2, 2],
	[inserted - 1, 2, 2],
	[inserted, 2, 5],
	[inserted + 99, 2, 5]
])
	assert.deepEqual(T.typingStats(stats, frame), { keys, chars }, `frame ${frame}`);
// Every keyframe is found, in a long document too.
const long = T.compileTyping([{ type: 'abcdefghij', cps: 10000 }], 30);
for (let f = 0; f <= 12; f++)
	assert.equal(T.typingStats(long, f).chars, Math.min(10, f), `frame ${f}`);

// ======= TypedText =======
const typing = T.compileTyping(
	[{ type: 'a' }, { insert: 'NEW', color: '#123456' }, { pause: 200 }],
	30
);
const key = typing.keys[0];
const at = typing.keyframes.at(-1).frame;
const view = (frame, props = {}) => h.render(T.TypedText, frame, { typing, ...props });
const spans = (tree) => tree[0].children;
assert.deepEqual(tree0(view(0)), { fontFamily: 'mono', fontSize: 34, color: '#e8e8ea' });
function tree0(tree) {
	const { fontFamily, fontSize, color } = tree[0].props.style;
	return { fontFamily, fontSize, color };
}
assert.deepEqual(tree0(view(0, { font: 'f', fontSize: 9, color: 'c' })), {
	fontFamily: 'f',
	fontSize: 9,
	color: 'c'
});
assert.equal(h.text(view(at)), 'aNEW');
assert.equal(spans(view(at))[0].props.style, undefined);
const run = (frame) => spans(view(frame))[1].props.style;
assert.equal(run(at).background, 'color-mix(in srgb, #123456 45%, transparent)');
assert.equal(run(at).boxShadow, '0 0 24px color-mix(in srgb, #123456 70%, transparent)');
assert.equal(run(at).color, '#e8e8ea');
assert.equal(run(at + 20).background, 'color-mix(in srgb, #123456 23%, transparent)');
assert.equal(run(at + 20).boxShadow, '0 0 12px color-mix(in srgb, #123456 35%, transparent)');
assert.equal(run(at + 40).boxShadow, 'none');
assert.equal(run(at + 80).background, 'color-mix(in srgb, #123456 0%, transparent)');
assert.equal(run(at + 80).boxShadow, 'none');

/** The caret's opacity at a frame. */
const caret = (frame, props) =>
	h.styled(view(frame, props), (s) => s.height === '1.15em')[0].props.style.opacity;
// Solid for ten frames from a key, then blinking every sixteen frames.
assert.equal(caret(0), 1);
assert.equal(caret(15), 1);
for (let f = 16; f < 80; f++) {
	const on = Math.floor(f / 16) % 2 === 0 || (f - key >= 0 && f - key < 10);
	assert.equal(caret(f), on ? 1 : 0, `caret at ${f}`);
}
const late = T.compileTyping([{ pause: 20 }, { type: 'a', cps: 10000 }], 30);
const lateCaret = (f) =>
	h.styled(h.render(T.TypedText, f, { typing: late }), (s) => s.height === '1.15em')[0].props.style
		.opacity;
assert.deepEqual([20, 21, 30, 31].map(lateCaret), [0, 1, 1, 0]);
assert.equal(caret(0, { caret: false }), 0);
// One recent key keeps the caret solid, however old the others are.
const spaced = T.compileTyping([{ type: 'a' }, { pause: 20 }, { type: 'b' }], 30);
const recent = spaced.keys[1] + 1;
assert.equal(Math.floor(recent / 16) % 2, 1, 'a frame of the dark half of the blink');
assert.equal(
	h.styled(h.render(T.TypedText, recent, { typing: spaced }), (s) => s.height === '1.15em')[0].props
		.style.opacity,
	1
);

const tipped = T.compileTyping([{ hotstring: 'ecq★' }], 30);
const [tip] = tipped.tips;
const tips = (frame) =>
	h.all(h.render(T.TypedText, frame, { typing: tipped }), 'DriverTooltip').map((n) => n.props);
assert.deepEqual(tips(tip.since - 1), []);
assert.deepEqual(tips(tip.since), [
	{ text: 'est-ce que', color: '#e53935', age: 0, remaining: tip.until - tip.since }
]);
assert.equal(tips(tip.until - 1)[0].remaining, 1);
assert.deepEqual(tips(tip.until), []);
assert.equal(h.text(view(0, { atCaret: 'HERE' })), 'HERE');

console.log('video lib, film assembly and typing: OK');
