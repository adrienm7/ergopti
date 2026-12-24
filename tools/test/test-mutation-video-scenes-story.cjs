// tools/test/test-mutation-video-scenes-story.cjs

/**
 * ==============================================================================
 * MODULE: Video Scene Tests (hotstrings, windows, tap-holds, closing)
 * DESCRIPTION:
 * What each of these scenes of apps/video shows frame by frame: its timing,
 * the cues it sounds and the script it runs on a driver window.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./support/video-harness.cjs');
const { driverData, clips, sceneStubs } = require('./support/video-fixtures.cjs');

const data = driverData();
const stubs = sceneStubs(data);
const { compileTyping } = stubs['../components/Typewriter'];
const scene = (name, extra = {}) =>
	h.load(`scenes/${name}.tsx`, { stubs: { ...stubs, ...extra } })[name];
const props = (tree, type) => h.all(tree, type).map((n) => n.props);
const lerp = (f, a, b) => Math.min(1, Math.max(0, (f - a) / (b - a)));
/** The style of the node styled with a given left and top. */
const placed = (tree, left, top) =>
	h.styled(tree, (s) => s.left === left && s.top === top)[0].props.style;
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
		stubs: { ...stubs, '../../../catalog/common/real/clips.json': list }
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

// ================================
// ======= PersonalHotstrings =====
// ================================

const OUTPUT = 'Thanks a lot, and have a great weekend!';
const PERSONAL = 'rgb(51, 128, 255)';

/** The hotstring editor as the scene drives it. */
function editor({ entries = [{ trigger: 'other' }], open = false, chips = null } = {}) {
	const log = [];
	const state = { open };
	const rects = {
		'.btn-add': [10, 20, 30, 40],
		'#e-trig': [100, 110, 20, 10],
		'#e-out': [200, 210, 40, 20],
		'#entry-modal .foot-btns .btn-p': [300, 310, 50, 30]
	};
	const win = {
		log,
		entries,
		eval: (code) => (assert.equal(code, 'D'), { sections: [{ entries }] }),
		showAddEntry: (si) => (log.push(['add', si]), (state.open = true)),
		closeModal: (id) => (log.push(['close', id]), (state.open = false)),
		saveEntry: (andNew) => {
			log.push(['save', andNew]);
			entries.push({ trigger: 'ty★' });
			state.open = false;
		},
		render: () => log.push(['render']),
		setTrigContent: (el, value) => log.push(['trig', el.id, value]),
		setEditorContent: (el, value) => log.push(['out', el.id, value]),
		document: {
			querySelector: (selector) => {
				const r = rects[selector];
				return r
					? { getBoundingClientRect: () => ({ left: r[0], top: r[1], width: r[2], height: r[3] }) }
					: null;
			},
			getElementById: (id) => {
				if (id === 'entry-modal')
					return { classList: { contains: (c) => c === 'on' && state.open } };
				return { id };
			},
			querySelectorAll: (selector) => {
				assert.equal(selector, '#secs-container *');
				return chips ?? [];
			}
		}
	};
	return win;
}

const PersonalHotstrings = scene('PersonalHotstrings');
const personal = h.mount(PersonalHotstrings);
let tree = personal.at(0);
let driverWin = h.one(tree, 'DriverWindow').props;
assert.equal(driverWin.overlay, null);
assert.deepEqual(
	[driverWin.id, driverWin.title, driverWin.scale],
	['hotstring_editor', 'Personal hotstrings', 1.2]
);
const stageAt = (frame, options) => {
	const win = editor(options);
	driverWin.script(win, frame);
	return win;
};
assert.deepEqual(stageAt(0).log, []);
assert.deepEqual(stageAt(39, { open: true }).log, [['close', 'entry-modal']]);
assert.deepEqual(stageAt(40).log, [
	['add', 0],
	['trig', 'e-trig', ''],
	['out', 'e-out', '']
]);
const formAt = (frame) => stageAt(frame, { open: true }).log.map((l) => l[2]);
assert.deepEqual(formAt(64), ['t', '']);
assert.deepEqual(formAt(66), ['ty', '']);
assert.deepEqual(formAt(67), ['ty★', '']);
assert.deepEqual(formAt(98), ['ty★', 'T']);
assert.deepEqual(formAt(175), ['ty★', OUTPUT]);
assert.deepEqual(formAt(115), ['ty★', OUTPUT.slice(0, 11)]);
// Going back before Save removes the row a later frame had added.
for (const entries of [[{ trigger: 'ty★' }], [{ trigger: 'x' }, { trigger: 'ty★' }]]) {
	const before = entries.length;
	const win = stageAt(175, { entries });
	assert.equal(entries.length, before - 1);
	assert.deepEqual(win.log[0], ['render']);
}
assert.deepEqual(stageAt(176).log, [
	['add', 0],
	['trig', 'e-trig', 'ty★'],
	['out', 'e-out', OUTPUT],
	['save', false]
]);
assert.equal(stageAt(176, { open: true }).log[0][0], 'trig');
assert.deepEqual(stageAt(200, { entries: [{ trigger: 'ty★' }], open: true }).log, [
	['close', 'entry-modal']
]);
assert.deepEqual(stageAt(200, { entries: [{ trigger: 'ty★' }] }).log, []);
for (const missing of ['e-trig', 'e-out']) {
	const win = editor({ open: true });
	const find = win.document.getElementById;
	win.document.getElementById = (id) => (id === missing ? null : find(id));
	assert.throws(() => driverWin.script(win, 50), {
		message: 'The hotstring editor form is missing its fields'
	});
}
// The new row: the last chip reading the trigger, up to the element that also
// holds the replacement.
const element = (textContent, parentElement = null) => ({ textContent, parentElement, style: {} });
const outer = element(`x ty★ ${OUTPUT}`);
const row = element(`ty★ ${OUTPUT.slice(0, 12)}`, outer);
const cell = element(' ty★ ', row);
const chips = [element(' ty★ ', element(`ty★ ${OUTPUT}`)), cell, element('nope', outer)];
stageAt(200, { entries: [{ trigger: 'ty★' }], chips });
assert.deepEqual(row.style, {
	outline: `2px solid ${PERSONAL}`,
	borderRadius: '8px',
	background: 'rgba(51,140,255,0.18)'
});
assert.deepEqual([cell.style, outer.style, chips[0].parentElement.style], [{}, {}, {}]);
stageAt(200, { entries: [{ trigger: 'ty★' }], chips: [element('ty★', element('no output'))] });
stageAt(200, { entries: [{ trigger: 'ty★' }], chips: [{ textContent: null, style: {} }] });

// A page without the modal counts as closed.
for (const [at, asked] of [
	[39, []],
	[40, ['add', 'trig', 'out']]
]) {
	const win = editor();
	const find = win.document.getElementById;
	win.document.getElementById = (id) => (id === 'entry-modal' ? null : find(id));
	driverWin.script(win, at);
	assert.deepEqual(
		win.log.map(([what]) => what),
		asked
	);
}
const ready = editor();
driverWin.onReady(ready);
assert.deepEqual(ready.log, [
	['add', 0],
	['close', 'entry-modal']
]);
const overlayAt = (frame) => h.one(personal.at(frame), 'DriverWindow').props.overlay;
let cursor = overlayAt(233).props;
assert.deepEqual(cursor.waypoints, [
	{ frame: 0, x: 185, y: 210 },
	{ frame: 40, x: 25, y: 40, click: true },
	{ frame: 58, x: 110, y: 115, click: true },
	{ frame: 92, x: 220, y: 220, click: true },
	{ frame: 176, x: 325, y: 325, click: true },
	{ frame: 206, x: 445, y: 415 }
]);
assert.deepEqual(
	[cursor.frame, cursor.opacity, cursor.scale],
	[233, 1 - h.ramp(233, 222, 22), 1 / 1.2]
);
assert.throws(() => driverWin.onReady({ document: { querySelector: () => null } }), {
	message: 'The hotstring editor has no .btn-add'
});
for (const frame of [0, 5, 100, 222, 233, 244, 400]) {
	const nodes = personal.at(frame);
	const enter = Math.min(1, h.popped(frame, 4));
	const doc = h.ramp(frame, 222, 22);
	const window = placed(nodes, 760, 70);
	assert.deepEqual(
		[window.opacity, window.transform],
		[enter, `translateY(${(1 - enter) * 80}px) scale(${1 - doc * 0.05})`]
	);
	const page = placed(nodes, 120, 600);
	assert.deepEqual([page.opacity, page.transform], [doc, `translateY(${(1 - doc) * 80}px)`]);
	const typing = h.one(nodes, 'TypedText').props.typing;
	assert.equal(typing.keyframes[0].frame, 242);
	assert.equal(finalText(typing), `Great working with you all this week.\n\n${OUTPUT}`);
	assert.equal(typing.tips[0].color, PERSONAL);
	const first = Math.round((30 / 14) * (0.6 + h.random('personal-0') * 0.8));
	assert.equal(typing.keys[0], 242 + first);
	assert.equal(h.one(nodes, 'KeySounds').props.keys, typing.keys);
	assert.deepEqual(h.sfx(nodes), [
		...[40, 58, 92, 176].map((at) => ['key', at, 0.35]),
		['pop', 178, 0.3],
		...typing.expansions.map((at) => ['pop', at, undefined])
	]);
}
assert.notDeepEqual(
	h.one(personal.at(0, { fps: 60 }), 'TypedText').props.typing.keys,
	h.one(personal.at(0), 'TypedText').props.typing.keys
);

// ===========================
// ======= AiEverywhere ======
// ===========================

const AiEverywhere = scene('AiEverywhere');
const vignettes = [
	[
		'Terminal',
		'linux',
		'Linux',
		'~/ergopti $ ',
		'mono',
		'-m "fix tooltip pos ',
		'ition on multi-monitor setups"'
	],
	[
		'Visual Studio Code',
		'windows',
		'Windows',
		'12  ',
		'mono',
		"so we don't  ",
		'call the API on every keystroke'
	],
	[
		'New message — Browser',
		'macos',
		'macOS',
		null,
		'sans',
		'updated slides before  ',
		'Thursday’s review?'
	],
	[
		'Microsoft Teams',
		'windows',
		'Windows',
		null,
		'sans',
		'late, start without  ',
		'me and I’ll catch up.'
	],
	[
		'WhatsApp',
		'macos',
		'macOS',
		null,
		'sans',
		'Hope you have  ',
		'an amazing day, see you tonight!'
	]
];
const everywhere = h.render(AiEverywhere, 0);
assert.deepEqual(
	props(everywhere, 'Sequence').map((p) => [p.from, p.durationInFrames]),
	vignettes.map((_, i) => [20 + i * 88, 88])
);
vignettes.forEach(([app, os, osName, prefix, font, context, prediction], i) => {
	const at = (local) => h.all(h.render(AiEverywhere, 20 + i * 88 + local), 'Sequence')[i].children;
	const base = at(0);
	const typing = h.one(base, 'TypedText').props.typing;
	const lastKey = typing.keys.at(-1);
	const show = lastKey + 6;
	const accept = show + 26;
	assert.deepEqual(typing.keyframes.at(-1).runs.at(-1), {
		text: prediction,
		color: 'var(--family-ia)',
		at: accept
	});
	const gap = Math.max(1, Math.round((30 / 34) * (0.6 + h.random(`ai-${i}-0`) * 0.8)));
	assert.equal(typing.keys[0], 4 + gap);
	assert.equal(h.one(base, 'TypedText').props.font, font);
	assert.equal(h.one(base, 'OsWindow').props.os, os);
	assert.equal(h.one(base, 'OsWindow').props.title, app);
	assert.equal(h.text(base).includes('$') || h.text(base).includes('12  '), prefix !== null);
	if (prefix) assert.equal(h.text(h.one(base, 'OsWindow').children[0]), prefix);
	assert.ok(h.text(base).includes(`${osName}· ${app}`));
	assert.equal(h.one(base, 'KeySounds').props.keys, typing.keys);
	assert.deepEqual(h.sfx(base), [
		['chime', show, 0.12],
		['thock', accept, 0.4]
	]);
	const tip = (local) => h.one(at(local), 'TypedText').props.atCaret;
	assert.equal(tip(show - 1), null);
	assert.equal(tip(accept), null);
	const shown = tip(show + 2).props;
	assert.equal(shown.context, context, app);
	assert.equal(shown.lines.length, 3);
	assert.deepEqual(shown.lines[0], { continuation: prediction });
	assert.ok(shown.lines.every((l) => typeof l.continuation === 'string'));
	assert.deepEqual(
		[shown.active, shown.revealed, shown.opacity, shown.hint, shown.info],
		[0, 6, 0.4, 'Tab = accept', `${osName} · ${app}`]
	);
	assert.equal(tip(accept - 1).props.opacity, 1);
	for (const local of [0, 6, 12, 80, 84, 87]) {
		const enter = h.ramp(local, 0, 12);
		const leave = lerp(local, 80, 88);
		const window = placed(at(local), 250, 300);
		assert.equal(window.opacity, enter * (1 - leave));
		assert.equal(
			window.transform,
			`translateY(${(1 - enter) * 40}px) scale(${0.97 + 0.03 * enter - leave * 0.03})`
		);
		assert.equal(placed(at(local), 250, 230).opacity, enter * (1 - leave));
	}
});
const ai = h.mount(AiEverywhere);
const keysAt = (fps) => h.all(ai.at(30, { fps }), 'TypedText')[0].props.typing.keys;
assert.notDeepEqual(keysAt(30), keysAt(90));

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

console.log('video story scenes: OK');
