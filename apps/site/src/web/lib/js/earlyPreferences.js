// apps/site/src/web/lib/js/earlyPreferences.js

/**
 * ==============================================================================
 * MODULE: Early Preferences
 * DESCRIPTION:
 * The inline script of the new pages' head: it puts the visitor's kept theme
 * and reading settings on the root element before the first paint, so a page
 * never flashes in another look. js/site.js does everything that can wait.
 *
 * FEATURES & RATIONALE:
 * 1. The settings belong to {lab.ui}/a11y_prefs.js, which js/site.js loads for
 *    the visitors who have some. Here they are only copied to the attributes
 *    the stylesheet reads: a value it does not know changes nothing.
 * 2. A browser that refuses storage keeps the default look: there is nothing
 *    to restore.
 * ==============================================================================
 */

import { THEME_STORAGE_KEY } from '#lib/js/frameTheme.js';

/** Where a11y_prefs.js keeps the reading settings (test-site-preferences.cjs compares them). */
export const READING_STORAGE_KEY = 'ergopti-a11y-preferences';

/** The prefix of the attributes a11y_prefs.js writes. */
export const READING_ATTRIBUTE = 'data-a11y-';

/**
 * The head's script. `data-script` tells the stylesheet that the controls which
 * need a script work.
 * @returns {string} One inline script element.
 */
export function earlyPreferencesScript() {
	const [theme, reading, prefix] = [THEME_STORAGE_KEY, READING_STORAGE_KEY, READING_ATTRIBUTE].map(
		(text) => JSON.stringify(text)
	);
	return (
		'<scr' +
		`ipt>(function(){var r=document.documentElement,s,t,p,n;r.dataset.script="";` +
		`try{s=localStorage;t=s.getItem(${theme});if(t=="light"||t=="dark")r.dataset.theme=t;` +
		`p=JSON.parse(s.getItem(${reading}));for(n in p)r.setAttribute(${prefix}+n,p[n])}catch(e){}})()</scr` +
		'ipt>'
	);
}
