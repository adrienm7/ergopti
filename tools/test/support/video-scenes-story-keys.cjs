// tools/test/support/video-scenes-story-keys.cjs

/**
 * ==============================================================================
 * MODULE: Video Tap-hold, Shortcut, Local AI And Privacy Cases
 * DESCRIPTION:
 * The tap-hold, shortcut, local AI and privacy scenes of the video.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./video-harness.cjs');
const { driverData, sceneStubs } = require('./video-fixtures.cjs');
const { props, lerp, placed } = require('./video-scene-tools.cjs');

const data = driverData();
const stubs = sceneStubs(data);
const scene = (name, extra = {}) =>
	h.load(`scenes/${name}.tsx`, { stubs: { ...stubs, ...extra } })[name];

// =======================
// ======= TapHolds ======
// =======================

const TapHolds = scene('TapHolds');
const TEXT = 'Meeting moved to Friday';
const keycaps = (tree) => props(tree, 'Keycap');
/** A role card: what it reads and how lit it is, read back from its styles. */
function role(tree, kind) {
	const card = h.styled(tree, (s) => s.minWidth === 260).find((n) => h.text(n).startsWith(kind));
	return { text: h.text(card).slice(kind.length), style: card.props.style, body: card.children[1] };
}
for (const frame of [
	0, 39, 40, 43, 44, 45, 70, 91, 92, 98, 103, 104, 115, 116, 120, 121, 128, 140, 144, 145, 157, 158,
	167, 168, 171
]) {
	const nodes = h.render(TapHolds, frame);
	const tapPress = frame >= 40 && frame < 45 ? 1 : 0;
	const holding = frame >= 92 && frame < 158;
	const tapLit =
		frame <= 40
			? 0
			: frame <= 43
				? (frame - 40) / 3
				: frame <= 70
					? 1 - ((frame - 43) / 27) * 0.8
					: 0.2;
	const [space, left] = keycaps(nodes);
	assert.equal(space.press, Math.max(tapPress, holding ? 1 : 0), `press ${frame}`);
	assert.ok(Math.abs(space.lit - Math.max(tapLit, holding ? 0.9 : 0)) < 1e-9, `lit ${frame}`);
	const presses = [116, 128, 140];
	assert.equal(
		left.press,
		presses.some((f) => frame >= f && frame < f + 5) ? 1 : 0,
		`left ${frame}`
	);
	assert.equal(left.lit, holding && frame >= 104 ? 0.8 : 0);
	const bar = h.styled(nodes, (s) => s.height === 6);
	assert.equal(bar.length, holding ? 1 : 0);
	if (holding) assert.equal(bar[0].props.style.width, `${lerp(frame, 92, 104) * 100}%`);
	const typed = [...(frame >= 40 ? `${TEXT} ` : TEXT)];
	const at = typed.length - presses.filter((f) => frame >= f).length;
	const line = h.styled(nodes, (s) => s.whiteSpace === 'pre')[0];
	assert.equal(line.children[0], typed.slice(0, at).join(''), `before caret ${frame}`);
	assert.equal(line.children.at(-1), typed.slice(at).join(''));

	const holdLit = frame >= 104 && frame < 168 ? 1 : 0.15;
	const tap = role(nodes, 'TAP');
	const hold = role(nodes, 'HOLD');
	assert.deepEqual([tap.text, hold.text], ['Space', 'h1 (example)']);
	assert.equal(hold.style.transform, `scale(${1 + holdLit * 0.04})`, `hold ${frame}`);
	assert.equal(
		hold.style.background,
		`color-mix(in srgb, var(--accent-blue) ${Math.round(holdLit * 30)}%, var(--surface))`
	);
	assert.equal(
		hold.style.border,
		`1px solid color-mix(in srgb, var(--accent-blue) ${Math.round(25 + holdLit * 75)}%, transparent)`
	);
	assert.equal(hold.body.props.style.color, holdLit > 0.5 ? '#fff' : 'var(--ink-soft)');
	assert.equal(tap.body.props.style.color, space.lit && tapLit > 0.5 ? '#fff' : 'var(--ink-soft)');
}
const captions = (frame) =>
	props(h.render(TapHolds, frame), 'Caption').map((p) => [p.title, p.delay]);
assert.equal(captions(171).length, 1);
assert.deepEqual(captions(172), [
	['One key, two jobs.', undefined],
	['Any key. Any action. Your choice.', 172]
]);
for (const frame of [172, 179, 185, 186]) {
	const nodes = h.render(TapHolds, frame);
	const toB = h.ramp(frame, 172, 14);
	assert.equal(h.styled(nodes, (s) => s.width === 1500)[0].props.style.opacity, 1 - toB);
	assert.equal(h.styled(nodes, (s) => s.width === 1600)[0].props.style.opacity, toB);
	assert.equal(h.text(nodes).includes('TAPSpace'), frame < 186, `principle ${frame}`);
}
for (const frame of [186, 196, 205, 230, 236, 250, 300]) {
	const nodes = h.render(TapHolds, frame);
	const caps = keycaps(nodes);
	assert.deepEqual(
		caps.map((c) => [c.label, c.width]),
		[
			['N:space', 260],
			['N:shift', 170],
			['N:tab', 170]
		]
	);
	const columns = h.styled(nodes, (s) => s.gap === 14 && s.alignItems === 'center');
	columns.forEach((column, i) => {
		const p = Math.min(1, h.popped(frame, 190 + i * 4));
		assert.equal(column.props.style.opacity, p);
		assert.equal(column.props.style.transform, `translateY(${(1 - p) * 40}px)`);
		const cycle = Math.floor((frame - 186 + i * 7) / 22);
		assert.equal(
			h.text(column),
			`TAPt${(cycle + i) % 5}HOLDh${(cycle + i * 2) % 3}`,
			`choices ${frame}/${i}`
		);
	});
	const note = h.byText(nodes, 'Same keys on Windows, macOS and Linux.').props.style;
	assert.equal(note.opacity, h.ramp(frame, 236, 20));
	assert.equal(note.transform, `translateY(${(1 - note.opacity) * 16}px)`);
	assert.deepEqual(h.sfx(nodes), [
		['key', 40, undefined],
		['thock', 92, 0.35],
		['key', 116, undefined],
		['key', 128, undefined],
		['key', 140, undefined]
	]);
}

// ================================================
// ======= Shortcuts, AiLocal and Private =========
// ================================================

const Shortcuts = scene('Shortcuts');
for (const frame of [0, 17, 23, 60]) {
	const nodes = h.render(Shortcuts, frame);
	const cards = h.styled(nodes, (s) => s.padding === '16px 22px');
	assert.equal(cards.length, 5);
	cards.forEach((card, i) => {
		const p = Math.min(1, h.popped(frame, 16 + i * 3));
		assert.equal(h.text(card), `Win + ${i}S:${data.shortcuts[i].action}`);
		assert.deepEqual(
			[card.props.style.opacity, card.props.style.transform],
			[p, `translateY(${(1 - p) * 30}px)`]
		);
	});
	assert.ok(h.one(nodes, 'Caption').props.sub.includes('any of 173 actions'));
}

const AiLocal = scene('AiLocal');
for (const frame of [0, 5, 31, 45, 55, 65, 200]) {
	const nodes = h.render(AiLocal, frame);
	const chips = h.all(nodes, 'Pill');
	assert.deepEqual(chips.map(h.text), [
		'🦙 Ollama · Windows, macOS, Linux',
		'⚡ MLX · Apple Silicon',
		'☁ Or 7 APIs: Cerebras, OpenAI…',
		'✈ Local models work offline'
	]);
	chips.forEach((chip, i) => {
		const p = Math.min(1, h.popped(frame, 30 + i * 10));
		assert.deepEqual(
			[chip.props.style.opacity, chip.props.style.transform],
			[p, `translateX(${(1 - p) * -40}px)`]
		);
	});
	const enter = Math.min(1, h.popped(frame, 4));
	const style = placed(nodes, 900, 150);
	assert.deepEqual(
		[style.opacity, style.transform],
		[enter, `perspective(1800px) rotateY(${(1 - enter) * -20 - 4}deg)`]
	);
	assert.ok(h.one(nodes, 'Caption').props.sub.startsWith('110 open models from 12 labs'));
	assert.equal(h.one(nodes, 'DriverWindow').props.id, 'model_browser');
}

const Private = scene('Private');
for (const frame of [0, 15, 29, 47, 81, 90, 300]) {
	const nodes = h.render(Private, frame);
	const cards = h.styled(nodes, (s) => s.padding === '30px 32px');
	assert.equal(cards.length, 6);
	cards.forEach((card, i) => {
		const p = Math.min(1, h.popped(frame, 14 + i * 6));
		assert.deepEqual(
			[card.props.style.opacity, card.props.style.transform],
			[p, `translateY(${(1 - p) * 40}px)`]
		);
	});
	const footer = h.styled(nodes, (s) => s.top === 900)[0];
	const p = h.ramp(frame, 80, 20);
	assert.deepEqual(
		[footer.props.style.opacity, footer.props.style.transform],
		[p, `translateY(${(1 - p) * 20}px)`]
	);
	assert.ok(h.text(footer).includes('21 interface languages'));
}
