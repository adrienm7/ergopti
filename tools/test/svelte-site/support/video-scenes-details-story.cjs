// tools/test/svelte-site/support/video-scenes-details-story.cjs

/**
 * ==============================================================================
 * MODULE: Video Story Scene Detail Cases
 * DESCRIPTION:
 * What a viewer reads on the story scenes of the video: lit entries, written
 * cards, blinking and fading parts, and the rhythm of the typed text.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./video-harness.cjs');
const { data, stubs, scene } = require('./video-story-scene.cjs');

/** The background of the one entry whose border is lit in `accent`. */
const litBackground = (tree, accent) =>
	h
		.styled(tree, (s) => s.border === `1px solid ${accent}` && s.borderRadius === 14)
		.map((n) => n.props.style.background);

// ====================================
// ======= Lit entries ================
// ====================================

assert.deepEqual(litBackground(h.render(scene('AiActions'), 40), 'var(--family-ia)'), [
	'color-mix(in srgb, var(--family-ia) 22%, transparent)'
]);
for (const name of ['Metrics', 'ScreenTime'])
	assert.deepEqual(
		litBackground(h.render(scene(name), 0), '#00bfa5'),
		['color-mix(in srgb, #00bfa5 26%, transparent)'],
		name
	);

// ====================================
// ======= AiEverywhere ===============
// ====================================

const AiEverywhere = scene('AiEverywhere');
/** The first vignette at a frame of its own clock. */
const vignette = (local) => h.all(h.render(AiEverywhere, 20 + local), 'Sequence')[0].children;
const opening = vignette(0);
const show = h.one(opening, 'TypedText').props.typing.keys.at(-1) + 6;
// The tooltip is mounted from its first frame, still fully transparent.
assert.equal(h.one(vignette(show), 'TypedText').props.atCaret?.props.opacity, 0);
// Each vignette has its own typing rhythm, drawn from its own seed. It shows
// from 60 fps: at 30 fps every gap of this typing speed rounds to one frame.
const rhythm = stubs['../components/Typewriter'].compileTyping(
	[{ type: 'git commit -m "fix tooltip pos', cps: 34 }],
	60,
	4,
	'ai-0'
).keys;
const faster = h.all(h.mount(AiEverywhere).at(20, { fps: 60 }), 'TypedText')[0].props.typing;
assert.deepEqual(faster.keys.slice(0, rhythm.length), rhythm);
const window_ = h.one(opening, 'OsWindow');
assert.deepEqual(window_.props.bodyStyle, { padding: '48px 56px', background: '#0c0c0c' });
assert.deepEqual(window_.children[0].props.style, {
	fontFamily: 'mono',
	fontSize: 38,
	color: '#5ad16a'
});

// ====================================
// ======= PersonalHotstrings =========
// ====================================

const personal = h.one(h.render(scene('PersonalHotstrings'), 0), 'TypedText').props.typing;
assert.deepEqual(
	personal.keys,
	stubs['../components/Typewriter'].compileTyping(
		[
			{ type: 'Great working with you all this week.\n\n' },
			{ hotstring: 'ty★', demo: { output: 'x', color: 'x' } }
		],
		30,
		242,
		'personal'
	).keys
);

// ====================================
// ======= Privacy cards ==============
// ====================================

assert.deepEqual(
	h
		.styled(h.render(scene('Private'), 200), (s) => s.padding === '30px 32px')
		.map((card) => card.children.map(h.text)),
	[
		[
			'🔒',
			'Local by default',
			'Typing, hotstrings and metrics never leave your machine. AI runs locally, or through the API you pick.'
		],
		['🚫', 'No telemetry', 'No account, no tracking, no “anonymous statistics”.'],
		['🙈', 'Passwords ignored', 'Secure fields are never captured or logged.'],
		['🔑', 'Encrypted API keys', 'Optional remote models use keys encrypted by the OS.'],
		['🗄️', 'Your data', 'Metrics live in a local SQLite file you can read or delete.'],
		['👁️', 'Open source', 'Anyone can check what the driver really does.']
	]
);

// ====================================
// ======= Tap-holds ==================
// ====================================

const TapHolds = scene('TapHolds');
const principle = h.render(TapHolds, 0);
for (const [kind, color] of [
	['TAP', 'var(--accent-cyan)'],
	['HOLD', 'var(--accent-blue)']
])
	assert.deepEqual(h.byText(principle, kind).props.style, {
		fontSize: 18,
		letterSpacing: '0.14em',
		fontWeight: 800,
		color
	});

// The principle fades out while the grid of keys fades in.
for (const frame of [172, 180, 185]) {
	const toB = h.ramp(frame, 172, 14);
	const faded = h
		.nodes(h.render(TapHolds, frame))
		.filter((n) => Object.keys(n.props.style ?? {}).join() === 'opacity');
	assert.deepEqual(
		faded.map((n) => [n.props.style.opacity, h.all(n.children, 'Keycap').length > 0]),
		[
			[1 - toB, true],
			[toB, true]
		],
		`crossfade ${frame}`
	);
}

// Each key of the grid rises in turn.
const grid = h
	.nodes(h.render(TapHolds, 200))
	.filter((n) => n.children.some((c) => c.type === 'Keycap' && c.props.height === 110));
assert.ok(grid.length > 1);
grid.forEach((column, i) => {
	const p = Math.min(1, h.popped(200, 190 + i * 4));
	assert.deepEqual(column.props.style, {
		display: 'flex',
		flexDirection: 'column',
		alignItems: 'center',
		gap: 14,
		opacity: p,
		transform: `translateY(${(1 - p) * 40}px)`
	});
});

// ====================================
// ======= Shortcuts and Real =========
// ====================================

assert.deepEqual(
	h.byText(h.render(scene('Shortcuts'), 60), data.shortcuts[0].windows).props.style,
	{ fontFamily: 'mono', fontSize: 24, color: 'var(--accent-blue)', minWidth: 120 }
);
