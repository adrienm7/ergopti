// tools/test/browser/metrics-card-colours.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Card Colours
 * DESCRIPTION:
 * Opens the shared « Métriques de frappe » window in Chromium with the fake
 * host and its filled fixture, in the light and the dark theme, with the
 * colour-blind and the high-contrast reading settings, and reads the painted
 * colour of each card's information marks and headline values, view by view.
 *
 * ROOT CAUSE ENCODED:
 * 1. Each card wore a hue of its own, so a view showed up to six at once and no
 *    colour meant anything. A view now has one hue (_generated/subject_hues.css):
 *    every mark and headline value of its cards is its accent or plain text, and
 *    its answer block and its current tab wear the same subject.
 * 2. The dark titles and values fell below the enhanced contrast (4.4:1 on the
 *    card, WCAG 1.4.6). Each must hold 7:1 on its card in every setting.
 * 3. The detail cards lost their information button when the translations were
 *    applied, because the button sat inside the translated title. The page is
 *    translated again before it is read, and each card must keep its mark.
 * 4. The precision chart filled its mark itself, over several days only: over
 *    one day, or while its view was closed, it was a button without a name (WCAG
 *    4.1.2). Every mark has its words as soon as the window is filled.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { chromium } = require('playwright');
const { APP_SERVE_ROOT, serveStatic } = require('../lib/app-window-host.cjs');
const { openMetricsWindow } = require('./metrics-window.cjs');
const { exerciseTableRows } = require('./metrics-table-rows.cjs');

const STATIC_ROOT = APP_SERVE_ROOT;
const SCHEMES = ['light', 'dark'];
// The reading settings that recolour the page (theme.css « Reading preferences »).
const VARIANTS = [
	{ name: 'default', attributes: {} },
	{ name: 'colour-blind', attributes: { 'data-a11y-colors': 'cvd' } },
	{ name: 'high-contrast', attributes: { 'data-a11y-contrast': 'high' } }
];
// WCAG 1.4.6: the AAA floor of any text.
const TEXT_ENHANCED = 7;
const CARDS = '.stat-card, .expanded-kpi-block, .chart-row-block';

/**
 * Reads, in the page, the hue of a view and of its answer block, and the colours
 * and contrasts of the marks and headline values of its cards.
 */
function readView([name, selector]) {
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
	const view = document.getElementById('view_' + name);
	const subject = (element) => /subject-[a-z]+/.exec(element.className)[0];
	const probe = view.appendChild(document.createElement('span'));
	probe.style.color = 'var(--subject-accent)';
	const accent = getComputedStyle(probe).color;
	probe.remove();
	const page = getComputedStyle(document.body).backgroundColor;
	return {
		inks: [accent, getComputedStyle(document.body).color],
		hues: [view, document.querySelector('.answer')]
			.concat(document.querySelector('.page-tabs [aria-current]').closest('[class^="subject-"]'))
			.map(subject),
		cards: [...view.querySelectorAll(selector)].map((card) => {
			const ground = pixel(page, getComputedStyle(card).backgroundColor);
			const painted = (element) => ({
				id: element.id || element.className || element.tagName,
				colour: getComputedStyle(element).color,
				ratio: ratio(pixel(getComputedStyle(element).color), ground)
			});
			return {
				id: card.id || card.className,
				marks: [...card.querySelectorAll('.stat-inline-tooltip')].map(painted),
				values: [...card.querySelectorAll('.stat-value')].map(painted),
				title: painted(card.querySelector('h2, h3'))
			};
		})
	};
}

/**
 * Waits, in the page, for the colours the last change set. Reduced motion keeps a
 * transition of 0.01 ms on every property (theme.css): until its frame, the
 * computed colour is the one from before the change.
 */
async function settleColours() {
	await new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
	const running = document.getAnimations().filter((one) => one instanceof CSSTransition);
	// A replaced transition is cancelled, and its finished promise rejects.
	await Promise.all(running.map((one) => one.finished.catch(() => null)));
}

/**
 * The information marks without a word, read before any view is opened: a mark
 * filled by its chart alone had no name until then.
 */
async function wordlessMarks(page, where) {
	const marks = await page.$$eval('.stat-inline-tooltip', (all) =>
		all
			.filter((mark) => !mark.textContent.trim())
			.map((mark) => mark.id || mark.closest('[id^="view_"]').id)
	);
	return marks.map((id) => `${where}: the mark ${id} has no words`);
}

async function main() {
	const server = await serveStatic(STATIC_ROOT, 0);
	const origin = 'http://127.0.0.1:' + server.address().port;
	const browser = await chromium.launch({
		...(process.env.CHROMIUM_EXECUTABLE ? { executablePath: process.env.CHROMIUM_EXECUTABLE } : {})
	});
	const failures = [];
	let checked = 0;
	try {
		for (const scheme of SCHEMES)
			for (const variant of VARIANTS) {
				const { context, page, errors } = await openMetricsWindow(
					browser,
					origin,
					'metrics_typing',
					{
						colorScheme: scheme,
						locale: 'fr',
						viewport: { width: 1300, height: 900 }
					}
				);
				await page.evaluate((attributes) => {
					for (const [name, value] of Object.entries(attributes))
						document.documentElement.setAttribute(name, value);
				}, variant.attributes);
				const where = scheme + ' / ' + variant.name;
				await page.evaluate(() => window.i18n_apply(window._i18n_strings));
				assert.deepEqual(errors, [], where + ': the page threw');
				failures.push(...(await wordlessMarks(page, where)));
				const views = await page.$$eval('[id^="view_"]', (all) =>
					all.map((view) => view.id.slice('view_'.length))
				);
				for (const name of views) {
					await page.evaluate((view) => window.show_typing_view(view), name);
					await page.evaluate(settleColours);
					const view = await page.evaluate(readView, [name, CARDS]);
					if (new Set(view.hues).size !== 1)
						failures.push(`${where}: ${name} wears ${view.hues.join(', ')}`);
					for (const card of view.cards) {
						// A chart says in its own title what it draws, save the computed one.
						if (!card.marks.length && !/is-(?:speed|origin)/.test(card.id))
							failures.push(`${where}: ${card.id} lost its information mark`);
						for (const element of [...card.marks, ...card.values]) {
							checked++;
							if (!view.inks.includes(element.colour))
								failures.push(
									`${where}: ${card.id} ${element.id} is ${element.colour}, ` +
										`neither its view's hue nor the page's text (${view.inks.join(', ')})`
								);
						}
						for (const { id, ratio } of [card.title, ...card.values])
							if (ratio < TEXT_ENHANCED)
								failures.push(`${where}: ${card.id} ${id} is ${ratio.toFixed(2)}:1 on its card`);
					}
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
	assert.deepEqual(failures, [], 'Every view wears one hue, readable on its cards');
	assert.ok(checked > 100, 'Too few marks and values were read: ' + checked);
	console.log(
		`Typing metrics card colours: ${checked} marks and values in their view's hue, ` +
			'PASS in Chromium (light and dark, colour-blind and high contrast).'
	);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
