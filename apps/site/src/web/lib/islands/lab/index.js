// apps/site/src/web/lib/islands/lab/index.js

/**
 * ==============================================================================
 * MODULE: Lab Frame
 * DESCRIPTION:
 * What the page around a tool of the Lab does for it: gives it its address, with
 * the page's language and what the visited address asks for, tells it the theme,
 * and opens another tool when it asks for one.
 *
 * FEATURES & RATIONALE:
 * 1. A tool that hands a layout to another leaves it in this tab's storage, then
 *    asks its page: the other tool opens in the same tab and finds it.
 * 2. Only a message of the site's own origin is heard.
 * ==============================================================================
 */

import { comparerSrc } from '../../js/comparerLink.js';
import {
	THEME_CHOICES,
	THEME_STORAGE_KEY,
	readThemeChoice,
	sendTheme
} from '../../js/frameTheme.js';
import { TRY_LAYOUT_MESSAGE, layoutSrc, trySrc } from '../../js/tryLink.js';

/** The page each message of a tool asks for (corpus_files.js of the analyzer sends them). */
const HAND_OFFS = Object.freeze({
	'ergopti-studio:open-comparer': 'labCompare',
	'ergopti-studio:open-editor': 'lab',
	'ergopti-studio:open-optimizer': 'labOptimize'
});

const frame = document.querySelector('.lab-tool');
const themes = document.querySelector('.themes');
const hrefs = JSON.parse(document.querySelector('.lab-bar').dataset.hrefs);
const { tool, src } = frame.dataset;
const { lang } = document.documentElement;

/** The tool's address: its page, the language, and the parameters it takes from the visited address. */
function address() {
	if (tool === 'labCompare') return comparerSrc(src, { lang }, location.search);
	if (tool === 'labTry') return trySrc(src, lang, location.search, location.hash);
	if (tool === 'trainer') return layoutSrc(src, lang, location.search);
	return `${src}?lang=${lang}`;
}

/** The theme on the page: the kept one, or the system's. */
const shownTheme = () => document.documentElement.dataset.theme ?? THEME_CHOICES[0];

frame.addEventListener('load', () => sendTheme(frame, shownTheme()));
themes.addEventListener('change', ({ target }) => sendTheme(frame, target.value));
addEventListener('storage', ({ key, newValue }) => {
	if (key === THEME_STORAGE_KEY) sendTheme(frame, readThemeChoice(newValue));
});
addEventListener('message', ({ origin, data }) => {
	if (origin !== location.origin || !data) return;
	if (Object.hasOwn(HAND_OFFS, data.type)) location.assign(hrefs[HAND_OFFS[data.type]]);
	else if (data.type === TRY_LAYOUT_MESSAGE && typeof data.layout === 'string') {
		// The layout picked in the tool goes into this address, to be shared.
		const url = new URL(location.href);
		url.searchParams.set('layout', data.layout);
		history.replaceState(history.state, '', url);
	}
});
frame.src = address();
