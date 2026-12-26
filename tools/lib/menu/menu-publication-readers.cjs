// tools/lib/menu/menu-publication-readers.cjs

/**
 * ==============================================================================
 * MODULE: Menu Publication Readers
 * DESCRIPTION:
 * Answers, once per driver source, whether it mentions a menu section and
 * whether it publishes it. The menu coverage controls ask both of the same
 * hundreds of files for every altered manifest.
 * ==============================================================================
 */

'use strict';

const { memoizeBySource } = require('../drivers/script-source.cjs');

// Room for the complete source of the three drivers and a few altered files.
const SOURCE_BYTES = 64 * 1024 * 1024;

/**
 * Opens the readers of both driver languages over one publication analysis.
 * @param {(source: string, extension: string) => (section: string) => boolean} readerOf
 *   Analyses one source; called at most once per source, on its first question.
 * @returns {(extension: '.ahk'|'.lua') => (source: string) =>
 *   {mentions: (section: string) => boolean, matches: (section: string) => boolean}}
 */
function publicationReaders(readerOf) {
	const open = (extension) =>
		memoizeBySource((source) => {
			const mentioned = new Map();
			let matches = null;
			return {
				mentions(section) {
					if (!mentioned.has(section)) mentioned.set(section, source.includes(section));
					return mentioned.get(section);
				},
				matches(section) {
					matches ??= readerOf(source, extension);
					return matches(section);
				}
			};
		}, SOURCE_BYTES);
	const readers = new Map(['.ahk', '.lua'].map((extension) => [extension, open(extension)]));
	return (extension) => readers.get(extension);
}

module.exports = { publicationReaders };
