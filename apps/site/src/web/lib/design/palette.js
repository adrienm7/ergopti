// apps/site/src/web/lib/design/palette.js

/**
 * ==============================================================================
 * MODULE: Site Palette
 * DESCRIPTION:
 * Solves every colour of the site from the hues of tokens.json: surfaces have
 * a lightness, texts and controls have a contrast ratio, and the lightness that
 * reaches the ratio is searched for. The result is plain sRGB hexadecimal.
 *
 * FEATURES & RATIONALE:
 * 1. Contrast by construction: AAA is an input of the palette, so changing a
 *    hue cannot lower it; test-site-design.cjs sweeps the hue circle.
 * 2. Hexadecimal output: what is measured is what the browser paints, with no
 *    gamut mapping of its own, and browsers without oklch() get it too.
 * 3. OKLCH input: equal lightness steps look equal in every hue.
 * ==============================================================================
 */

/** Chroma is lowered by this factor until a colour fits in sRGB. */
const CHROMA_STEP = 0.97;
/** Bisection steps on lightness: 2^-20 is far below one sRGB step. */
const SEARCH_STEPS = 20;
const HUE_CIRCLE = 360;

/**
 * Convert an OKLCH colour to linear sRGB, unclamped.
 * @param {number} lightness 0 to 1.
 * @param {number} chroma 0 and up.
 * @param {number} hue Degrees.
 * @returns {number[]} Linear red, green and blue.
 */
function linearRgb(lightness, chroma, hue) {
	const angle = (hue * Math.PI) / (HUE_CIRCLE / 2);
	const a = chroma * Math.cos(angle);
	const b = chroma * Math.sin(angle);
	const l = (lightness + 0.3963377774 * a + 0.2158037573 * b) ** 3;
	const m = (lightness - 0.1055613458 * a - 0.0638541728 * b) ** 3;
	const s = (lightness - 0.0894841775 * a - 1.291485548 * b) ** 3;
	return [
		4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
		-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
		-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s
	];
}

/**
 * An OKLCH colour as sRGB hexadecimal, its chroma lowered until it fits.
 * @param {number} lightness 0 to 1.
 * @param {number} chroma 0 and up.
 * @param {number} hue Degrees.
 * @returns {string} `#rrggbb`.
 */
function oklchToHex(lightness, chroma, hue) {
	const tolerance = 0.0005;
	let fitted = chroma;
	let rgb = linearRgb(lightness, fitted, hue);
	while (fitted > tolerance && rgb.some((v) => v < -tolerance || v > 1 + tolerance)) {
		fitted *= CHROMA_STEP;
		rgb = linearRgb(lightness, fitted, hue);
	}
	const channel = (v) => {
		const c = Math.min(1, Math.max(0, v));
		const encoded = c <= 0.0031308 ? 12.92 * c : 1.055 * c ** (1 / 2.4) - 0.055;
		return Math.round(encoded * 255)
			.toString(16)
			.padStart(2, '0');
	};
	return `#${rgb.map(channel).join('')}`;
}

/**
 * The WCAG relative luminance of a colour.
 * @param {string} hex `#rrggbb`.
 * @returns {number} 0 to 1.
 */
function luminance(hex) {
	const [r, g, b] = [1, 3, 5].map((i) => {
		const c = parseInt(hex.slice(i, i + 2), 16) / 255;
		return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
	});
	return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/**
 * The WCAG contrast ratio of two colours.
 * @param {string} one `#rrggbb`.
 * @param {string} other `#rrggbb`.
 * @returns {number} 1 to 21.
 */
export function contrast(one, other) {
	const [light, dark] = [luminance(one), luminance(other)].sort((a, b) => b - a);
	return (light + 0.05) / (dark + 0.05);
}

/**
 * The colour of a hue closest to its grounds that keeps a contrast with all of them.
 * @param {{chroma: number, contrast: number}} role The wanted chroma and ratio.
 * @param {number} hue Degrees.
 * @param {string[]} grounds The colours it sits on.
 * @returns {string} `#rrggbb`.
 * @throws {Error} When no lightness of the hue reaches the ratio.
 */
function solveContrast(role, hue, grounds) {
	const reaches = (hex) => grounds.every((ground) => contrast(hex, ground) >= role.contrast);
	const darkGround = grounds.every((ground) => luminance(ground) < 0.18);
	// `far` always reaches the ratio, `near` never does; the search closes on the limit.
	let far = darkGround ? 1 : 0;
	let near = darkGround ? 0 : 1;
	if (!reaches(oklchToHex(far, role.chroma, hue)))
		throw new Error(`palette: no color of hue ${hue} reaches ${role.contrast}:1`);
	for (let i = 0; i < SEARCH_STEPS; i++) {
		const middle = (far + near) / 2;
		if (reaches(oklchToHex(middle, role.chroma, hue))) far = middle;
		else near = middle;
	}
	return oklchToHex(far, role.chroma, hue);
}

/**
 * Every colour of one theme.
 * @param {object} tokens The parsed tokens.json.
 * @param {'light'|'dark'} theme The theme.
 * @param {Record<string, number>} [hues] Other hues than the tokens', for the sweep.
 * @returns {Record<string, string>} Role name to `#rrggbb`, in declaration order.
 * @throws {Error} When a role names an unknown hue or a role declared after it.
 */
export function palette(tokens, theme, hues = tokens.hues) {
	const colours = {};
	const known = (name) => {
		if (!Object.hasOwn(colours, name)) throw new Error(`palette: ${theme} has no ${name} yet`);
		return colours[name];
	};
	const solve = (role, hue) =>
		role.contrast === undefined
			? oklchToHex(role.lightness, role.chroma, hue)
			: solveContrast(role, hue, role.on.map(known));
	for (const [name, role] of Object.entries(tokens.themes[theme])) {
		if (role.same) {
			colours[name] = known(role.same);
			continue;
		}
		if (!Object.hasOwn(hues, role.hue)) throw new Error(`palette: ${name} has no hue ${role.hue}`);
		colours[name] = solve(role, hues[role.hue]);
	}
	const { count, glow } = tokens.fingers;
	for (let i = 0; i < count; i++) {
		const hue = (hues.accent + (i * HUE_CIRCLE) / count) % HUE_CIRCLE;
		colours[`finger-${i + 1}`] = solve(tokens.fingers[theme], hue);
		colours[`glow-${i + 1}`] = solve(glow, hue);
	}
	return colours;
}

const THEMES = Object.freeze(['light', 'dark']);

/**
 * The stylesheet declaring both themes: light, dark by system preference, and
 * the visitor's own choice: kept (data-theme, js/site.js), or without a script
 * the footer's checked radio button.
 * @param {object} tokens The parsed tokens.json.
 * @returns {string} CSS.
 */
export function tokensCss(tokens) {
	// What is made for one theme, such as a screenshot, takes its display from these two.
	const shown = (theme) =>
		THEMES.map((made) => `--only-${made}: ${made === theme ? 'block' : 'none'};`);
	// A theme that leaves the stripes their finger's glow says so: a block may stand inside the other theme.
	const stripes = (theme) => {
		const { strength, of } = tokens.stripe[theme];
		return [`--stripe: ${of ? `var(--${of})` : 'initial'};`, `--stripe-strength: ${strength};`];
	};
	const block = (selector, theme, indent = '\t') => {
		const lines = Object.entries(palette(tokens, theme)).map(
			([name, hex]) => `${indent}\t--${name}: ${hex};`
		);
		return `${indent}${selector} {\n${indent}\tcolor-scheme: ${theme};\n${indent}\t--halo: ${tokens.halo[theme]};\n${stripes(
			theme
		)
			.map((line) => `${indent}\t${line}`)
			.join('\n')}\n${shown(theme)
			.map((line) => `${indent}\t${line}`)
			.join('\n')}\n${lines.join('\n')}\n${indent}}`;
	};
	const chosen = (theme) =>
		`:root:is([data-theme='${theme}'], :not([data-theme]):has([name='theme'][value='${theme}']:checked))`;
	return [
		'@layer tokens {',
		block(':root', 'light'),
		'\t@media (prefers-color-scheme: dark) {',
		block(':root', 'dark', '\t\t'),
		'\t}',
		block(chosen('light'), 'light'),
		block(chosen('dark'), 'dark'),
		block('.night', 'dark'),
		'}'
	].join('\n');
}
