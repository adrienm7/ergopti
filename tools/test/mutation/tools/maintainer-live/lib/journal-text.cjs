// tools/test/mutation/tools/maintainer-live/lib/journal-text.cjs

/**
 * ==============================================================================
 * MODULE: Journal Placeholders Of The Live Checks
 * DESCRIPTION:
 * The kept journals name the paths and names the manifests define through
 * placeholders. Reading a journal fills them; rewriting one puts them back.
 * ==============================================================================
 */

'use strict';

const products = require('../../../../../lib/product/products.cjs');
const repoPaths = require('../../../../../lib/repo-paths.cjs');
const { PLUS_ID } = require('./layout-ids.cjs');

/** Each placeholder with the text it stands for. */
const PLACEHOLDERS = Object.freeze([
	['{tools}/', `${repoPaths.rel('tools')}/`],
	['{app.former.file_stem}', products.manifest.products.app.former[0].file_stem],
	['{layout.plus_id}', PLUS_ID]
]);

/**
 * A kept journal as the check writes it.
 * @param {string} text The journal file's text.
 * @returns {string}
 */
const expandJournal = (text) =>
	PLACEHOLDERS.reduce((out, [mark, value]) => out.replaceAll(mark, value), text);

/**
 * A journal as it is kept.
 * @param {string} text The text the check wrote.
 * @returns {string}
 */
const keptJournal = (text) =>
	PLACEHOLDERS.reduce((out, [mark, value]) => out.replaceAll(value, mark), text);

module.exports = Object.freeze({ expandJournal, keptJournal });
