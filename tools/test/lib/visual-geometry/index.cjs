// tools/test/lib/visual-geometry/index.cjs

/**
 * ==============================================================================
 * MODULE: Visual Geometry
 * DESCRIPTION:
 * The rules of the visual geometry gate and their limits, and the source they
 * run from inside a page (page/*.js). Every limit is relative to the text it
 * concerns, so one value holds at every zoom; the two absolute ones are the
 * rounding of a layout engine, not a tolerance.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { wordsFor } = require('./words.cjs');

const LIMITS = Object.freeze({
	/** Pixels under which two edges are one: subpixel layout rounds each side once. */
	EDGE_PX: 1.5,
	/** Pixels under which two sizes are one. */
	LOOK_PX: 0.6,
	/** A drawn box further than this from its column's edge is placed there on purpose. */
	MAX_BOX_SHIFT_EM: 3,
	/** A text further than this from its column's edge is indented on purpose. */
	MAX_TEXT_SHIFT_EM: 0.8,
	/** Share of the text size two middles may differ by before the eye sees it. */
	LEVEL_EM: 0.18,
	/** Tallest icon judged against the text beside it. */
	ICON_EM: 2.5,
	/** Furthest a part stands from the one it is read with. */
	NEIGHBOUR_EM: 2,
	/** Widest control that is a mark (« i », an icon) rather than a labelled button. */
	MARK_EM: 3.5,
	/** Tallest drawn box that is a bar of one line. */
	BAR_EM: 5,
	/** Most a bar's rooms above and below its line may differ by: each is rounded once. */
	MIDDLE_PX: 2,
	/** Height a choice's target keeps (theme.css, --theme-target-min). */
	TARGET_REM: 2.75,
	/** Items a run needs before its gaps can be uneven. */
	RUN_LENGTH: 3,
	/** Narrowest drawn box that is a card. */
	CARD_EM: 9,
	/** A grid of more rows is a catalogue: its last row falls where its count falls. */
	FEW_ROWS: 3,
	/** Narrowest useful card column. */
	CARD_MIN_EM: 15,
	/** Room a card may keep at its foot beyond the room at its head. */
	FOOT_EM: 1.25,
	/** The same for a closed disclosure, which holds one line. */
	CLOSED_FOOT_EM: 0.35,
	/** Least share of its height a card beside another one fills. */
	HALF_FULL: 0.5,
	/** Least empty height that shows as a hole. */
	EMPTY_EM: 6,
	/** Narrowest place where a lone part looks left behind at one side. */
	WIDE_EM: 40,
	/** Least share of that place left empty after it. */
	LONE_SHARE: 0.4,
	/** Least contrast of a button's fill with its ground that makes it a main action (WCAG 1.4.11). */
	MAIN_CONTRAST: 3,
	/** Lowest picture that is a drawing rather than an icon or a line. */
	DRAWING_EM: 5,
	/** Least room between a text and the side of the box around it. */
	TEXT_ROOM_EM: 0.15,
	/** A text of this many lines or more needs a column of NARROW_CHARACTERS. */
	NARROW_LINES: 5,
	NARROW_CHARACTERS: 14,
	/** Largest ratio between two sizes that were meant to be one. */
	NEAR_RATIO: 1.2,
	/** Largest ratio between two radii of one shape. */
	SAME_SHAPE: 2
});

/** Selectors the rules share. */
const SELECTORS = Object.freeze({
	/** Boxes composed in two dimensions, judged from outside only. */
	DRAWINGS: 'svg, canvas, img, picture, video, iframe, [role="img"], .keyviz, math',
	CONTROLS:
		'button, input, select, textarea, summary, [role="button"], [role="switch"], [role="checkbox"], [role="radio"]',
	TOGGLES: 'input[type="radio"], input[type="checkbox"]'
});

const RULES = Object.freeze([
	'shared-edge',
	'row-middle',
	'lone-control',
	'uneven-gap',
	'uneven-padding',
	'empty-room',
	'off-middle',
	'loose-choices',
	'cut-word',
	'tight-text',
	'narrow-column',
	'two-looks',
	'half-empty',
	'orphan-card',
	'figure-line',
	'table-column',
	'lone-group',
	'idle-control',
	'former-name',
	'figure-sum',
	'figure-source'
]);

const PAGE_FILES = Object.freeze([
	'model',
	'shared-edge',
	'rows',
	'spacing',
	'middle',
	'text',
	'kinds',
	'cards',
	'tables',
	'alone',
	'words',
	'report'
]);

/** Sets up the page's side before its files run; receives plain data only. */
const OPENING = `window.__visualGeometry = {
	rules: {},
	words: ${JSON.stringify(wordsFor(['fr', 'en', 'de']))},
	limits: ${JSON.stringify(LIMITS)},
	selectors: {
		...${JSON.stringify(SELECTORS)},
		/** Classes that say a state, not a kind. */
		STATE: /^(is-|has-)|^(active|selected|open|current|on|off|disabled|hidden|expanded|checked)$/,
		/** A number with its sign, separators and a short unit. */
		FIGURE: /^[+\\-−–±≈~<>]?\\s*\\d[\\d\\s\\u202f\\u00a0.,’']*\\s*(%|‰|[a-zµ°/]{1,4}|[×x])?$/i
	},
	px: (size) => (Math.round(size * 10) / 10) + ' px'
};`;

/** The rules as one script, built once. */
const PAGE_SOURCE = [
	OPENING,
	...PAGE_FILES.map((name) => fs.readFileSync(path.join(__dirname, 'page', name + '.js'), 'utf8'))
].join('\n');

/**
 * Measures the document of a page or a frame.
 * @param {object} frame - A Playwright page or frame.
 * @param {readonly string[]} [rules] - The rules to run.
 * @returns {Promise<{found: object[], excuses: object[]}>}
 */
async function measureGeometry(frame, rules = RULES) {
	return frame.evaluate(
		`(() => { ${PAGE_SOURCE}\nreturn window.__visualGeometry.run(${JSON.stringify(rules)}); })()`
	);
}

module.exports = { LIMITS, RULES, measureGeometry };
