// tools/test/svelte-site/support/video-scenes-shortcuts.cjs

/**
 * ==============================================================================
 * MODULE: Video Shortcut Slide Cases
 * DESCRIPTION:
 * Each shortcut slide of the video, frame by frame.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./video-harness.cjs');
const { driverData, sceneStubs } = require('./video-fixtures.cjs');
const { props, lerp, placed, rose } = require('./video-scene-tools.cjs');

const data = driverData();
const stubs = sceneStubs(data);
const exportsOf = (name, extra = {}, fixtures = stubs) =>
	h.load(`scenes/${name}.tsx`, { stubs: { ...fixtures, ...extra } });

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
