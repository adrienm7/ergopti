// tools/test/analyzer-formats/own_samples.cjs

/**
 * ==============================================================================
 * MODULE: Samples Of The Added Formats
 * DESCRIPTION:
 * Loads the readers that live in a file of their own and reads the samples
 * written for them (fixtures/layout-formats/own), as a file and as a text.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { load } = require('./load.cjs');

const OWN = repoPaths.abs('tools.test', 'fixtures', 'layout-formats', 'own');

/**
 * The readers with one more file of formats.
 * @param {string} file - That file, e.g. 'readers/layout_formats_touch.js'.
 * @returns {{F: object, read: function(string, object=): object}} LAYOUT_FORMATS, and
 *   what reads a sample by its name, then the same text pasted without it.
 */
function readers(file) {
	const F = load('layout_formats.js', 'LAYOUT_FORMATS');
	load(file, null, {
		LAYOUT_FORMATS: F,
		LAYOUT_US_KEYS: load('readers/layout_us_keys.js', 'LAYOUT_US_KEYS')
	});
	const read = (name, tools = {}) => {
		const text = fs.readFileSync(path.join(OWN, name), 'utf8');
		const result = F.read(name, text, tools);
		assert.equal(F.detect(text), result.format, name);
		assert.deepStrictEqual(F.readText(text, tools).layout.rows, result.layout.rows, name);
		assert.ok(F.formatNameKey(result.format), name);
		for (const loss of result.unmapped) assert.ok(F.lossMessage(loss).key, name);
		return result;
	};
	return { F, read };
}

/** What a result leaves aside, one line each. */
const losses = (result) => result.unmapped.map(({ what, detail }) => `${what} ${detail}`);

/** What some keys type alone and with Shift. */
const keys = ({ layout }, codes) =>
	codes.split(' ').map((code) => (layout.rows[code] || []).slice(0, 2).join(''));

module.exports = { readers, losses, keys };
