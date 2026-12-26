// tools/test/svelte-site/support/video-scenes-details-keys.cjs

/**
 * ==============================================================================
 * MODULE: Video Shortcut, AI And Menu Detail Cases
 * DESCRIPTION:
 * What a viewer reads on the shortcut, prediction and menu scenes of the video:
 * written lines, fonts and colours that follow data, and odd menu rows.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const h = require('./video-harness.cjs');
const { driverData, sceneStubs } = require('./video-fixtures.cjs');

/** A scene's exports over the fixture data, after `change` has edited it. */
const over = (name, change = () => {}) => {
	const fixture = driverData();
	change(fixture);
	return h.load(`scenes/${name}.tsx`, { stubs: sceneStubs(fixture) });
};

// ====================================
// ======= Shortcut slides ============
// ====================================

// A slot the Mac does not bind shows no Mac keys.
const bare = over('ShortcutActions', (d) => d.shortcuts.forEach((s) => (s.macos = null)));
for (const name of ['Teleport', 'SelectLine', 'Case', 'Color', 'Search'])
	assert.ok(!h.text(h.render(bare[`Shortcut${name}`], 0)).includes('on macOS'), name);

const slides = over('ShortcutActions');
const selectDemo = h
	.nodes(h.render(slides.ShortcutSelectLine, 0))
	.find((n) => n.children[0]?.children?.[0] === 'First draft of the plan.');
assert.deepEqual(selectDemo.props.style, {
	fontFamily: 'mono',
	fontSize: 30,
	lineHeight: 1.7,
	color: '#ddd'
});
assert.deepEqual(
	h.byText(h.render(slides.ShortcutCase, 0), 'meeting notes q4 roadmap').props.style,
	{ fontFamily: 'mono', fontSize: 38, background: 'rgba(49,190,255,0.35)', color: '#fff' }
);
const search = h.render(slides.ShortcutSearch, 200);
const demo = h.nodes(search).find((n) => n.children[0]?.type === 'OsWindow');
assert.deepEqual(demo.props.style, { width: 860 });
assert.deepEqual(h.all(search, 'OsWindow')[0].children[0].props.style, {
	fontFamily: 'mono',
	fontSize: 32,
	color: '#eee'
});
assert.deepEqual(h.byText(search, 'search: best ergonomic keyboard').props.style, {
	margin: '12px 16px',
	padding: '8px 18px',
	borderRadius: 18,
	background: '#35363a',
	fontSize: 20,
	color: '#ddd',
	fontFamily: 'mono'
});
assert.deepEqual(h.styled(search, (s) => s.color === '#8ab4f8').map(h.text), [
	'The 10 best ergonomic keyboards of the year',
	'Split keyboards: a buyer’s guide',
	'Ergonomic keyboard layouts compared'
]);

// ====================================
// ======= AiPredictions ==============
// ====================================

// A fourth prediction, when the driver asks for it, is written like the others.
const { AiPredictions } = over('AiPredictions', (d) => (d.facts.llm.numPredictions = 4));
const typing = h.one(h.render(AiPredictions, 0), 'TypedText').props.typing;
const shownAt = typing.keys.at(-1) + 15;
const tip = h.one(h.render(AiPredictions, shownAt), 'TypedText').props.atCaret;
assert.deepEqual(
	tip.props.lines,
	[
		'last year’s roadmap, with a bigger budget.',
		'the work we shipped in the spring.',
		'what the design team is exploring.',
		'the migration planned for Q3.'
	].map((continuation) => ({ correction: 'parallel to ', continuation }))
);
assert.equal(typing.keyframes.at(-1).runs.at(-1).color, 'var(--family-ia)');

// ====================================
// ======= Extreme hotstrings =========
// ====================================

const { ExtremeHotstrings } = over('ExtremeHotstrings', (d) => {
	d.bestOf = [{ trigger: 'x★', output: 'abcdefghij', ratio: 5, color: '#123456' }];
});
assert.deepEqual(h.byText(h.render(ExtremeHotstrings, 60), 'x★').props.style, {
	fontFamily: 'mono',
	fontSize: 38,
	color: '#123456',
	minWidth: 150
});

// ====================================
// ======= Menu =======================
// ====================================

const menuScene = (menu) => over('Menu', (d) => (d.menu = menu)).Menu;
const about = { id: 'about', label: 'About' };
assert.throws(() => h.render(menuScene([]), 0), { message: 'The menu has no about row' });
// Nothing but settings: the menu opens and no row is visited.
assert.equal(h.sfx(h.render(menuScene([about]), 200)).length, 2);

const odd = menuScene([
	{ id: 'icon', label: '⚡ Fast' },
	{ id: '---' },
	{ id: 'two', label: '⚙️ first\nsecond' },
	{ id: '---' },
	{
		id: 'kids',
		label: 'Kids',
		children: [
			{ type: 'section_header', label: 'Head' },
			{ type: 'runtime', label: 'Keep {12} and a ↳ b' }
		]
	},
	about
]);
const panel = h.styled(h.render(odd, 200), (s) => s.width === 460)[0];
const rows = panel.children.filter((n) => n.props.style.gap === 12);
assert.deepEqual(rows[0].children.map(h.text), ['⚡', 'Fast']);
// A label on two lines keeps both of them.
assert.deepEqual(rows[1].children.map(h.text).slice(0, 2), ['', '⚙️ first\nsecond']);
const separators = panel.children.filter((n) => n.props.style.height === 1);
assert.equal(separators.length, 2);
assert.equal(new Set(separators.map((n) => n.key)).size, 2, 'sibling keys are unique');
// The cursor reaches the submenu row after two leaves of 11 frames.
const submenu = h.styled(h.render(odd, 100), (s) => s.width === 520)[0];
assert.equal(submenu.children[0].props.style.letterSpacing, '0.08em');
assert.equal(h.text(submenu.children[1]), 'Keep … and a ↳ b');
