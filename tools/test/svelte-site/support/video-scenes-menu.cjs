// tools/test/svelte-site/support/video-scenes-menu.cjs

/**
 * ==============================================================================
 * MODULE: Video Menu Scene Cases
 * DESCRIPTION:
 * The tray menu scene of the video, frame by frame.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./video-harness.cjs');
const { driverData, sceneStubs } = require('./video-fixtures.cjs');
const { lerp, near, sprung } = require('./video-scene-tools.cjs');

const data = driverData();
const stubs = sceneStubs(data);
const exportsOf = (name, extra = {}, fixtures = stubs) =>
	h.load(`scenes/${name}.tsx`, { stubs: { ...fixtures, ...extra } });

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
			[hovered ? 700 : 500, hovered ? 'var(--on-action)' : 'rgba(255,255,255,0.86)', enter],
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
