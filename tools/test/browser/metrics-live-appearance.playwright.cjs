// tools/test/browser/metrics-live-appearance.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Dashboards in a Changing Appearance
 * DESCRIPTION:
 * Opens the two metrics windows in Chromium, turns the system from light to
 * dark and back while they are open, and compares what their charts and
 * drawings are painted with to a window opened in that appearance.
 *
 * ROOT CAUSE ENCODED:
 * A stylesheet follows the system by itself; a canvas keeps the colours it was
 * drawn with. After a change of appearance the axes, legends and grids of the
 * charts kept the other one's ink, near black on a dark card.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const { APP_SERVE_ROOT, serveStatic } = require('../lib/app-window-host.cjs');
const { openMetricsWindow } = require('./metrics-window.cjs');

const DASHBOARDS = ['metrics_typing', 'metrics_apps'];
const SCHEMES = ['light', 'dark'];

/** Every colour the page's charts and SVG drawings are painted with, in order. */
function paintedColours() {
	const charts = [...document.querySelectorAll('canvas')]
		.map((canvas) => window.Chart.getChart(canvas))
		.filter(Boolean)
		.map((chart) => ({
			ink: chart.options.color,
			legend: chart.options.plugins.legend.labels.color,
			axes: Object.values(chart.scales).map(({ options }) => [
				options.ticks.color,
				options.grid.color
			])
		}));
	// As painted: a drawing takes its colours from the page's own variables.
	const drawings = [...document.querySelectorAll('main svg *')].map((shape) => {
		const { fill, stroke } = getComputedStyle(shape);
		return [fill, stroke];
	});
	return JSON.stringify({ charts, drawings });
}

/** Opens every view in turn: a drawing waits for its view. */
function showEveryView() {
	document
		.querySelectorAll('.page-tabs [data-view], .page-steps [data-view]')
		.forEach((button) => button.click());
}

/** Opens a filled dashboard in one appearance. */
const open = (browser, origin, id, colorScheme) =>
	openMetricsWindow(browser, origin, id, {
		colorScheme,
		locale: 'en',
		viewport: { width: 1200, height: 900 }
	});

async function main() {
	const server = await serveStatic(APP_SERVE_ROOT, 0);
	const origin = 'http://127.0.0.1:' + server.address().port;
	const browser = await chromium.launch({
		...(process.env.CHROMIUM_EXECUTABLE ? { executablePath: process.env.CHROMIUM_EXECUTABLE } : {})
	});
	try {
		for (const id of DASHBOARDS) {
			const opened = {};
			for (const scheme of SCHEMES) {
				const { context, page } = await open(browser, origin, id, scheme);
				await page.evaluate(showEveryView);
				opened[scheme] = await page.evaluate(paintedColours);
				await context.close();
			}
			assert.notEqual(opened.light, opened.dark, `${id}: the two appearances paint alike`);

			const { context, page, errors } = await open(browser, origin, id, SCHEMES[0]);
			await page.evaluate(showEveryView);
			for (const scheme of [...SCHEMES].reverse()) {
				await page.emulateMedia({ colorScheme: scheme });
				// The change reaches the page on a later frame, and a hidden view is
				// drawn again when it opens.
				const repainted = page.waitForFunction(
					`(${showEveryView})(), (${paintedColours})() === ${JSON.stringify(opened[scheme])}`
				);
				await assert.doesNotReject(
					repainted,
					`${id}: the open window did not repaint when the system turned ${scheme}`
				);
			}
			assert.deepEqual(errors, [], `${id}: the page threw`);
			await context.close();
		}
		console.log('metrics-live-appearance: both dashboards repaint with the system.');
	} finally {
		await browser.close();
		server.close();
	}
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
