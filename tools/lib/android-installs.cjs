// tools/lib/android-installs.cjs

/**
 * ==============================================================================
 * MODULE: What An Android Application Leaves When Another Takes Its Place
 * DESCRIPTION:
 * The complete and the light application replace each other on a phone. This says what
 * the user must find again after each, from what the phone holds.
 *
 * FEATURES & RATIONALE:
 * 1. A light application leaves a font of emojis on the phone. The complete one holds
 *    it already: it gives that room back, and keeps the settings and the learned words.
 * 2. The words of a language come from the application itself, without a network. They
 *    still serve once the light one is back.
 * ==============================================================================
 */

'use strict';

/** The two ways one takes the place of the other. */
const STEPS = Object.freeze({
	complete: 'complete over light',
	light: 'light over complete'
});

/**
 * Names what is lost, or there twice.
 * @param {'complete'|'light'} installed The application that was just installed over the other.
 * @param {{hasSettings: boolean, hasLearned: boolean, hasFont: boolean, hasWords: boolean}} left What the phone holds:
 *   the user's settings and learned words, a downloaded font of emojis, and the words of their language.
 * @returns {string[]} One line for each.
 */
function faultsOf(installed, left) {
	const faults = [];
	if (!left.hasSettings) faults.push('the settings are gone');
	if (!left.hasLearned) faults.push('the learned words are gone');
	if (installed === 'complete' && left.hasFont)
		faults.push('the font it carries is still there twice');
	if (!left.hasWords) faults.push('the words of the language are gone');
	return faults.map((fault) => `${STEPS[installed]}: ${fault}`);
}

/** Some settings of a user, as Android keeps them: a theme, a style of emojis and a language. */
const CHOSEN = `<map>
<string name="theme">dark</string>
<string name="emojiStyle">noto</string>
<boolean name="words_fr" value="true" />
</map>`;

/** What the test says when all is well. */
const WELL = 'Each application installs over the other: the settings and the words stay.';

module.exports = Object.freeze({ CHOSEN, WELL, faultsOf });
