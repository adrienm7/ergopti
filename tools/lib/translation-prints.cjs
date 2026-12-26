// tools/lib/translation-prints.cjs

/**
 * ==============================================================================
 * MODULE: Translation Prints
 * DESCRIPTION:
 * A translation carries the print of the English words it was written from, so a
 * change of the English page asks for a new reading. A rename changes the same
 * names in both: the translation still says what the original does, and only its
 * print is old. This writes the new prints, for the module READMEs and for the
 * Learn pages of the site.
 *
 * FEATURES & RATIONALE:
 * 1. A translation whose print was already old before the rename keeps it: its
 *    English page did change, and the reading it waits for is still due.
 * 2. The prints come from the owners the gates use, never from a copy.
 * ==============================================================================
 */

'use strict';

const { pairReadme, printOf, stampReadme } = require('./modules/readme-translation.cjs');
const { readmeParts } = require('./site/site-content.cjs');
const { splitFrontMatter } = require('../test/lib/learn-content-check.cjs');
const { printOf: printOfPage } = require('../test/lib/learn-translation-check.cjs');

const README = /README\.[a-z-]+\.md$/;
const LEARN = /(\/content\/learn\/)[a-z]{2}(\/.+\.md)$/;
/** The front-matter key that holds a Learn page's print, as every page writes it. */
const translates = (print) => `\ntranslates: '${print}'\n`;

/** A README's translation with the new prints, or null when it was not current. */
function stampedReadme({ english, original, renamed, before, after }) {
	const current = pairReadme(readmeParts(original, english), before, english).every(
		({ english: part, translated }) => translated.print === printOf(part)
	);
	return current ? stampReadme(readmeParts(renamed, english), after, english) : null;
}

/** A Learn page's translation with the new print, or null when it was not current. */
function stampedPage({ original, renamed, after }) {
	const old = translates(printOfPage(splitFrontMatter(original)));
	return after.includes(old)
		? after.replace(old, translates(printOfPage(splitFrontMatter(renamed))))
		: null;
}

/**
 * Writes the prints of the rewritten pages in their translations.
 * @param {Map<string, string>} texts The new text of each rewritten file, updated.
 * @param {Map<string, string>} originals Every text before the rewrite.
 */
function restampTranslations(texts, originals) {
	for (const [rel, before] of originals) {
		const readme = README.test(rel) && before.includes('<!-- translates: ');
		const english = readme ? rel.replace(README, 'README.md') : rel.replace(LEARN, '$1en$2');
		if (english === rel || !texts.has(english)) continue;
		const page = {
			english,
			original: originals.get(english),
			renamed: texts.get(english),
			before,
			after: texts.get(rel) ?? before
		};
		const stamped = readme ? stampedReadme(page) : stampedPage(page);
		if (stamped !== null) texts.set(rel, stamped);
	}
}

module.exports = { restampTranslations };
