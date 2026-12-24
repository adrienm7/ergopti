// tools/test/support/video-scenes-story-writing.cjs

/**
 * ==============================================================================
 * MODULE: Video Writing Scene Cases
 * DESCRIPTION:
 * The personal hotstrings and AI everywhere scenes of the video.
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

const finalText = (typing) =>
	typing.keyframes
		.at(-1)
		.runs.map((r) => r.text)
		.join('');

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
