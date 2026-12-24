// tools/test/svelte-site/support/video-scenes-gestures.cjs

/**
 * ==============================================================================
 * MODULE: Video Binding, Gesture, Title And Layer Cases
 * DESCRIPTION:
 * The binding, gesture, opening and navigation layer scenes of the video.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./video-harness.cjs');
const { driverData, sceneStubs } = require('./video-fixtures.cjs');
const { lerp, near, placed, rose } = require('./video-scene-tools.cjs');

const data = driverData();
const stubs = sceneStubs(data);
const exportsOf = (name, extra = {}, fixtures = stubs) =>
	h.load(`scenes/${name}.tsx`, { stubs: { ...fixtures, ...extra } });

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
