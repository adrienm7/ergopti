// tools/test/support/video-scenes-story-openings.cjs

/**
 * ==============================================================================
 * MODULE: Video Capture, Window And Dashboard Cases
 * DESCRIPTION:
 * The real capture, closing, three systems, dashboard and AI action scenes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('../../lib/repo-paths.cjs');
const h = require('./video-harness.cjs');
const { driverData, clips, sceneStubs } = require('./video-fixtures.cjs');
const { props, lerp, placed } = require('./video-scene-tools.cjs');

const data = driverData();
const stubs = sceneStubs(data);
const scene = (name, extra = {}) =>
	h.load(`scenes/${name}.tsx`, { stubs: { ...stubs, ...extra } })[name];

const finalText = (typing) =>
	typing.keyframes
		.at(-1)
		.runs.map((r) => r.text)
		.join('');

// =====================
// ======= Real ========
// =====================

const realModule = (list) =>
	h.load('scenes/Real.tsx', {
		stubs: {
			...stubs,
			[h.specifier('scenes/Real.tsx', repoPaths.rel('video', 'catalog/common/real/clips.json'))]: list
		}
	});
const real = realModule(clips());
assert.equal(real.REAL_LEAD_FRAMES, 20);
assert.equal(real.realClipFrames(30), 30 + 60 + 16);
assert.equal(real.realClipFrames(10), 10 + 20 + 5);
const proof = h.render(real.Real, 17);
assert.deepEqual(
	props(proof, 'Sequence').map((p) => [p.from, p.durationInFrames, p.layout]),
	[
		[20, 30, 'none'],
		[50, 60, 'none'],
		[110, 16, 'none']
	]
);
assert.deepEqual(
	h.all(proof, 'Sequence').map((n) => [n.key, h.text(n)]),
	[
		['a.mp4-0', 'First'],
		['a.mp4-1', 'First'],
		['b.mp4-0', 'Second']
	]
);
assert.deepEqual(
	props(proof, 'OffthreadVideo').map((p) => [p.src, p.startFrom]),
	[
		['static:/real/a.mp4', 30],
		['static:/real/a.mp4', 90],
		['static:/real/b.mp4', 15]
	]
);
assert.equal(h.styled(proof, (s) => s.aspectRatio === '16 / 9').length, 3);
assert.equal(h.one(proof, 'Caption').props.title, 'Prod in real life.');
assert.ok(h.text(proof).includes('REAL CAPTURE · Windows 11'));
for (const [frame, dot] of [
	[0, 1],
	[14, 1],
	[15, 0.4],
	[29, 0.4],
	[30, 1]
]) {
	const tree = h.render(real.Real, frame);
	assert.equal(h.styled(tree, (s) => s.width === 14)[0].props.style.opacity, dot, `dot ${frame}`);
	assert.equal(
		h.styled(tree, (s) => s.right === 120)[0].props.style.opacity,
		h.ramp(frame, 10, 12)
	);
}
assert.throws(() => h.render(realModule({ system: 's', aspect: '1', clips: [] }).Real), {
	message: 'No real capture: run npm run capture:screen'
});

// =====================
// ======= Outro =======
// =====================

const Outro = scene('Outro');
for (const frame of [0, 12, 31, 45, 58, 66, 78, 400]) {
	const tree = h.render(Outro, frame);
	for (const [label, start, length] of [
		['Your fingers will thank you.', 2, 18],
		['Free. Private. Open-source.', 50, 16],
		['Windows · macOS · Linux', 60, 16],
		['ergopti.fr/prod-route', 70, 16]
	]) {
		const p = h.ramp(frame, start, length);
		const style = h.byText(tree, label).props.style;
		assert.deepEqual([style.opacity, style.transform], [p, `translateY(${(1 - p) * 20}px)`], label);
	}
	const logo = Math.min(1, h.popped(frame, 30));
	const row = h.styled(tree, (s) => String(s.transform).startsWith('scale('))[0].props.style;
	assert.deepEqual([row.opacity, row.transform], [logo, `scale(${0.85 + 0.15 * logo})`]);
	assert.equal(h.text(tree).includes('Prod'), true);
	assert.equal(h.one(tree, 'Img').props.src, 'static:/img/logo/logo_simple.svg');
	assert.deepEqual(h.sfx(tree), [['chime', 30, 0.35]]);
}

// =====================
// ======= ThreeOs =====
// =====================

const ThreeOs = scene('ThreeOs');
const three = h.render(ThreeOs, 0);
assert.deepEqual(
	props(three, 'Sequence').map((p) => [p.from, p.durationInFrames]),
	[
		[0, 135],
		[135, 135],
		[270, 135]
	]
);
const phases = [
	['windows', 'Outlook', 'WindowsAutocorrection', 'I asked ChatGPT about it on YouTube.'],
	['macos', 'Messages', 'macOS★ abbreviations', 'Salut, est-ce que tu viens ce soir ?'],
	['linux', 'Text Editor', 'Linux★ symbols', 'Proof: ∀ x, A ⇔ B']
];
phases.forEach(([os, app, heading, written], i) => {
	const at = (local) => h.all(h.render(ThreeOs, i * 135 + local), 'Sequence')[i].children;
	const tree = at(50);
	const win = h.one(tree, 'OsWindow').props;
	assert.deepEqual([win.os, win.title], [os, app]);
	assert.ok(h.text(tree).includes(heading));
	const typing = h.one(tree, 'TypedText').props.typing;
	assert.equal(finalText(typing), written);
	assert.equal(typing.keyframes[0].frame, 14);
	const first = Math.round((30 / 14) * (0.6 + h.random(`os-${i}-0`) * 0.8));
	assert.equal(typing.keys[0], 14 + first);
	assert.equal(h.one(tree, 'KeySounds').props.keys, typing.keys);
	assert.deepEqual(
		h.sfx(tree),
		typing.expansions.map((f) => ['pop', f, undefined])
	);
	assert.ok(typing.expansions.length > 0);
	for (const local of [0, 7, 14, 100, 125, 130, 134]) {
		const enter = h.ramp(local, 0, 14);
		const leave = lerp(local, 125, 135);
		const nodes = at(local);
		const window = placed(nodes, 230, 300);
		assert.equal(window.opacity, enter * (1 - leave), `window ${local}`);
		assert.equal(
			window.transform,
			`translateX(${(1 - enter) * 160 - leave * 160}px) scale(${0.96 + 0.04 * enter})`
		);
		assert.equal(placed(nodes, 230, 200).opacity, enter * (1 - leave));
	}
});
for (const frame of [398, 399, 408, 417, 450]) {
	const tree = h.render(ThreeOs, frame);
	const card = h.styled(tree, (s) => s.gap === 22)[0];
	assert.equal(card.props.style.opacity, h.ramp(frame, 399, 18), `closing ${frame}`);
}
const mounted = h.mount(ThreeOs);
const typedAt = (fps) => h.all(mounted.at(20, { fps }), 'TypedText')[0].props.typing;
assert.notDeepEqual(typedAt(30).keys, typedAt(60).keys, 'a new frame rate retypes');

// =====================
// ======= Metrics =====
// =====================

/** A dashboard showing one view and tab, recording what a script asks of it. */
function dashboard(view, tab) {
	const calls = [];
	return {
		calls,
		document: {
			querySelector(selector) {
				if (selector === 'button[data-tab].active') return tab ? { dataset: { tab } } : null;
				const shown = selector.match(/^#view_(\w+):not\(\[hidden\]\)$/);
				if (shown) return shown[1] === view ? {} : null;
				const button = selector.match(/^\[data-view="(\w+)"\]$/);
				if (button) return button[1] === 'gone' ? null : { click: () => calls.push(button[1]) };
				throw new Error(selector);
			}
		},
		show_typing_view: (v) => calls.push(['view', v]),
		switch_tab: (t) => calls.push(['tab', t])
	};
}

const Metrics = scene('Metrics');
const metricsWindow = h.one(h.render(Metrics, 0), 'DriverWindow').props;
assert.deepEqual(
	[metricsWindow.id, metricsWindow.title, metricsWindow.scale],
	['metrics_typing', 'Typing metrics', 1.28]
);
const asked = (frame, view, tab) => {
	const win = dashboard(view, tab);
	metricsWindow.script(win, frame);
	return win.calls;
};
assert.deepEqual(asked(0, 'none'), [['view', 'gains']]);
assert.deepEqual(asked(0, 'gains'), []);
assert.deepEqual(asked(71, 'gains'), []);
assert.deepEqual(asked(72, 'gains'), [['view', 'speed']]);
assert.deepEqual(asked(147, 'speed'), []);
assert.deepEqual(asked(148, 'speed'), [
	['view', 'tables'],
	['tab', 'w']
]);
assert.deepEqual(asked(148, 'tables', 'w'), []);
assert.deepEqual(asked(223, 'tables', 'sc'), [['tab', 'w']]);
assert.deepEqual(asked(224, 'tables', 'w'), [['tab', 'sc']]);
assert.deepEqual(asked(299, 'tables', 'sc'), []);
assert.deepEqual(asked(300, 'tables', 'sc'), [['view', 'load']]);

/** Index of the highlighted stop of a tour's list. */
const lit = (tree) => {
	const rows = h.styled(tree, (s) => s.padding === '12px 18px').map((n) => n.props.style);
	const on = rows.flatMap((s, i) => (s.fontWeight === 700 ? [i] : []));
	assert.equal(on.length, 1);
	rows.forEach((s, i) => {
		assert.equal(s.color, i === on[0] ? '#fff' : 'var(--ink-faint)');
		assert.equal(s.border, `1px solid ${i === on[0] ? '#00bfa5' : 'transparent'}`);
		assert.equal(s.background === 'transparent', i !== on[0]);
	});
	return on[0];
};
for (const [frame, index] of [
	[0, 0],
	[71, 0],
	[72, 1],
	[147, 1],
	[148, 2],
	[223, 2],
	[224, 3],
	[299, 3],
	[300, 4]
])
	assert.equal(lit(h.render(Metrics, frame)), index, `metrics stop ${frame}`);
for (const frame of [0, 3, 20, 500]) {
	const enter = Math.min(1, h.popped(frame, 2));
	const tree = h.render(Metrics, frame);
	const style = placed(tree, 560, 70);
	assert.deepEqual([style.opacity, style.transform], [enter, `translateX(${(1 - enter) * 120}px)`]);
	assert.deepEqual(
		h.sfx(tree),
		[72, 148, 224, 300].map((at) => ['whoosh', at, 0.2])
	);
}

// ========================
// ======= ScreenTime =====
// ========================

const ScreenTime = scene('ScreenTime');
const screenWindow = h.one(h.render(ScreenTime, 0), 'DriverWindow').props;
assert.deepEqual([screenWindow.id, screenWindow.scale], ['metrics_apps', 1.25]);
const clicked = (frame, view) => {
	const win = dashboard(view);
	screenWindow.script(win, frame);
	return win.calls;
};
assert.deepEqual(clicked(0, 'none'), ['days']);
assert.deepEqual(clicked(0, 'days'), []);
assert.deepEqual(clicked(49, 'days'), []);
assert.deepEqual(clicked(50, 'days'), ['apps']);
assert.deepEqual(clicked(159, 'apps'), []);
assert.deepEqual(clicked(160, 'apps'), ['hours']);
assert.throws(() => screenWindow.script({ document: { querySelector: () => null } }, 0), {
	message: 'The screen-time dashboard has no view days'
});
for (const [frame, index] of [
	[0, 0],
	[49, 0],
	[50, 1],
	[159, 1],
	[160, 2]
]) {
	const tree = h.render(ScreenTime, frame);
	assert.equal(lit(tree), index, `screen time ${frame}`);
	const enter = h.ramp(frame, 0, 24);
	const style = placed(tree, 640, 80);
	assert.deepEqual([style.opacity, style.transform], [enter, `scale(${0.96 + enter * 0.04})`]);
}

// =======================
// ======= AiActions =====
// =======================

const AiActions = scene('AiActions');
const labels = [
	'llm_tone_more_formal',
	'llm_translate_selection',
	'llm_tone_more_familiar',
	'llm_screen_region',
	'llm_screen_error',
	'llm_agent_command'
].map((id) => `L:${id}`);
const sentences = [
	'hey, can u send me the report by friday?',
	'Could you please send me the report by Friday?',
	'Pourriez-vous m’envoyer le rapport d’ici vendredi ?',
	'Hey! Mind sending me the report by Friday?'
];
for (const [frame, on, sentence, morph] of [
	[0, -1, 0, null],
	[39, -1, 0, null],
	[40, 0, 1, 0],
	[47, 0, 1, 0.25],
	[94, 0, 1, 1],
	[95, 1, 2, 0],
	[149, 1, 2, 1],
	[150, 2, 3, 0],
	[204, 2, 3, 1],
	[205, -1, 3, 1],
	[217, -1, 3, 1]
]) {
	const tree = h.render(AiActions, frame);
	const rows = h.styled(tree, (s) => s.padding === '14px 22px');
	assert.deepEqual(rows.map(h.text), labels);
	rows.forEach((row, i) => {
		const s = row.props.style;
		assert.equal(s.color, i === on ? '#fff' : 'var(--ink-soft)', `${frame}/${i}`);
		assert.equal(s.transform, `scale(${i === on ? 1.03 : 1})`);
		assert.equal(s.border, `1px solid ${i === on ? 'var(--family-ia)' : 'var(--border)'}`);
		assert.equal(s.background === 'var(--surface)', i !== on);
	});
	const shown = h.byText(tree, sentences[sentence]).props.style;
	assert.equal(shown.filter, `blur(${morph === null ? 0 : (1 - morph) * 6}px)`, `blur ${frame}`);
	assert.ok(Math.abs(shown.opacity - (morph === null ? 1 : 0.3 + 0.7 * morph)) < 1e-9);
	assert.deepEqual(
		h.sfx(tree),
		[40, 95, 150].map((at) => ['whoosh', at, 0.25])
	);
}
