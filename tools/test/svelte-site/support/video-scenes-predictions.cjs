// tools/test/svelte-site/support/video-scenes-predictions.cjs

/**
 * ==============================================================================
 * MODULE: Video Typing Scene Cases
 * DESCRIPTION:
 * The extreme hotstrings and AI prediction scenes of the video.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./video-harness.cjs');
const { driverData, sceneStubs } = require('./video-fixtures.cjs');
const { props, lerp, near, rose } = require('./video-scene-tools.cjs');

const data = driverData();
const stubs = sceneStubs(data);
const exportsOf = (name, extra = {}, fixtures = stubs) =>
	h.load(`scenes/${name}.tsx`, { stubs: { ...fixtures, ...extra } });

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
