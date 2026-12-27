// tools/test/support/mutation-import-adapters-a.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Adapter Test Support
 * DESCRIPTION:
 * Hands a written export file to the shared import library, loaded as the
 * editor page loads it, and returns what the user gets: the entries of the
 * preview, the snippets listed as not imported and the warnings.
 * ==============================================================================
 */

'use strict';

const Loader = require('../../lib/hotstrings/hotstring-import.cjs');

const Import = Loader.load();
const encoder = new TextEncoder();

/** A source made of the given { path: text } files. */
function sourceOf(name, files) {
	return Import.makeSource(
		name,
		Object.entries(files).map(([path, text]) => ({ path, bytes: encoder.encode(text) }))
	);
}

/** What one format reads from those files, without vm prototypes. */
function read(formatId, name, files) {
	return JSON.parse(JSON.stringify(Import.parse(sourceOf(name, files), formatId)));
}

/** The score the format gives those files, 0 when it does not recognize them. */
function score(formatId, name, files) {
	const found = Import.detect(sourceOf(name, files)).find((row) => row.id === formatId);
	return found ? found.score : 0;
}

/**
 * Each snippet by trigger: the output it types, or the reason it is not
 * imported with the placeholder that caused it.
 */
function outcomes(result) {
	const out = {};
	for (const item of result.items) out[item.trigger] = item.output;
	for (const row of result.skipped) out[row.label] = `lost ${row.code} ${row.detail || ''}`.trim();
	return out;
}

/** A value written as property list XML, as the exporting tools write it. */
function plistValue(content) {
	if (typeof content === 'boolean') return content ? '<true/>' : '<false/>';
	if (typeof content === 'number') return `<integer>${content}</integer>`;
	if (typeof content === 'string')
		return `<string>${content.replace(/&/g, '&amp;').replace(/</g, '&lt;')}</string>`;
	if (Array.isArray(content)) return `<array>${content.map(plistValue).join('')}</array>`;
	const entries = Object.entries(content).map(
		([key, child]) => `<key>${key}</key>${plistValue(child)}`
	);
	return `<dict>${entries.join('')}</dict>`;
}

/** A whole property list document holding one value. */
const plist = (content) =>
	`<?xml version="1.0"?><plist version="1.0">${plistValue(content)}</plist>`;

module.exports = { Import, read, score, outcomes, plist };
