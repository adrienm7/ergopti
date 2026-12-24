// tools/test/test-mutation-video-scenes-keys.cjs

/**
 * ==============================================================================
 * MODULE: Video Scene Tests (shortcuts, gestures, menu, AI, keyboard)
 * DESCRIPTION:
 * What each of these scenes of apps/video shows frame by frame: its timing,
 * its data lookups and the cues it sounds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./support/video-harness.cjs');
const { driverData, sceneStubs } = require('./support/video-fixtures.cjs');

const data = driverData();
const stubs = sceneStubs(data);
const exportsOf = (name, extra = {}, fixtures = stubs) =>
	h.load(`scenes/${name}.tsx`, { stubs: { ...fixtures, ...extra } });
const props = (tree, type) => h.all(tree, type).map((n) => n.props);
const lerp = (f, a, b) => Math.min(1, Math.max(0, (f - a) / (b - a)));
const near = (actual, expected, label) =>
	assert.ok(Math.abs(actual - expected) < 1e-9, `${label}: ${actual} is not ${expected}`);
const placed = (tree, left, top) =>
	h.styled(tree, (s) => s.left === left && s.top === top)[0].props.style;
/** The stand-in spring with an explicit configuration, at 30 fps. */
const sprung = (frame, damping, stiffness, mass = 1) =>
	frame <= 0 ? 0 : frame / (frame + (30 * damping * mass) / stiffness);
const rose = (node, p, distance, label) =>
	assert.deepEqual(
		[node.opacity, node.transform],
		[p, `translateY(${(1 - p) * distance}px)`],
		label
	);

// ===================================
// ======= Shortcut slides ===========
// ===================================

const S = exportsOf('ShortcutActions');

/** Checks the frame every slide shares. */
function slide(Component, { keys, mac, title, lines, pressAt }) {
	const frames = [0, 5, 14, 30, 33, ...pressAt.flatMap((f) => [f - 1, f, f + 7, f + 8])];
	for (const frame of frames) {
		const tree = h.render(Component, frame);
		const pressed = pressAt.some((f) => frame >= f && frame < f + 8);
		const combo = h.byText(tree, keys).props.style;
		assert.deepEqual(
			[combo.background, combo.color, combo.transform],
			pressed
				? ['var(--accent-blue)', '#04121f', 'translateY(4px)']
				: ['var(--surface-strong)', '#fff', 'translateY(0px)'],
			`${title} pressed at ${frame}`
		);
		rose(
			h.styled(tree, (s) => s.gap === 16 && s.alignItems === 'center')[0].props.style,
			h.ramp(frame, 0, 16),
			20
		);
		rose(h.byText(tree, title).props.style, h.ramp(frame, 6, 18), 24);
		lines.forEach((line, i) => {
			const node = h.byText(tree, line).props.style;
			rose(node, h.ramp(frame, 12 + i * 10, 18), 20, line);
			const last = i === lines.length - 1;
			assert.deepEqual(
				[node.color, node.fontWeight],
				[last ? '#fff' : 'var(--ink-soft)', last ? 600 : 400]
			);
		});
		rose(placed(tree, 960, 200), h.ramp(frame, 4, 18), 30);
		assert.equal(h.text(tree).includes('on macOS'), Boolean(mac));
		if (mac) h.byText(tree, `${mac} on macOS`);
		assert.deepEqual(
			h.sfx(tree),
			pressAt.map((f) => ['thock', f, 0.35])
		);
	}
}

slide(S.ShortcutTeleport, {
	keys: 'Win + 0',
	mac: 'Ctrl + 0',
	title: 'S:teleport_mouse',
	lines: [
		'With two or three screens, you never know where the mouse is.',
		'Nor which edge of this screen leads to the one you want.',
		'One shortcut: the cursor lands on the next screen.'
	],
	pressAt: [96, 140]
});
slide(S.ShortcutSelectLine, {
	keys: 'Win + 1',
	mac: null,
	title: 'S:select_line',
	lines: ['The whole line, wherever the caret is.', 'No triple-click, no aiming.'],
	pressAt: [42]
});
slide(S.ShortcutCase, {
	keys: 'Win + 2',
	mac: 'Ctrl + 2',
	title: 'S:uppercase_selection',
	lines: ['Flip the selection to UPPERCASE and back, without retyping a letter.'],
	pressAt: [42, 78]
});
slide(S.ShortcutColor, {
	keys: 'Win + 3',
	mac: 'Ctrl + 3',
	title: 'S:pick_color',
	lines: ['The colour under the mouse, as a hex code, straight to the clipboard.'],
	pressAt: [42]
});
slide(S.ShortcutSearch, {
	keys: 'Win + 4',
	mac: 'Ctrl + 4',
	title: 'Open anything you select.',
	lines: [
		'Select a file path: it opens the file. A link: it opens the site. Anything else: it searches the web.',
		'One shortcut that adapts to what you selected.'
	],
	pressAt: [30, 110, 190]
});
slide(S.ShortcutWrap, {
	keys: 'Select, then type ( [ « …',
	mac: null,
	title: 'Wrap label',
	lines: [
		'Brackets, quotes, Markdown emphasis… around the selection.',
		'In any app, not just your code editor.'
	],
	pressAt: [40, 80, 120, 160]
});

// Teleport: the pointer wanders, then jumps screen by screen.
const teleport = (frame) => h.render(S.ShortcutTeleport, frame);
const centres = [null, { x: 565, y: 225 }, { x: 570, y: 530 }];
for (const frame of [0, 30, 31, 36, 50, 95, 96, 97, 102, 107, 108, 139, 140, 146, 151, 152, 200]) {
	const tree = teleport(frame);
	const jumps = frame >= 140 ? 2 : frame >= 96 ? 1 : 0;
	const wander = {
		x: 60 + 120 * (0.5 + 0.5 * Math.sin(frame / 9)),
		y: 200 + 80 * (0.5 + 0.5 * Math.cos(frame / 13))
	};
	const cursor = h.one(tree, 'Cursor').props;
	assert.deepEqual(cursor.waypoints, [{ frame: 0, ...(jumps ? centres[jumps] : wander) }]);
	assert.deepEqual([cursor.frame, cursor.scale], [frame, 1.4]);
	const screens = h.styled(tree, (s) => s.paddingBottom === 10);
	assert.deepEqual(screens.map(h.text), ['Laptop', 'Main screen', 'Portrait']);
	screens.forEach((screen, i) =>
		assert.equal(
			screen.props.style.border,
			`3px solid ${i === jumps ? 'var(--accent-blue)' : 'rgba(255,255,255,0.3)'}`
		)
	);
	const lost = frame > 30 && jumps === 0;
	assert.equal(
		h.text(tree).includes('Where is it? Which edge leads where?'),
		lost,
		`lost ${frame}`
	);
	if (lost)
		assert.equal(
			h.byText(tree, 'Where is it? Which edge leads where?').props.style.opacity,
			h.ramp(frame, 30, 12)
		);
	const rings = h.styled(tree, (s) => s.width === 120 && s.height === 120);
	const expected = [96, 140].flatMap((f, i) => {
		const flash = 1 - lerp(frame, f, f + 12);
		return flash > 0 && jumps > i ? [[centres[i + 1], flash]] : [];
	});
	assert.equal(rings.length, expected.length, `rings ${frame}`);
	rings.forEach((ring, i) => {
		const [centre, flash] = expected[i];
		const s = ring.props.style;
		assert.deepEqual([s.left, s.top], [centre.x - 60, centre.y - 60]);
		assert.equal(s.border, `4px solid rgba(49,190,255,${flash})`);
		assert.equal(s.transform, `scale(${1.6 - flash})`);
	});
}

for (const frame of [0, 42, 46, 50, 60]) {
	const tree = h.render(S.ShortcutSelectLine, frame);
	const bar = h.styled(tree, (s) => s.inset === '0 -6px')[0].props.style;
	assert.equal(bar.transform, `scaleX(${h.ramp(frame, 42, 8)})`);
}
for (const [frame, upper] of [
	[0, false],
	[41, false],
	[42, true],
	[77, true],
	[78, false]
]) {
	const text = 'meeting notes q4 roadmap';
	h.byText(h.render(S.ShortcutCase, frame), upper ? text.toUpperCase() : text);
}
for (const frame of [0, 42, 47, 52, 80]) {
	const tree = h.render(S.ShortcutColor, frame);
	const chip = h.byText(tree, '#02C9DB copied').props.style;
	rose(chip, h.ramp(frame, 42, 10), 10);
	assert.equal(h.styled(tree, (s) => s.width === 200 && s.height === 120).length, 6);
	assert.deepEqual(h.one(tree, 'Cursor').props.waypoints, [{ frame: 0, x: 300, y: 70 }]);
}

assert.deepEqual(
	h
		.styled(h.render(S.ShortcutColor, 0), (s) => s.width === 200 && s.height === 120)
		.map((n) => n.props.style.background),
	['#3088ed', '#02c9db', '#e53935', '#43a047', '#ff9e1a', '#db4bff']
);

// Open or search: the selection changes, then what it opens appears.
const cases = [
	['D:\\Reports\\Q3 review.pdf', 30, 'Q3 review.pdf'],
	['ergopti.fr', 110, 'Browser'],
	['best ergonomic keyboard', 190, 'Browser']
];
for (const frame of [0, 5, 36, 43, 79, 80, 85, 116, 123, 159, 160, 165, 196, 203, 250]) {
	const tree = h.render(S.ShortcutSearch, frame);
	const [selection, at, window] = cases[frame >= 160 ? 2 : frame >= 80 ? 1 : 0];
	const selected = h.byText(tree, selection).props.style;
	assert.equal(selected.background, `rgba(49,190,255,${0.45 * h.ramp(frame, at - 30, 10)})`);
	const open = h.ramp(frame, at + 6, 14);
	const panel = h.styled(tree, (s) => s.transformOrigin === 'top center')[0].props.style;
	assert.deepEqual(
		[panel.opacity, panel.transform],
		[open, `translateY(${(1 - open) * 40}px) scale(${0.94 + 0.06 * open})`]
	);
	assert.deepEqual(
		props(tree, 'OsWindow').map((p) => p.title),
		['Notes', window],
		`opened ${frame}`
	);
	const results = h.text(tree).includes('Split keyboards: a buyer’s guide');
	assert.equal(results, window === 'Browser' && at === 190);
	assert.equal(h.all(tree, 'Img').length, at === 110 ? 1 : 0);
	assert.equal(h.text(tree).includes('https://ergopti.fr'), at === 110);
	assert.equal(h.text(tree).includes('search: best ergonomic keyboard'), at === 190);
}
assert.equal(
	h.one(h.render(S.ShortcutSearch, 100), 'Img').props.src,
	'static:/picture/social-preview.png'
);
const file = h.render(S.ShortcutSearch, 40);
assert.deepEqual(
	h.styled(file, (s) => s.width === 50).map((n) => n.props.style.height),
	[50, 80, 65, 120, 140]
);

/** The placeholder text bars of what opens: width, height and ink. */
const bars = (frame) =>
	h
		.styled(h.render(S.ShortcutSearch, frame), (s) => s.marginTop === 12 && s.borderRadius === 4)
		.map((n) => [n.props.style.width, n.props.style.height, n.props.style.background]);
const ink = 'rgba(0,0,0,0.12)';
assert.deepEqual(bars(40), [
	['90%', 14, ink],
	['75%', 14, ink],
	['60%', 14, ink]
]);
const pale = 'rgba(255,255,255,0.14)';
assert.deepEqual(
	bars(200),
	[1, 2, 3].flatMap(() => [
		['85%', 10, pale],
		['60%', 10, pale]
	])
);

// Wrap: each symbol wraps the same selection, its key pressed around it.
const pairs = [
	['00', 40],
	['01', 80],
	['16', 120],
	['50', 160]
];
for (const frame of [0, 33, 34, 39, 40, 45, 46, 73, 74, 80, 85, 86, 119, 120, 159, 160, 165, 166]) {
	const tree = h.render(S.ShortcutWrap, frame);
	const last = [...pairs].reverse().find(([, at]) => frame >= at);
	h.byText(tree, last ? ` <${last[0]} ergonomic layouts ${last[0]}>` : 'ergonomic layouts');
	const caps = props(tree, 'Keycap');
	assert.deepEqual(
		caps.map((c) => c.label),
		pairs.map(([id]) => `<${id}`)
	);
	assert.deepEqual(
		caps.map((c) => c.press),
		pairs.map(([, at]) => (frame >= at - 6 && frame < at + 6 ? 1 : 0)),
		`press ${frame}`
	);
	assert.deepEqual(
		caps.map((c) => c.lit),
		pairs.map(([, at]) => (frame >= at ? 0.5 : 0))
	);
	h.byText(tree, 'G0 · G1 · G2 · G3 · G4 · G5');
	assert.ok(h.text(tree).includes('Read about '));
}
for (const drop of [5, 1]) {
	const broken = driverData();
	broken.wrapSymbols.groups[drop].pairs.length = 0;
	const W = exportsOf('ShortcutActions', {}, sceneStubs(broken));
	const pair = drop === 5 ? 0 : 6;
	assert.throws(() => h.render(W.ShortcutWrap, 0), {
		message: `No wrap pair at group ${drop}, pair ${pair}`
	});
}
const fewer = driverData();
fewer.wrapSymbols.groups.length = 5;
assert.throws(() => h.render(exportsOf('ShortcutActions', {}, sceneStubs(fewer)).ShortcutWrap, 0), {
	message: 'No wrap pair at group 5, pair 0'
});

// ===============================
// ======= ShortcutAny ===========
// ===============================

const { ShortcutAny } = exportsOf('ShortcutAny');
const combos = [
	'Win + T',
	'Ctrl + Alt + M',
	'Alt + Space',
	'Shift + F3',
	'Win + Shift + K',
	'Ctrl + ;'
];
const actions = data.windowsActions;
const picked = actions.filter((_, i) => i % 9 === 4);
for (const frame of [0, 18, 20, 22, 25, 28, 39, 40, 42, 44, 48, 61, 62, 100, 128, 150, 172, 900]) {
	const tree = h.render(ShortcutAny, frame, {}, { durationInFrames: 150 });
	const step = frame < 40 ? 0 : Math.floor((frame - 40) / 22) + 1;
	const since = frame - (40 + (step - 1) * 22);
	const roll = step === 0 ? 1 : Math.min(1, since / 8);
	const combo = h.byText(tree, combos[step % 6]).props.style;
	assert.deepEqual(
		[combo.opacity, combo.transform],
		[roll, `translateY(${(1 - roll) * -24}px)`],
		`combo ${frame}`
	);
	const action = h.styled(tree, (s) => s.fontSize === 40 && s.fontWeight === 700)[0];
	assert.equal(h.text(action), picked[(step * 5) % picked.length].label, `action ${frame}`);
	assert.equal(action.props.style.opacity, lerp(since, 2, 10), `action opacity ${frame}`);
	assert.equal(action.props.style.transform, `translateY(${(1 - roll) * 24}px)`);
	const enter = Math.min(1, h.popped(frame, 18));
	const binding = h.styled(tree, (s) => s.gap === 34)[0].props.style;
	assert.deepEqual([binding.opacity, binding.transform], [enter, `scale(${0.92 + 0.08 * enter})`]);
	assert.deepEqual(
		h.sfx(tree),
		[40, 62, 84, 106, 128].map((f) => ['pop', f, 0.15])
	);
	const rows = h.styled(tree, (s) => s.marginTop === 16);
	assert.equal(rows.length, 4);
	rows.forEach((row, r) => {
		const labels = actions.filter((_, i) => i % 4 === r).map((a) => a.label);
		assert.deepEqual(row.children.map(h.text), [...labels, ...labels]);
		const speed = [0.9, -0.7, 1.1, -0.8][r];
		assert.equal(row.props.style.transform, `translateX(${((frame * speed * 3) % 2400) - 1200}px)`);
	});
}
assert.equal(
	h.one(h.render(ShortcutAny, 0), 'Caption').props.title,
	'Teleport is just one of more than 170 actions.'
);
assert.equal(h.sfx(h.render(ShortcutAny, 0, {}, { durationInFrames: 151 })).length, 6);
/** The scene over a catalogue of `count` actions. */
const withActions = (count) => {
	const few = driverData();
	few.windowsActions = few.windowsActions.slice(0, count);
	return () => exportsOf('ShortcutAny', {}, sceneStubs(few));
};
withActions(50)();
assert.throws(withActions(49), { message: 'Too few Windows actions for the binding demo' });

// ============================
// ======= Gestures ===========
// ============================

const { Gestures } = exportsOf('Gestures');
for (const frame of [
	0, 25, 26, 31, 36, 37, 38, 40, 42, 44, 45, 48, 49, 52, 56, 60, 99, 100, 105, 110, 111, 130, 150,
	155, 160, 170
]) {
	const tree = h.render(Gestures, frame);
	const tapIn = frame <= 36 ? lerp(frame, 26, 36) : 1 - lerp(frame, 48, 56);
	const swipeIn = frame <= 110 ? lerp(frame, 100, 110) : 1 - lerp(frame, 150, 160);
	const press = Math.max(0, 1 - Math.abs(frame - 40) / 4);
	const definition = h.ramp(frame, 42, 14);
	const swipe = h.ramp(frame, 110, 40);
	const fingers = h.styled(tree, (s) => s.width === 56);
	assert.equal(fingers.length, 6);
	fingers.forEach((finger, i) => {
		const s = finger.props.style;
		const tap = i < 3;
		const y = tap ? 250 : 330 - swipe * 200;
		assert.equal(s.left, 370 + [-70, 0, 70][i % 3] - 28);
		assert.equal(s.top, y + (i % 3 === 1 ? -22 : 0) - 28, `finger top ${frame}`);
		near(s.opacity, tap ? tapIn : swipeIn, `fingers ${frame}`);
		const p = tap ? press : 0.3;
		assert.equal(s.transform, `scale(${1 - p * 0.18})`);
		assert.equal(s.boxShadow, `0 0 ${30 + p * 30}px rgba(49,190,255,${0.4 + p * 0.4})`);
	});
	assert.ok(h.text(tree).includes('Good keyboard ergonomics starts with fewer keystrokes.'));
	assert.equal(
		h.styled(tree, (s) => s.borderRadius === 6)[0].props.style.background,
		`rgba(49,190,255,${definition * 0.35})`
	);
	rose(placed(tree, 230, 150), definition, 20);
	const track = h.styled(tree, (s) => s.width === 18)[0];
	assert.equal(track.props.style.opacity, swipeIn > 0 || frame > 110 ? 1 : 0, `track ${frame}`);
	const volume = 0.35 + swipe * (0.85 - 0.35);
	assert.equal(track.children[0].props.style.height, `${volume * 100}%`);
	assert.equal(
		h.text(tree).includes('3 fingers · tap → definition'),
		frame < 100,
		`legend ${frame}`
	);
	assert.equal(h.text(tree).includes('3 fingers · swipe ↑ → volume'), frame >= 100);
	assert.deepEqual(h.sfx(tree), [
		['key', 40, undefined],
		['pop', 43, 0.3],
		['whoosh', 110, 0.25]
	]);
}
assert.equal(h.one(h.render(Gestures, 0), 'Caption').props.title, 'Up to 26 trackpad gestures.');

// ===================================
// ======= ExtremeHotstrings =========
// ===================================

const best = driverData();
best.bestOf = [
	['a★', 'abcdefghi', 4.54],
	['b★', 'abcdefgh', 4],
	['c★', '😀😀😀😀😀', 3],
	['d★', 'abcdefghij', 3.25],
	['e★', 'eeeeeeeee', 2],
	['f★', 'fffffffff', 1.96],
	['g★', 'ggggggggg', 1.5],
	['i★', 'iiiiiiiii', 1]
].map(([trigger, output, ratio]) => ({ trigger, output, ratio, color: `#${trigger[0]}` }));
const extremeStubs = sceneStubs(best);
const { ExtremeHotstrings } = exportsOf('ExtremeHotstrings', {}, extremeStubs);
const { typingStats } = extremeStubs['../components/Typewriter'];
const probe = h.render(ExtremeHotstrings, 0);
const typing = h.one(probe, 'TypedText').props.typing;
const keysBefore = typing.keys.length;
const show = typing.keys.at(-1) + 12;
const accept = show + 50;
assert.deepEqual(typing.keyframes.at(-1).runs.at(-1), {
	text: 'à la vitesse de l’éclair.',
	color: 'var(--family-ia)',
	at: accept
});
assert.equal(typing.keys[0], 120 + Math.round((30 / 14) * (0.6 + h.random('extreme-0') * 0.8)));
assert.equal(typing.tips[0].text, 'Par exemple');
for (const frame of [
	0,
	14,
	30,
	60,
	119,
	120,
	121,
	show - 1,
	show,
	show + 2,
	show + 9,
	accept - 1,
	accept,
	accept + 30
]) {
	const tree = h.render(ExtremeHotstrings, frame);
	const cards = h.styled(tree, (s) => s.padding === '14px 26px');
	assert.deepEqual(cards.map(h.text), [
		'a★→abcdefghi×4.5',
		'd★→abcdefghij×3.3',
		'e★→eeeeeeeee×2.0',
		'f★→fffffffff×2.0',
		'g★→ggggggggg×1.5'
	]);
	cards.forEach((card, i) => {
		const p = Math.min(1, h.popped(frame, 14 + i * 9));
		assert.deepEqual(
			[card.props.style.opacity, card.props.style.transform],
			[p, `translateX(${(1 - p) * -60}px)`]
		);
	});
	const predictions = props(tree, 'PredictionTooltip');
	assert.equal(predictions.length, frame >= show && frame < accept ? 1 : 0, `predict ${frame}`);
	if (predictions.length) {
		const [p] = predictions;
		assert.equal(p.context, 'tu peux écrire ');
		assert.deepEqual(p.lines, [
			{ continuation: 'à la vitesse de l’éclair.' },
			{ continuation: 'en quelques touches.' },
			{ continuation: 'sans effort.' }
		]);
		assert.deepEqual(
			[p.active, p.revealed, p.opacity, p.hint, p.info],
			[
				0,
				Math.floor((frame - show) * 2.5),
				Math.min(1, (frame - show) / 5),
				'Tab = accept',
				'AI prediction'
			]
		);
	}
	const stats = typingStats(typing, frame);
	const keys = stats.keys + (frame >= accept ? 1 : 0);
	h.byText(tree, `${keys}keys typed`);
	h.byText(tree, `${stats.chars}characters written`);
	assert.equal(h.styled(tree, (s) => s.top === 800)[0].props.style.opacity, frame >= 120 ? 1 : 0);
	assert.equal(h.one(tree, 'TypedText').props.caret, frame >= 120);
	assert.equal(h.one(tree, 'KeySounds').props.keys.length, keysBefore);
	assert.deepEqual(h.sfx(tree), [
		['chime', show, 0.12],
		['thock', accept, 0.4],
		['pop', typing.expansions[0], undefined]
	]);
}
const extreme = h.mount(ExtremeHotstrings);
const extremeKeys = (fps) => h.one(extreme.at(0, { fps }), 'TypedText').props.typing.keys;
assert.notDeepEqual(extremeKeys(30), extremeKeys(60));

// ========================
// ======= Menu ===========
// ========================

const kids = (...types) => types.map((type, i) => ({ type, label: `c${i}` }));
/** The menu scene over a given tray menu. */
const menuScene = (menu) => {
	const fixture = driverData();
	fixture.menu = menu;
	return exportsOf('Menu', {}, sceneStubs(fixture)).Menu;
};
const Menu = menuScene([
	{
		id: 'first',
		label: '⚙️  Settings %s here',
		children: [
			{ type: 'section_header', label: 'Head' },
			{ type: 'toggle', label: '  ↳  Run {1} and {a_b} ' },
			{ type: '---', label: null },
			{ type: 'check', label: 'Check' },
			{ type: 'group', label: 'Group' },
			{ type: 'choice', label: 'Choice' },
			{ type: 'runtime', label: null }
		]
	},
	{ id: '---' },
	{ id: 'leaf', label: 'Plain ⚡ leaf', children: [] },
	{ id: 'bare' },
	{ id: 'about', label: 'About', children: kids('feature') },
	{ id: '---' }
]);
assert.throws(() => h.render(menuScene([{ id: 'x', label: 'x' }]), 0), {
	message: 'The menu has no about row'
});
// Rows: y 8, separator 54, 67, 113, 159; the walk stops before "about".
const at = { first: 44, leaf: 110, bare: 121 };
const rowY = { first: 8, leaf: 67, bare: 113 };
const rowsAt = (tree) => h.styled(tree, (s) => s.gap === 12 && s.height === 46);
const tree0 = h.render(Menu, 200);
assert.deepEqual(rowsAt(tree0).map(h.text), ['⚙️Settings %s here›', 'Plain ⚡ leaf', '', 'About›']);
assert.deepEqual(
	rowsAt(tree0).map((n) => n.props.style.top),
	[8, 67, 113, 159]
);
assert.equal(h.styled(tree0, (s) => s.height === 1 && s.left === 22)[0].props.style.top, 60.5);
assert.equal(h.styled(tree0, (s) => s.width === 460)[0].props.style.height, 159 + 46 + 8);
assert.deepEqual(h.one(tree0, 'Cursor').props.waypoints, [
	{ frame: 0, x: 1560, y: 1070 },
	{ frame: 16, x: 1800, y: 1030, click: true },
	...Object.keys(at).map((id) => ({ frame: at[id], x: 1640, y: 70 + rowY[id] + 23 }))
]);
assert.equal(h.one(tree0, 'Cursor').props.scale, 1.05);
assert.deepEqual(h.sfx(tree0), [
	['key', 16, undefined],
	['whoosh', 22, 0.3],
	['pop', 38, 0.15],
	['pop', 104, 0.15],
	['pop', 115, 0.15]
]);

for (const frame of [
	0, 21, 24, 30, 35, 36, 37, 39, 41, 45, 50, 54, 60, 101, 102, 103, 106, 112, 113, 116, 200
]) {
	const tree = h.render(Menu, frame);
	const open = sprung(frame - 22, 15, 140);
	const panel = h.styled(tree, (s) => s.width === 460)[0].props.style;
	assert.equal(panel.transform, `scale(${0.2 + 0.8 * open})`);
	assert.equal(panel.opacity, Math.min(1, open * 1.5));
	assert.equal(panel.transformOrigin, '420px 960px');
	const tray = h.styled(tree, (s) => s.width === 48)[0].props.style;
	assert.equal(tray.transform, `scale(${0.9 + 0.1 * h.popped(frame, 4)})`);
	assert.deepEqual([tray.left, tray.top], [1776, 1006]);

	const id = frame >= 113 ? 'bare' : frame >= 102 ? 'leaf' : frame >= 36 ? 'first' : null;
	const before = id === 'bare' ? 'leaf' : 'first';
	const move = id ? frame - (at[id] - 8) : 0;
	const s = sprung(move, 13, 170, 0.8);
	const sPrev = sprung(move - 1, 13, 170, 0.8);
	const from = rowY[before];
	const bubble = h.styled(tree, (s) => s.borderRadius === 999 && s.height === 38);
	const bubbleIn = id ? Math.min(1, (frame - 36) / 6) : 0;
	assert.equal(bubble.length, bubbleIn > 0 ? 1 : 0, `bubble ${frame}`);
	if (bubble.length) {
		const b = bubble[0].props.style;
		near(b.top, from + (rowY[id] - from) * s + 23 - 19, `bubble top ${frame}`);
		const stretch = 1 + Math.min(0.8, Math.abs((rowY[id] - from) * (s - sPrev)) / 25);
		assert.equal(b.transform, `scale(${1 / Math.sqrt(stretch)}, ${stretch})`, `stretch ${frame}`);
		assert.equal(b.opacity, bubbleIn);
	}
	rowsAt(tree).forEach((row, i) => {
		const rowId = ['first', 'leaf', 'bare', 'about'][i];
		const hovered = rowId === id;
		const enter = h.ramp(frame, 26 + [0, 2, 3, 4][i], 12);
		const style = row.props.style;
		assert.deepEqual(
			[style.fontWeight, style.color, style.opacity],
			[hovered ? 700 : 500, hovered ? '#fff' : 'rgba(255,255,255,0.86)', enter],
			`row ${rowId} at ${frame}`
		);
		assert.equal(style.transform, `translateX(${(1 - enter) * 30 + (hovered ? 8 : 0)}px)`);
		const bounce = hovered ? Math.sin(Math.min(1, move / 10) * Math.PI) * 0.35 : 0;
		assert.equal(row.children[0].props.style.transform, `scale(${1 + bounce})`);
	});
	const submenu = h.styled(tree, (s) => s.width === 520);
	assert.equal(submenu.length, id === 'first' ? 1 : 0, `submenu ${frame}`);
}

// The submenu of the hovered row: its fan, its size and each child.
for (const frame of [40, 41, 43, 46, 50, 55, 90]) {
	const tree = h.render(Menu, frame);
	const since = frame - 40;
	const fan = sprung(since, 16, 170);
	const box = h.styled(tree, (s) => s.width === 520)[0];
	const s = box.props.style;
	assert.deepEqual(
		[s.left, s.top, s.height, s.transform, s.opacity],
		[
			844,
			68,
			6 * 40 + 9 + 20,
			`translateX(${(1 - fan) * 40}px) scale(${0.94 + 0.06 * fan})`,
			Math.min(1, fan * 1.4)
		],
		`submenu at ${frame}`
	);
	const ys = [10, 50, 90, 99, 139, 179, 219];
	box.children.forEach((child, i) => {
		const c = lerp(since, 2 + i * 0.8, 10 + i * 0.8);
		const style = child.props.style;
		near(style.opacity, c, `child ${i} at ${frame}`);
		assert.equal(style.top, ys[i] + (i === 2 ? 4 : 0));
		if (i !== 2) assert.equal(style.transform, `translateX(${(1 - style.opacity) * 20}px)`);
	});
	assert.deepEqual(box.children.map(h.text), [
		'Head',
		'✓Run … and …',
		'',
		'✓Check',
		'Group›',
		'Choice›',
		''
	]);
	const header = box.children[0].props.style;
	assert.deepEqual(
		[header.fontSize, header.fontWeight, header.textTransform, header.color, header.height],
		[15, 700, 'uppercase', 'var(--accent-cyan)', 40]
	);
	const plain = box.children[3].props.style;
	assert.deepEqual(
		[plain.fontSize, plain.fontWeight, plain.textTransform, plain.color, plain.letterSpacing],
		[20, 500, 'none', 'rgba(255,255,255,0.88)', 0]
	);
	const stub = box.children[6].children[0].props.style;
	assert.deepEqual([stub.height, stub.width], [40 * 0.28, `${40 + ((6 * 37) % 40)}%`]);
}
// A tall submenu shrinks its rows and stays on screen; one of separators only.
const tall = menuScene([
	{ id: 'a', label: 'A', children: [...kids(...Array(47).fill('feature')), { type: '---' }] },
	{ id: 'about', label: 'About' }
]);
const tallBox = h.styled(h.render(tall, 100), (s) => s.width === 520)[0];
assert.equal(tallBox.props.style.height, 47 * ((960 - 24 - 9) / 47) + 9 + 20);
assert.equal(tallBox.props.style.top, 68);
// A submenu taller than the frame is held 40 px from the top.
const endless = menuScene([
	{ id: 'a', label: 'A', children: Array.from({ length: 112 }, () => ({ type: '---' })) },
	{ id: 'about', label: 'About' }
]);
assert.equal(h.styled(h.render(endless, 100), (s) => s.width === 520)[0].props.style.top, 40);
assert.equal(tallBox.children[0].props.style.fontSize, ((960 - 33) / 47) * 0.52);
const low = menuScene([
	...Array.from({ length: 19 }, (_, i) => ({ id: `r${i}`, label: 'r' })),
	{ id: 'deep', label: 'D', children: kids(...Array(10).fill('feature')) },
	{ id: 'about', label: 'About' }
]);
const lowBox = h.styled(h.render(low, 44 + 19 * 11 + 20), (s) => s.width === 520)[0];
assert.equal(lowBox.props.style.top, 1050 - 420);
const rules = menuScene([
	{ id: 'a', label: 'A', children: [{ type: '---' }] },
	{ id: 'about', label: 'About' }
]);
// A child the driver gives no label shows nothing.
const unlabelled = menuScene([
	{ id: 'a', label: 'A', children: [{ type: 'runtime' }] },
	{ id: 'about', label: 'About' }
]);
assert.equal(h.text(h.styled(h.render(unlabelled, 100), (s) => s.width === 520)[0]), '');
assert.equal(h.styled(h.render(rules, 100), (s) => s.width === 520)[0].props.style.height, 29);

// ========================
// ======= Hook ===========
// ========================

const { Hook } = exportsOf('Hook');
for (const frame of [0, 5, 23, 40, 62, 75, 88, 95, 102, 110, 130]) {
	const tree = h.render(Hook, frame);
	const lines = h.styled(tree, (s) => s.paddingBottom === 12);
	assert.deepEqual(lines.map(h.text), ['Type less.', 'Write more.']);
	lines.forEach((line, l) =>
		line.children.forEach((ch, i) => {
			const p = h.popped(frame, [4, 22][l] + i * 1.4);
			assert.equal(ch.props.style.transform, `translateY(${(1 - Math.min(1, p)) * 120}%)`);
			assert.equal(ch.props.style.color, l === 1 ? 'var(--accent-blue)' : 'var(--ink)');
		})
	);
	const lift = h.ramp(frame, 62, 26);
	assert.equal(
		h.styled(tree, (s) => s.fontSize === 170)[0].props.style.transform,
		`translateY(${-lift * 170}px) scale(${1 - lift * 0.45})`
	);
	const name = Math.min(1, h.popped(frame, 70));
	const card = h.styled(tree, (s) => s.top === 560)[0].props.style;
	assert.deepEqual([card.opacity, card.transform], [name, `scale(${0.8 + 0.2 * name})`]);
	const pills = h.styled(tree, (s) => s.gap === 18)[0].props.style;
	assert.equal(pills.opacity, lerp(frame, 95, 110));
	assert.equal(h.all(tree, 'Pill').length, 3);
	h.byText(tree, 'Prod');
	assert.deepEqual(h.sfx(tree), [
		['whoosh', 60, undefined],
		['chime', 72, 0.3]
	]);
}

// ===========================
// ======= NavLayer ==========
// ===========================

const nav = driverData();
const bound = (code, action, label) => ({ code, action, label });
nav.navLayer = [
	bound('KeyA', 'arrow_up', '↑ Up arrow'),
	bound('KeyB', 'arrow_down', 'a b c d'),
	bound('KeyC', 'arrow_left', 'Home'),
	bound('KeyD', 'arrow_right', 'Up'),
	bound('KeyE', 'word_prev', 'W ← Previous word'),
	bound('KeyF', 'word_next', '1 2 3 4 words'),
	bound('KeyG', 'line_start', 'g'),
	bound('KeyH', 'line_end', 'h'),
	bound('KeyI', 'sel_line_start', 'i'),
	bound('KeyJ', 'sel_word_prev', 'j'),
	bound('KeyK', 'sel_left', 'k'),
	bound('KeyL', 'sel_right', 'l'),
	bound('KeyM', 'sel_word_next', 'm'),
	bound('KeyN', 'sel_line_end', 'n'),
	bound('KeyO', 'move_line_up', 'o'),
	bound('KeyP', 'move_line_down', 'p'),
	bound('KeyQ', 'duplicate_line_down', 'q'),
	bound('KeyR', 'new_line_below', 'r'),
	bound('KeyS', 'something_else', 's')
];
const drawn = [
	...nav.navLayer.map((b) => b.code),
	'KeyZ',
	'BracketLeft',
	'BracketRight',
	'Semicolon',
	'Quote',
	'Backslash',
	'IntlBackslash',
	'Comma',
	'Period',
	'Slash',
	'CapsLock',
	'Space'
];
const skipped = ['Tab', 'Enter', 'ShiftLeft', 'Digit1', 'xKeyA', 'KeyAB', 'SlashX', 'xSpace'];
const geometry = [...drawn, ...skipped].map((code) => ({ id: `id_${code}`, code }));
geometry.push({ id: 'uncoded' });
const { NavLayer } = exportsOf(
	'NavLayer',
	{
		'@ergopti/keyviz': {
			getGeometry: (id) => (assert.equal(id, 'iso'), { keys: geometry })
		}
	},
	sceneStubs(nav)
);
const groupOf = (i) => (i < 4 ? 0 : i < 8 ? 1 : i < 14 ? 2 : i < 18 ? 3 : -1);
const starts = [40, 85, 130, 175];
for (const frame of [0, 39, 40, 45, 60, 84, 85, 90, 129, 130, 135, 174, 175, 180, 200]) {
	const tree = h.render(NavLayer, frame);
	const board = h.one(tree, 'KeyvizBoard').props;
	assert.deepEqual(
		Object.keys(board.keys),
		drawn.map((c) => `id_${c}`)
	);
	assert.deepEqual(board.keys.id_Space, { caption: 'Space · held', lit: 0.9, pressed: true });
	assert.deepEqual(board.keys.id_KeyZ, { text: undefined, lit: 0 });
	const active = starts.reduce((found, f, i) => (frame >= f ? i : found), -1);
	nav.navLayer.forEach((binding, i) => {
		const group = groupOf(i);
		const lit = group >= 0 && group === active ? h.ramp(frame, starts[group], 10) : 0;
		assert.equal(board.keys[`id_${binding.code}`].lit, lit, `${binding.action} at ${frame}`);
	});
	const boardIn = Math.min(1, h.popped(frame, 6));
	assert.deepEqual(
		[board.width, board.geometry, board.style.left, board.style.opacity, board.style.transform],
		[1500, 'iso', 210, boardIn, `translateY(${(1 - boardIn) * 40}px)`]
	);
	const names = ['Arrows', 'Words and lines', 'Selection', 'Line editing'];
	names.forEach((name, i) => {
		const style = h.byText(tree, name).props.style;
		assert.deepEqual(
			[style.fontWeight, style.color],
			i === active ? [800, '#fff'] : [500, 'var(--ink-faint)']
		);
	});
	assert.deepEqual(
		h.sfx(tree),
		starts.map((f) => ['pop', f, 0.25])
	);
}
const glyphs = h.one(h.render(NavLayer, 0), 'KeyvizBoard').props.keys;
assert.deepEqual(
	['A', 'B', 'C', 'D', 'E', 'F'].map((k) => glyphs[`id_Key${k}`].text),
	['↑Up', 'abc', 'Hom', 'Up', 'W←', '123']
);

// ===============================
// ======= AiPredictions =========
// ===============================

const { AiPredictions } = exportsOf('AiPredictions');
const base = h.render(AiPredictions, 0);
const firstKeys = h.one(base, 'KeySounds').props.keys;
const full = h.one(base, 'TypedText').props.typing;
const showAt = firstKeys.at(-1) + 15;
const acceptAt = showAt + 125;
assert.equal(firstKeys[0], 24 + Math.round((30 / 14) * (0.6 + h.random('ai-0') * 0.8)));
assert.equal(firstKeys.length, 'Hi team,\n\n'.length + 'Our new project is paralel to '.length);
const accepted = 'parallel to last year’s roadmap, with a bigger budget.';
assert.deepEqual(
	full.keyframes.at(-1).runs.map((r) => r.text),
	['Hi team,\n\nOur new project is ', accepted]
);
assert.equal(full.keyframes.at(-1).frame, acceptAt);
const offsets = [
	-1, 0, 3, 6, 40, 69, 70, 91, 92, 104, 105, 115, 120, 123, 124, 125, 126, 130, 135, 145, 155, 180
];
for (const frame of [0, ...offsets.map((o) => showAt + o)]) {
	const tree = h.render(AiPredictions, frame);
	const tip = h.one(tree, 'TypedText').props.atCaret;
	const visible = frame >= showAt && frame < acceptAt;
	assert.equal(tip !== null, visible, `tooltip ${frame}`);
	if (visible) {
		const p = tip.props;
		assert.equal(p.context, 'Our new project is ');
		assert.equal(p.lines.length, 3);
		assert.equal(p.lines[0].correction + p.lines[0].continuation, accepted);
		assert.equal(p.active, frame >= showAt + 70 && frame < showAt + 92 ? 1 : 0, `active ${frame}`);
		assert.equal(p.revealed, Math.floor((frame - showAt) * 2.2));
		assert.equal(p.opacity, Math.min(1, (frame - showAt) / 6));
	}
	const cap = h.one(tree, 'Keycap').props;
	const press = Math.max(0, 1 - Math.abs(frame - acceptAt) / 5);
	assert.equal(cap.press, press, `press ${frame}`);
	near(cap.lit, Math.max(press, lerp(frame, acceptAt - 20, acceptAt) * 0.6), `lit ${frame}`);
	const stat = h.ramp(frame, acceptAt + 10, 20);
	rose(h.styled(tree, (s) => s.gap === 8)[0].props.style, stat, 30);
	rose(h.styled(tree, (s) => s.gap === 12 && s.transform)[0].props.style, stat, 20);
	h.byText(tree, String(accepted.length));
	assert.deepEqual(h.sfx(tree), [
		['chime', showAt, 0.18],
		['key', showAt + 70, undefined],
		['key', showAt + 92, undefined],
		['thock', acceptAt, undefined],
		['pop', acceptAt + 2, undefined]
	]);
}
const predictions = h.mount(AiPredictions);
const at30 = h.one(predictions.at(0, { fps: 30 }), 'KeySounds').props.keys;
const at60 = predictions.at(0, { fps: 60 });
assert.notDeepEqual(h.one(at60, 'KeySounds').props.keys, at30);
assert.notDeepEqual(h.one(at60, 'TypedText').props.typing.keys, full.keys);

console.log('video shortcut, menu and AI scenes: OK');
