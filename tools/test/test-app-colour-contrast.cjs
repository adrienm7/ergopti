// tools/test/test-app-colour-contrast.cjs

/**
 * ==============================================================================
 * MODULE: App Colour Contrast Gate
 * DESCRIPTION:
 * Holds the colours of Ergopti Studio's figures (theme.css « Chart look ») and
 * of the metrics dashboards (« Metrics look ») to the contrasts they were
 * chosen for, in the light and the dark theme.
 *
 * ROOT CAUSE ENCODED:
 * 1. The heatmap ramp's light end was 1.16:1 (light) and 1.11:1 (dark)
 *    against the surface, and each key's border was the surface itself, so a
 *    key worth zero had no visible shape (WCAG 1.4.11). Every key now wears a
 *    1 px edge of the ramp's hue: at least 3:1 against the surface and against
 *    the light end, and the heatmap's key rule must draw it.
 * 2. The fingering editor's four finger tints (30 % of the system red,
 *    orange, green and blue in the surface) were within 7.7 ΔE of each other
 *    and 1.3:1 against the surface. The fingers now take the categorical hues
 *    of the chart look in their fixed order from the pinky, as their keys'
 *    edges: each adjacent pair at least 15 ΔE apart (OKLab ×100, normal
 *    vision), the printed finger at 4.5:1 on its key's tint.
 * 3. The metrics dashboards' muted text (units, help, table headers) was the
 *    system tertiary grey, 3.3:1 to 3.6:1 in light: it must reach 4.5:1 on
 *    the page, the panels and the table headers in both themes.
 * 4. The score settings' section icons and edges took the chart hues (2.2:1
 *    to 2.97:1 in light): each section now takes its theme.css « Marks »
 *    token, at least 3:1 on every surface of both themes.
 * 5. The apps dashboard's neutral productivity score was the tertiary grey,
 *    2.8:1 on its tinted card in light: it takes the muted metrics text and
 *    must reach 4.5:1 on its badge, on the card, on the page, in both themes.
 * 6. Once every page told the browser it has a dark appearance, the drop-down
 *    lists a page left to the browser turned grey, their text at 5.3:1: the
 *    trainer, the Try page and the first-run window. Only the full scan of the
 *    site saw it, hours after the push. A page showing a list gives it both its
 *    colours.
 * The dataviz palette validator's run (colour-blind separation included) is
 * recorded in docs/audits/accessibility/README.md.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const postcss = require('postcss');
const { shared } = require('../lib/paths.cjs');

// The generated colour scale first: theme.css maps its dialog look onto it.
const THEME =
	fs.readFileSync(shared('ui', '_generated', 'theme_scale.css'), 'utf8') +
	fs.readFileSync(shared('ui', 'theme.css'), 'utf8');
const STUDIO_CSS = fs.readFileSync(shared('ui', 'layout_analysis', 'style.css'), 'utf8');
const KEYVIZ_BOARD_CSS = fs.readFileSync(
	shared('ui', 'layout_analysis', 'board', 'keyviz_board.css'),
	'utf8'
);
const FINGERING_CSS = fs.readFileSync(
	shared('ui', 'layout_analysis', 'fingering_editor.css'),
	'utf8'
);
// WCAG 1.4.11 (non-text) and 1.4.3 (text) floors.
const NON_TEXT_CONTRAST = 3;
const TEXT_CONTRAST = 4.5;
// WCAG 1.4.6 (enhanced text).
const ENHANCED_CONTRAST = 7;
// The dataviz validator's normal-vision floor between neighbouring categories.
const NORMAL_VISION_DELTA_E = 15;
// The share of the finger's hue in its key's tint (fingering_editor.css).
const TINT_SHARE = 0.22;
const FINGER_ORDER = [
	['lp', 'rp'],
	['lr', 'rr'],
	['lm', 'rm'],
	['li', 'ri']
];

/** The declarations of the first CSS block whose selector starts the given text. */
function block(css, selector) {
	const start = css.indexOf(selector + ' {');
	assert.ok(start >= 0, 'No block ' + selector);
	return css.slice(start, css.indexOf('}', start));
}

/** A custom property's value in a block of declarations. */
function token(declarations, name) {
	const match = declarations.match(new RegExp('--' + name + ':\\s*([^;]+);'));
	assert.ok(match, 'No --' + name);
	return match[1].trim();
}

/** The chart look's tokens of one theme, the surface and text resolved. */
function theme(dark) {
	const scale = dark ? block(THEME, ":root[data-theme='dark']") : THEME;
	return {
		surface: token(scale, 'scale-card'),
		text: token(scale, 'scale-strong'),
		low: token(scale, 'scale-chart-ramp-low'),
		edge: token(scale, 'scale-chart-ramp-edge'),
		cats: [1, 2, 3, 4].map((n) => token(scale, 'scale-chart-cat-' + n))
	};
}

function channels(hex) {
	assert.match(hex, /^#[0-9a-f]{6}$/, 'A six-digit colour: ' + hex);
	return [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
}

const linear = (v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
const gamma = (v) => (v <= 0.0031308 ? 12.92 * v : 1.055 * v ** (1 / 2.4) - 0.055);

function luminance(rgb) {
	const [r, g, b] = rgb.map(linear);
	return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

function contrast(a, b) {
	const [x, y] = [luminance(a), luminance(b)].sort((p, q) => q - p);
	return (x + 0.05) / (y + 0.05);
}

/** sRGB (0..1) to OKLab. */
function oklab(rgb) {
	const [r, g, b] = rgb.map(linear);
	const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
	const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
	const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
	return [
		0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
		0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
	];
}

/** OKLab back to sRGB (0..1), as color-mix(in oklab) paints it. */
function fromOklab([L, A, B]) {
	const l = (L + 0.3963377774 * A + 0.2158037573 * B) ** 3;
	const m = (L - 0.1055613458 * A - 0.0638541728 * B) ** 3;
	const s = (L - 0.0894841775 * A - 1.291485548 * B) ** 3;
	return [
		4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
		-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
		-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s
	].map((v) => Math.min(1, Math.max(0, gamma(v))));
}

const deltaE = (a, b) => 100 * Math.hypot(...oklab(a).map((value, i) => value - oklab(b)[i]));

// 1/ The heatmap keys' edge
for (const dark of [false, true]) {
	const mode = dark ? 'dark' : 'light';
	const t = theme(dark);
	const edge = channels(t.edge);
	assert.ok(
		contrast(edge, channels(t.surface)) >= NON_TEXT_CONTRAST,
		mode + ': the key edge must stand out of the surface'
	);
	assert.ok(
		contrast(edge, channels(t.low)) >= NON_TEXT_CONTRAST,
		mode + ': the key edge must stand out of the ramp light end'
	);
}
assert.match(
	block(KEYVIZ_BOARD_CSS, '.keyviz-root .keyviz-key.la-heat'),
	/--keyviz-key-border:\s*var\(--theme-chart-ramp-edge\)/,
	'The heat key draws its edge'
);
assert.match(
	block(STUDIO_CSS, '.la-heatmap .keyviz-key:is(.la-key-more, .la-key-less, .la-key-same)'),
	/--keyviz-key-border:\s*var\(--la-heat-edge\)/,
	'The difference key draws its edge'
);
assert.equal(token(STUDIO_CSS, 'la-heat-edge'), 'var(--theme-chart-ramp-edge)');

// 2/ The fingering editor's finger hues, on keyviz's finger classes
['pinky', 'ring', 'middle', 'index'].forEach((finger, i) => {
	const rule = block(FINGERING_CSS, `.la-fingering-map .keyviz-finger-${finger}`);
	assert.equal(
		token(rule, 'la-finger'),
		`var(--theme-chart-cat-${i + 1})`,
		FINGER_ORDER[i].join('/') + ' hue'
	);
});
const tint = block(FINGERING_CSS, '.la-fingering-map .keyviz-key:not(.keyviz-pressed) .keyviz-cap');
assert.ok(
	tint.includes(`color-mix(in oklab, var(--la-finger, var(--theme-surface)) ${TINT_SHARE * 100}%`),
	'The key tint mixes the finger hue at the share this gate measures'
);
assert.match(tint, /stroke: var\(--la-finger/, 'The finger hue is the key edge');
for (const dark of [false, true]) {
	const mode = dark ? 'dark' : 'light';
	const t = theme(dark);
	const cats = t.cats.map(channels);
	for (let i = 1; i < cats.length; i++)
		assert.ok(
			deltaE(cats[i - 1], cats[i]) >= NORMAL_VISION_DELTA_E,
			`${mode}: fingers ${i} and ${i + 1} must be told apart`
		);
	const surface = oklab(channels(t.surface));
	for (const cat of cats) {
		const hue = oklab(cat);
		const painted = fromOklab(hue.map((v, j) => v * TINT_SHARE + surface[j] * (1 - TINT_SHARE)));
		assert.ok(
			contrast(channels(t.text), painted) >= TEXT_CONTRAST,
			`${mode}: the printed finger must be readable on its key`
		);
	}
}

/**
 * A token's colour, following var() references through a page's own
 * custom properties first, then through the theme (or the given one).
 */
function resolve(value, local = '', source = THEME) {
	const ref = value.match(/^var\(--([a-z0-9-]+)\)$/);
	if (!ref) return value;
	const own = local.match(new RegExp('--' + ref[1] + ':\\s*([^;]+);'));
	return resolve(own ? own[1].trim() : token(source, ref[1]), local, source);
}
// The dark values of the scale first: what a page reads on a dark system.
const DARK_THEME = block(THEME, ":root[data-theme='dark']") + THEME;
// 4/ The onboarding and the download window (a11y-cvd-2026-11-18)
const ONBOARDING_CSS = fs.readFileSync(shared('ui', 'onboarding', 'style.css'), 'utf8');
// A page may alias a theme colour as its own custom property (the onboarding pins
// its accent to the light blue): the measured colour is the one the alias names.
const PAGE_TOKENS = [...ONBOARDING_CSS.matchAll(/(?:^|\n):root \{([^}]*)\}/g)]
	.map((m) => m[1])
	.join('\n');
/** A plain property's value in a block of declarations. */
function prop(declarations, name) {
	const match = declarations.match(new RegExp('(?:^|[\\s;{])' + name + ':\\s*([^;]+);'));
	assert.ok(match, 'No ' + name);
	return match[1].trim();
}
/** A colour of a stylesheet, its var() resolved through the theme; rgba() composed on a ground. */
function paint(value, ground, source = THEME) {
	const spelled = value.replace(/var\(--([a-z0-9-]+-rgb)\)/, (_, name) => token(source, name));
	const rgba = spelled.match(/^rgba\((\d+),\s*(\d+),\s*(\d+),\s*([\d.]+)\)$/);
	if (rgba) {
		const alpha = Number(rgba[4]);
		return [1, 2, 3].map((i, j) => (Number(rgba[i]) / 255) * alpha + ground[j] * (1 - alpha));
	}
	return channels(resolve(value, PAGE_TOKENS, source));
}
const readable = (fg, bg, what) =>
	assert.ok(contrast(fg, bg) >= TEXT_CONTRAST, what + ': ' + contrast(fg, bg).toFixed(2) + ':1');
/** The page ground: the body block that sets one (an earlier « html, body » sets sizes only). */
function ground(css, source) {
	for (const match of css.matchAll(/(?:^|\n)body \{([^}]*)\}/g))
		if (/background:/.test(match[1])) return paint(prop(match[1], 'background'), undefined, source);
	assert.fail('No body background');
}
const page = ground(ONBOARDING_CSS);
const white = channels('#ffffff');
// The hints were #888 (3.3:1), the filled button white on the system blue (4.0:1), the
// chosen language, answer and separators that blue (3.5:1 to 4.0:1).
readable(paint(prop(block(ONBOARDING_CSS, '.hint'), 'color')), page, 'onboarding hint');
readable(white, paint(prop(block(ONBOARDING_CSS, '.primary'), 'background')), 'onboarding button');
readable(
	paint(prop(block(ONBOARDING_CSS, '.lang-item.selected .lang-name'), 'color')),
	paint(prop(block(ONBOARDING_CSS, '.lang-item.selected'), 'background')),
	'chosen language'
);
readable(
	paint(
		prop(block(ONBOARDING_CSS, ".radio-card input[type='radio']:checked + .radio-label"), 'color')
	),
	white,
	'chosen answer'
);
readable(paint(prop(block(ONBOARDING_CSS, '.value-separator'), 'color')), white, 'separator');
for (const state of ['register-ok', 'register-err'])
	readable(paint(prop(block(ONBOARDING_CSS, '.register-status.' + state), 'color')), page, state);
// The step dots told done, current and to come by hue alone (1.4:1 and 2.0:1): each
// state has its own shape, and every mark holds 3:1 on the page.
const dot = block(ONBOARDING_CSS, '.step-dot');
const active = block(ONBOARDING_CSS, '.step-dot.active');
const done = block(ONBOARDING_CSS, '.step-dot.done');
assert.equal(prop(dot, 'background'), 'transparent', 'a step to come is a ring');
assert.notEqual(prop(active, 'width'), prop(dot, 'width'), 'the current step is wider');
for (const [what, colour] of [
	['ring', prop(dot, 'border').split(/\s+/).pop()],
	['current', prop(active, 'background')],
	['done', prop(done, 'background')]
])
	assert.ok(
		contrast(paint(colour), page) >= NON_TEXT_CONTRAST,
		'step dot ' + what + ' must stand out of the page'
	);
// The windows that were always dark or always light follow the system
// (maintainer, 2026-12-22; test-shared-ui-theme.cjs keeps a page from pinning one). Their small texts and buttons keep the enhanced
// contrast (WCAG 1.4.6) in both appearances: the statistics were #888 (4.4:1), Cancel 4.1:1
// on its wash, the empty release list #555 (2.3:1) and the release footer #666.
const FOLLOWING_WINDOWS = {
	download_window: ['.model', '.subtitle', '.stats', '.detail-line', '.pct.error', '.btn-cancel'],
	changelog: [
		'.release-list-empty',
		'.release-body .release-footer p',
		'.empty-notes',
		'.btn-github'
	],
	token_prompt: ['.link-section', '.instruction', '.btn-validate:hover'],
	numeric_prompt: ['.prompt-hint', '.range-hint', '.error', 'button', '.save-button:hover'],
	model_browser: ['.chip', '.chip.default', '.btn-use'],
	paths_editor: ['.subtitle', '.tag-default', '.tag-modified', '.btn-browse'],
	personal_info_editor: ['.cancel', '.save'],
	release_notes: ['.empty-notes'],
	onboarding: [
		'.hint',
		'.primary',
		'.secondary',
		'.register-status.register-ok',
		'.register-status.register-err'
	]
};
const APPEARANCES = [THEME, DARK_THEME];
for (const [id, selectors] of Object.entries(FOLLOWING_WINDOWS)) {
	const css = fs.readFileSync(shared('ui', id, 'style.css'), 'utf8');
	const own = [...css.matchAll(/(?:^|\n):root \{([^}]*)\}/g)].map((m) => m[1]).join('\n');
	for (const source of APPEARANCES) {
		const windowGround = ground(css, own + source);
		for (const selector of selectors) {
			const rule = block(css, '\n' + selector);
			// A hover rule sets its background and keeps the text of the button's own rule.
			const text = /\bcolor:/.test(rule)
				? rule
				: block(css, '\n' + selector.replace(/:hover$/, ''));
			const back = /background:/.test(rule)
				? paint(prop(rule, 'background'), windowGround, own + source)
				: windowGround;
			const ratio = contrast(paint(prop(text, 'color'), windowGround, own + source), back);
			const mode = source === THEME ? 'light' : 'dark';
			assert.ok(ratio >= ENHANCED_CONTRAST, `${mode} ${id} ${selector}: ${ratio.toFixed(2)}:1`);
		}
	}
}

// A field's example text: the browsers' own grey was 2.4:1 to 4.6:1, and axe does
// not measure it. It is readable on every surface a field can have.
{
	const example = prop(block(THEME, ':where(input, textarea)::placeholder'), 'color');
	for (const source of APPEARANCES)
		for (const surface of ['canvas', 'panel', 'card', 'inset', 'raised']) {
			const back = channels(token(source, 'scale-' + surface));
			const ratio = contrast(paint(example, undefined, source), back);
			assert.ok(ratio >= ENHANCED_CONTRAST, `example text on ${surface}: ${ratio.toFixed(2)}:1`);
		}
}

// The colour-blind setting under high contrast: that look's green and red won
// over the blue and orange pair in a light appearance, the two hues the setting
// exists to avoid.
{
	const pair = block(THEME, ":root[data-a11y-contrast='high'][data-a11y-colors='cvd']");
	const [good, bad] = ['good', 'bad'].map((name) => channels(token(pair, `theme-${name}-text`)));
	assert.ok(good[2] > good[0] && bad[0] > bad[2], 'a better value is blue, a worse one orange');
	for (const colour of [good, bad])
		assert.ok(contrast(colour, channels('#000000')) >= ENHANCED_CONTRAST, 'on black');
}

// 5/ The score settings' section marks (studio-section-marks): the sections'
// icons and edges took the chart hues, whose orange and yellow fell to 2.2:1 on
// the light surfaces; each now holds 3:1 on every surface of both themes.
/**
 * A theme colour in one mode: the light value is the token's first one, the dark
 * value that of the first « :root[data-theme='dark'] » block that sets it.
 */
function themeColour(name, dark) {
	const full = (hex) => hex.replace(/^#(.)(.)(.)$/, '#$1$1$2$2$3$3');
	if (!dark) return full(resolve(token(THEME, name)));
	for (const match of THEME.matchAll(/:root\[data-theme='dark'\] \{([^}]*)\}/g))
		if (match[1].includes('--' + name + ':')) return themeColourOf(token(match[1], name), true);
	// Not redeclared for dark: the light declaration applies, and the tokens it
	// reads resolve in the dark appearance, as the browser resolves them.
	return themeColourOf(token(THEME, name), true);
}

/** A declared value's painted colour: a reference resolves in the given appearance. */
function themeColourOf(value, dark) {
	const ref = value.match(/^var\(--([a-z0-9-]+)\)$/);
	if (ref) return themeColour(ref[1], dark);
	return value.replace(/^#(.)(.)(.)$/, '#$1$1$2$2$3$3');
}
const SURFACES = ['theme-surface', 'theme-surface-2', 'theme-bg'];
for (const dark of [false, true]) {
	const mode = dark ? 'dark' : 'light';
	for (let n = 1; n <= 6; n++) {
		// The section's accent, through the page's own alias (--la-cat-<n>) to a theme token.
		let value = token(block(STUDIO_CSS, '.la-accent-' + n), 'la-section-accent');
		const alias = value.match(/^var\(--(la-[a-z0-9-]+)\)$/);
		if (alias) value = token(STUDIO_CSS, alias[1]);
		const name = value.match(/^var\(--(theme-[a-z0-9-]+)\)$/)[1];
		const colour = channels(themeColour(name, dark));
		for (const surface of SURFACES) {
			const ratio = contrast(colour, channels(themeColour(surface, dark)));
			assert.ok(
				ratio >= NON_TEXT_CONTRAST,
				`${mode}: settings section ${n} (${name}) must hold 3:1 on ${surface}: ${ratio.toFixed(2)}:1`
			);
		}
	}
}

// 6/ The apps dashboard's neutral productivity score (a11y-score-badge-2026-11-21)
// The badge of a score near zero was the system tertiary grey, 2.8:1 on the
// tinted productivity card in light; axe could measure it once the card's
// layout left the badge unobscured (Chromium on Linux).
const APPS_CSS = fs.readFileSync(shared('ui', 'metrics_apps', 'style.css'), 'utf8');
const APPS_DARK = APPS_CSS.slice(APPS_CSS.indexOf('@media (prefers-color-scheme: dark)'));
/** A wash « rgba(var(--scale-<role>-rgb), <alpha or var(--own)>) » painted on a ground. */
function washed(value, own, ground, dark) {
	const wash = value.match(
		/^rgba\(var\(--(scale-[a-z-]+)-rgb\), (?:var\(--([a-z-]+)\)|([\d.]+))\)$/
	);
	assert.ok(wash, 'not a wash of the colour scale: ' + value);
	const alpha = Number(wash[3] ?? token(own, wash[2]));
	const hue = channels(themeColour(wash[1], dark));
	return hue.map((v, i) => v * alpha + ground[i] * (1 - alpha));
}
for (const dark of [false, true]) {
	const mode = dark ? 'dark' : 'light';
	const light = block(APPS_CSS, ':root');
	// The dark appearance's own declarations are read first.
	const own = (dark ? block(APPS_DARK, ':root') : '') + light;
	const card = washed(
		token(light, 'hs-bg'),
		own,
		channels(themeColour('theme-metrics-bg', dark)),
		dark
	);
	const badge = washed(token(light, 'score-neutral-bg'), own, card, dark);
	assert.equal(token(light, 'score-neutral-color'), 'var(--text-muted)');
	assert.equal(token(light, 'text-muted'), 'var(--theme-metrics-text-muted)');
	readable(
		channels(themeColour('theme-metrics-text-muted', dark)),
		badge,
		mode + ': neutral productivity score'
	);
}

// 7/ The shared text tokens at the AAA floor (a11y-aaa-2026-11-24)
// WCAG 2.2 AAA asks 7:1 of text (1.4.6): the accent was 5.8:1 under white
// text, the secondary and muted greys 4.5:1 to 6:1, the dialog and status
// colours 5.1:1 to 6.5:1. Each shared text token must hold 7:1 on every
// ground it is read on, in both themes; the browser scan measures the pages.
const TEXT_ON_GROUNDS = [
	['theme-text', SURFACES],
	['theme-sub', SURFACES],
	['theme-accent', SURFACES],
	['theme-dialog-muted', ['theme-dialog-background', 'theme-dialog-panel']],
	['theme-dialog-ok', ['theme-dialog-background', 'theme-dialog-panel']],
	['theme-dialog-fail', ['theme-dialog-background', 'theme-dialog-panel']],
	...['theme-metrics-text', 'theme-metrics-text-muted'].map((text) => [
		text,
		['bg', 'panel', 'th-bg', 'th-hover', 'td-hover'].map((ground) => 'theme-metrics-' + ground)
	]),
	['theme-good-text', ['theme-surface', 'theme-surface-2']],
	['theme-bad-text', ['theme-surface', 'theme-surface-2']]
];
for (const dark of [false, true]) {
	const mode = dark ? 'dark' : 'light';
	/** A token's painted colour in this mode (themeColour reads a light-only token's references in dark). */
	const colourOf = (name) => themeColour(name, dark);
	const fills = [
		['theme-white', 'theme-accent-fill'],
		['theme-dialog-accent-text', 'theme-dialog-accent']
	];
	for (const [text, grounds] of TEXT_ON_GROUNDS)
		for (const groundName of grounds) {
			const groundColour = channels(colourOf(groundName));
			const fg = paint(colourOf(text), groundColour);
			const ratio = contrast(fg, groundColour);
			assert.ok(
				ratio >= ENHANCED_CONTRAST,
				`${mode}: --${text} must hold 7:1 on --${groundName}: ${ratio.toFixed(2)}:1`
			);
		}
	for (const [text, fill] of fills) {
		const ratio = contrast(channels(colourOf(text)), channels(colourOf(fill)));
		assert.ok(
			ratio >= ENHANCED_CONTRAST,
			`${mode}: --${text} must hold 7:1 on --${fill}: ${ratio.toFixed(2)}:1`
		);
	}
}

// 8/ The drop-down lists of the shared pages
/** Whether a page shows a list: in its markup, or created by its scripts. */
const LIST = /<select\b|createElement\('select'\)|\bel\('select'/;
/** A list keyviz draws, which its own stylesheet colours, is not the page's. */
const KEYVIZ_RULE = /\.keyviz/;

/**
 * The colours a page's stylesheets give its lists.
 * @param {string[]} sheets - The text of the page's stylesheets.
 * @returns {{background: string|null, color: string|null}} The last value of each, or null.
 */
function listColours(sheets) {
	const found = { background: null, color: null };
	for (const sheet of sheets)
		postcss.parse(sheet).walkRules(/\bselect\b/, (rule) => {
			if (KEYVIZ_RULE.test(rule.selector)) return;
			rule.walkDecls(/^(background|background-color|color)$/, (declaration) => {
				found[declaration.prop === 'color' ? 'color' : 'background'] = declaration.value;
			});
		});
	return found;
}
assert.deepEqual(
	listColours(['select { font: inherit } .keyviz-root select { color: red; background: red }']),
	{ background: null, color: null },
	'a list left to the browser must be seen'
);
const listPages = fs
	.readdirSync(shared('ui'), { withFileTypes: true })
	.filter((entry) => entry.isDirectory() && fs.existsSync(shared('ui', entry.name, 'index.html')))
	.map((entry) => entry.name)
	.filter((id) =>
		fs
			.readdirSync(shared('ui', id))
			.filter((name) => name === 'index.html' || name.endsWith('.js'))
			.some((name) => LIST.test(fs.readFileSync(shared('ui', id, name), 'utf8')))
	);
for (const known of ['ergotype', 'layout_try', 'onboarding'])
	assert.ok(listPages.includes(known), `${known} shows lists`);
for (const id of listPages) {
	const html = fs.readFileSync(shared('ui', id, 'index.html'), 'utf8');
	const sheets = [...html.matchAll(/<link rel="stylesheet" href="([^"]+)"/g)]
		// A version after « ? » makes a browser read the file again.
		.map((link) => path.join(shared('ui', id), link[1].split('?')[0]))
		.filter((file) => fs.existsSync(file))
		.map((file) => fs.readFileSync(file, 'utf8'));
	const colours = listColours(sheets);
	assert.ok(
		colours.background !== null && colours.color !== null,
		`${id}: its lists keep the browser's colours, 5.3:1 in the dark appearance`
	);
	// A pair written straight in the theme's tokens is measured; a page's own names are its scan's.
	const names = [colours.color, colours.background].map(
		(value) => value.match(/^var\(--((?:theme|scale)-[a-z0-9-]+)\)$/)?.[1]
	);
	if (names.includes(undefined)) continue;
	for (const dark of [false, true]) {
		const [text, back] = names.map((name) => channels(themeColour(name, dark)));
		const ratio = contrast(text, back);
		assert.ok(
			ratio >= ENHANCED_CONTRAST,
			`${dark ? 'dark' : 'light'} ${id} list: ${ratio.toFixed(2)}:1`
		);
	}
}

console.log(
	'test-app-colour-contrast: OK (heatmap edge, finger hues, metrics text, onboarding, download window, section marks, neutral score, AAA text tokens, drop-down lists)'
);
