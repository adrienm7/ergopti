// tools/test/browser/metrics-card-colours.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Card Colours
 * DESCRIPTION:
 * Opens the shared « Métriques de frappe » window in Chromium with the fake
 * host and its filled fixture, in the light and the dark theme, with the
 * colour-blind and the high-contrast reading settings, and reads the painted
 * colour of each card's information marks and headline values.
 *
 * ROOT CAUSE ENCODED:
 * 1. Every information mark (.stat-inline-tooltip) was painted with the speed
 *    card's orange, so the AI and hotstring cards' marks, and those of the
 *    detail cards, did not wear their card's colour. Each mark and each
 *    headline value must now be its card's own colour token.
 * 2. The dark hotstring red (#ff453a) was 4.4:1 on its card, below the 4.5:1
 *    AAA floor of large text (WCAG 1.4.6), and its value read as orange; the
 *    dark AI purple was 4.3:1. Each main card's title and value must hold
 *    4.5:1 on the card in both themes.
 * 3. Raising those titles, values and small figures to 7:1 with a single
 *    colour per card turned the dark red, purple and orange into pastels
 *    (#ffb4b8, #dcaaff, #ffb44d), and the charts drew fixed dull hues because
 *    their series tokens were never declared. In dark, each main card's hue
 *    token must stay vivid (HSL saturation 0.8 or more, lightness 0.66 or
 *    less), its edge must be that hue at 60 % or more, and its headline value
 *    must keep a lightness of 0.75 or less.
 * 4. The detail cards lost their information button when the translations were
 *    applied, because the button sat inside the translated title. The page is
 *    translated again before it is read, and each card must keep its mark.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { chromium } = require('playwright');
const {
	APP_FOLDER,
	APP_SERVE_ROOT,
	serveStatic,
	installFakeHost
} = require('../lib/app-window-host.cjs');
const { WINDOWS } = require('./app-windows-fixtures.cjs');
const { exerciseTableRows } = require('./metrics-table-rows.cjs');

const STATIC_ROOT = APP_SERVE_ROOT;
const PAGE = `/${APP_FOLDER}/_shared/ui/metrics_typing/index.html`;
const SCHEMES = ['light', 'dark'];
// The reading settings that recolour the page (theme.css « Reading preferences »).
const VARIANTS = [
	{ name: 'default', attributes: {} },
	{ name: 'colour-blind', attributes: { 'data-a11y-colors': 'cvd' } },
	{ name: 'high-contrast', attributes: { 'data-a11y-contrast': 'high' } }
];
// WCAG 1.4.6: the AAA floor of large text (the cards' titles and values).
const LARGE_TEXT_ENHANCED = 4.5;
// The dark main cards' vividness floors (root cause 3): the pastels sat at
// HSL lightness 0.83 to 0.86 and drew their edges at 50 %.
const VIVID_HUE = { minSaturation: 0.8, maxLightness: 0.66 };
const VIVID_HEADLINE_MAX_LIGHTNESS = 0.75;
const VIVID_EDGE_MIN_ALPHA = 0.6;

/** The HSL saturation and lightness (0 to 1) of an « r, g, b » channel list. */
function hsl([r, g, b]) {
	const [max, min] = [Math.max(r, g, b) / 255, Math.min(r, g, b) / 255];
	const lightness = (max + min) / 2;
	const saturation = max === min ? 0 : (max - min) / (1 - Math.abs(2 * lightness - 1));
	return { saturation, lightness };
}

/** The channels and alpha of a computed « rgb() » or « rgba() » colour. */
function channels(colour) {
	const match = /^rgba?\((\d+), (\d+), (\d+)(?:, ([\d.]+))?\)$/.exec(colour);
	assert.ok(match, 'Not a computed rgb colour: ' + colour);
	return {
		rgb: match.slice(1, 4).map(Number),
		alpha: match[4] === undefined ? 1 : Number(match[4])
	};
}

// Each card, the colour token it is drawn in, and whether its title and value
// are measured against it (the three main cards).
const CARDS = [
	{ card: '#llm_card', token: '--kpi-llm-color', hue: '--kpi-llm-rgb', measured: true },
	{ card: '#hs_card', token: '--kpi-hs-color', hue: '--kpi-hs-rgb', measured: true },
	{ card: '#global_card', token: '--kpi-wpm-color', hue: '--kpi-wpm-rgb', measured: true },
	{ card: '.chart-row-block.is-precision', token: '--kpi-precision-color', measured: false },
	{ card: '#dist_card', token: '--kpi-dist-color', measured: false },
	{ card: '#rep_card', token: '--kpi-rep-color', measured: false },
	{ card: '#sfb_card', token: '--kpi-sfb-color', measured: false },
	{ card: '#ergo_bigram_card', token: '--ekpi-ergo-bigram-ink', measured: false },
	{ card: '#ergo_trigram_card', token: '--ekpi-ergo-trigram-ink', measured: false },
	{ card: '#errors_card', token: '--ekpi-errors-ink', measured: false },
	{ card: '#roi_card', token: '--ekpi-roi-ink', measured: false },
	{ card: '#hs_habit_card', token: '--kpi-hs-ink', measured: false },
	{ card: '#lexical_card', token: '--ekpi-lexical-ink', measured: false },
	{ card: '#rhythm_card', token: '--ekpi-rhythm-ink', measured: false },
	{ card: '#sessions_card', token: '--ekpi-sessions-ink', measured: false },
	{ card: '#records_card', token: '--ekpi-records-ink', measured: false },
	{ card: '#charmix_card', token: '--ekpi-charmix-ink', measured: false },
	{ card: '#apps_card', token: '--ekpi-apps-ink', measured: false },
	{ card: '#wellness_card', token: '--ekpi-wellness-ink', measured: false }
];

/**
 * Reads, in the page, each card's token colour, the colours of its marks and
 * headline values, and the contrast of its title and value on the card.
 */
function readCards(cards) {
	const canvas = document.createElement('canvas');
	canvas.width = canvas.height = 1;
	const context = canvas.getContext('2d', { willReadFrequently: true });
	/** The opaque pixel the given fills paint, one over the other. */
	const pixel = (...fills) => {
		context.clearRect(0, 0, 1, 1);
		for (const fill of fills) {
			context.fillStyle = fill;
			context.fillRect(0, 0, 1, 1);
		}
		return Array.from(context.getImageData(0, 0, 1, 1).data.slice(0, 3));
	};
	const linear = (channel) => {
		const value = channel / 255;
		return value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4;
	};
	const luminance = ([r, g, b]) => 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b);
	const ratio = (a, b) => {
		const [high, low] = [luminance(a), luminance(b)].sort((x, y) => y - x);
		return (high + 0.05) / (low + 0.05);
	};
	/** A token's colour as the page paints it, through a probe in the card. */
	const tokenColour = (card, token) => {
		const probe = document.createElement('span');
		probe.style.color = 'var(' + token + ')';
		card.appendChild(probe);
		const colour = getComputedStyle(probe).color;
		probe.remove();
		return colour;
	};
	const page = getComputedStyle(document.body).backgroundColor;
	return cards.map(({ card: selector, token, hue: hueToken, measured }) => {
		const card = document.querySelector(selector);
		if (!card) return { selector, missing: true };
		const hue = hueToken
			? getComputedStyle(document.documentElement).getPropertyValue(hueToken).trim()
			: null;
		const edge = getComputedStyle(card).borderTopColor;
		const expected = tokenColour(card, token);
		const painted = (element) => ({
			id: element.id || element.className,
			colour: getComputedStyle(element).color
		});
		const marks = Array.from(card.querySelectorAll('.stat-inline-tooltip')).map(painted);
		const values = Array.from(card.querySelectorAll('.stat-value')).map(painted);
		const contrasts = [];
		if (measured) {
			const ground = pixel(page, getComputedStyle(card).backgroundColor);
			for (const element of [card.querySelector('h2'), ...card.querySelectorAll('.stat-value')])
				contrasts.push({
					id: element.id || element.tagName,
					ratio: ratio(pixel(getComputedStyle(element).color), ground)
				});
		}
		return { selector, expected, marks, values, contrasts, hue, edge };
	});
}

async function main() {
	const target = WINDOWS.find((window) => window.id === 'metrics_typing');
	assert.ok(target, 'The metrics_typing fixture is missing');
	const server = await serveStatic(STATIC_ROOT, 0);
	const origin = 'http://127.0.0.1:' + server.address().port;
	const browser = await chromium.launch({
		...(process.env.CHROMIUM_EXECUTABLE ? { executablePath: process.env.CHROMIUM_EXECUTABLE } : {})
	});
	const failures = [];
	let checked = 0;
	let vivid = 0;
	try {
		for (const scheme of SCHEMES)
			for (const variant of VARIANTS) {
				const context = await browser.newContext({
					colorScheme: scheme,
					reducedMotion: 'reduce',
					viewport: { width: 1300, height: 900 }
				});
				context.setDefaultTimeout(30000);
				await context.route(
					(url) => !url.href.startsWith(origin + '/'),
					(route) => route.abort()
				);
				const page = await context.newPage();
				const errors = [];
				page.on('pageerror', (error) => errors.push(error.message));
				await page.addInitScript(installFakeHost, {
					bridge: target.bridge,
					family: 'windows',
					locale: 'fr',
					host: target.host ? target.host.toString() : null
				});
				await page.goto(origin + PAGE);
				await target.fill(page);
				await page.locator(target.ready).first().waitFor({ state: 'visible' });
				await page.evaluate((attributes) => {
					for (const [name, value] of Object.entries(attributes))
						document.documentElement.setAttribute(name, value);
				}, variant.attributes);
				const where = scheme + ' / ' + variant.name;
				await page.evaluate(() => window.i18n_apply(window._i18n_strings));
				assert.deepEqual(errors, [], where + ': the page threw');
				for (const card of await page.evaluate(readCards, CARDS)) {
					if (card.missing) {
						failures.push(where + ': ' + card.selector + ' is missing');
						continue;
					}
					if (!card.marks.length)
						failures.push(where + ': ' + card.selector + ' lost its information mark');
					for (const element of [...card.marks, ...card.values]) {
						checked++;
						if (element.colour !== card.expected)
							failures.push(
								`${where}: ${card.selector} ${element.id} is ${element.colour}, ` +
									`its card's colour is ${card.expected}`
							);
					}
					if (variant.name !== 'default') continue;
					if (scheme === 'dark' && card.hue !== null) {
						vivid++;
						const triple = /^(\d{1,3}),\s*(\d{1,3}),\s*(\d{1,3})$/.exec(card.hue);
						if (!triple) {
							failures.push(
								`${where}: ${card.selector} has no « r, g, b » hue token: "${card.hue}"`
							);
							continue;
						}
						const hue = triple.slice(1).map(Number);
						const { saturation, lightness } = hsl(hue);
						if (saturation < VIVID_HUE.minSaturation || lightness > VIVID_HUE.maxLightness)
							failures.push(
								`${where}: ${card.selector} hue ${hue} is washed out ` +
									`(saturation ${saturation.toFixed(2)}, lightness ${lightness.toFixed(2)})`
							);
						const edge = channels(card.edge);
						if (edge.rgb.join() !== hue.join() || edge.alpha < VIVID_EDGE_MIN_ALPHA)
							failures.push(
								`${where}: ${card.selector} edge ${card.edge} is not its hue ${hue} at 60 %+`
							);
						for (const value of card.values) {
							const headline = hsl(channels(value.colour).rgb).lightness;
							if (headline > VIVID_HEADLINE_MAX_LIGHTNESS)
								failures.push(
									`${where}: ${card.selector} ${value.id} ${value.colour} is a pastel ` +
										`(lightness ${headline.toFixed(2)})`
								);
						}
					}
					for (const { id, ratio } of card.contrasts)
						if (ratio < LARGE_TEXT_ENHANCED)
							failures.push(
								`${where}: ${card.selector} ${id} is ${ratio.toFixed(2)}:1 on its card, ` +
									`below ${LARGE_TEXT_ENHANCED}:1`
							);
				}
				// The last window opened also shows its longest table.
				if (scheme === SCHEMES[SCHEMES.length - 1] && variant === VARIANTS[VARIANTS.length - 1]) {
					await exerciseTableRows(page);
					assert.deepEqual(errors, [], where + ': the table threw');
				}
				await context.close();
			}
	} finally {
		await browser.close();
		server.close();
	}
	assert.deepEqual(failures, [], 'Each card mark and value wears its card colour');
	assert.ok(checked > 100, 'Too few marks and values were read: ' + checked);
	assert.equal(vivid, 3, 'The three dark main cards were not all checked for vividness');
	console.log(
		`Typing metrics card colours: ${checked} marks and values in their card's colour, ` +
			'PASS in Chromium (light and dark, colour-blind and high contrast).'
	);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
