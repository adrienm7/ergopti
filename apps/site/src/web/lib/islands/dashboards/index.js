// apps/site/src/web/lib/islands/dashboards/index.js

import { driverWindowSrc, hostDriverWindow } from '../../js/driverWindowHost.js';

/** The app's own windows of statistics, by the name the page gives them. */
const WINDOWS = Object.freeze({ typing: 'metrics_typing', apps: 'metrics_apps' });

/**
 * Open one of the app's windows in the page, on the example data the site ships.
 * @param {HTMLElement} target The box it fills.
 * @param {{name: string, title: string, root: string, language: string, animate: boolean}} options
 *   The window, the name read for it, the address of the site, the page's language, and whether
 *   its charts may move.
 * @returns {Promise<HTMLIFrameElement>} The window, once it shows its charts.
 */
export async function open(target, { name, title, root, language, animate }) {
	const asset = (file) => new URL(file, root).href;
	const frame = Object.assign(document.createElement('iframe'), {
		title,
		src: driverWindowSrc(WINDOWS[name], asset)
	});
	const loaded = new Promise((resolve) => {
		frame.addEventListener('load', resolve, { once: true });
	});
	target.replaceChildren(frame);
	await loaded;
	await hostDriverWindow(frame.contentWindow, WINDOWS[name], { asset, locale: language, animate });
	return frame;
}
