// packages/features/hotstrings/tests/web/unit/parity.test.js

/**
 * The shipped catalogue typed in the browser: the projection, through the
 * adapter, run by @ergopti/hotstrings-web's own matcher, replays the shared
 * corpus the drivers replay on the shipped data:
 * - catalogue_regression_vectors.json: sentences typed key by key against the
 *   sections a vector names, by default every section « Restore recommended »
 *   turns on (here with the Ergopti extension's sections too, which the
 *   drivers load and tools/test/test-hotstring-catalogue-regressions.cjs
 *   leaves out);
 * - family_samples.json: two or three shipped expansions per menu family,
 *   each entry alone, with the replacement and erase count the Lua E2E
 *   harnesses assert.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	catalogueHotstrings,
	defaultSelection,
	familiesToLoad,
	familySections,
	matcherOptions
} from '../../../src/web/index.js';
import { importHotstringsWeb, readCatalogueFile, readCorpus } from './repo.js';

const INDEX = readCatalogueFile('index.json');
const FAMILIES = new Map(INDEX.families.map((f) => [f.id, readCatalogueFile(f.file)]));
const OPTIONS = matcherOptions(INDEX);
const { HotstringMatcher } = await importHotstringsWeb('matcher');
const { expandOutput } = await importHotstringsWeb('placeholders');

/**
 * Types a text key by key, applying every expansion as the site does.
 * @param {object} matcher - A HotstringMatcher.
 * @param {string} text - The keys.
 * @returns {string} The line.
 */
function type(matcher, text) {
	let line = '';
	for (const key of Array.from(text)) {
		const expansion = matcher.match(line, key);
		if (!expansion) {
			line += key;
			continue;
		}
		line = line.slice(0, line.length - expansion.deleteCount) + expandOutput(expansion.insert).text;
		if (!expansion.consumedKey) line += key;
	}
	return line;
}

// ============================
// ======= 1/ Regressions =====
// ============================

const REGRESSIONS = readCorpus('catalogue_regression_vectors.json');
const ALL_SECTIONS = new Set(INDEX.families.flatMap((f) => familySections(INDEX, f.id)));

test('the regression corpus has vectors with unique ids', () => {
	assert.ok(Array.isArray(REGRESSIONS.vectors) && REGRESSIONS.vectors.length > 0);
	const ids = REGRESSIONS.vectors.map((v) => v.id);
	assert.equal(new Set(ids).size, ids.length);
});

const engines = new Map();
for (const vector of REGRESSIONS.vectors) {
	test(`catalogue_regression_vectors ${vector.id}`, () => {
		const sections = vector.sections ?? 'recommended';
		const selection =
			sections === 'recommended' ? defaultSelection(INDEX, 'recommended') : new Set(sections);
		for (const identity of selection) assert.ok(ALL_SECTIONS.has(identity), identity);
		const key = JSON.stringify(sections);
		if (!engines.has(key))
			engines.set(
				key,
				new HotstringMatcher(catalogueHotstrings(INDEX, FAMILIES, selection), OPTIONS)
			);
		assert.equal(type(engines.get(key), vector.typed), vector.expected);
	});
}

// ============================
// ======= 2/ Family samples ==
// ============================

const SAMPLES = readCorpus('family_samples.json');

test('every menu family but the excluded ones is in the projection', () => {
	const sampled = new Set(SAMPLES.samples.map((s) => s.family));
	for (const family of sampled) assert.ok(FAMILIES.has(family), family);
	for (const family of INDEX.families) assert.ok(sampled.has(family.id), family.id);
	for (const excluded of Object.keys(SAMPLES.excluded_families))
		assert.ok(!FAMILIES.has(excluded), excluded);
});

for (const sample of SAMPLES.samples) {
	test(`family_samples ${sample.id}`, () => {
		const identity = `${sample.family}.${sample.section}`;
		assert.deepEqual(
			familiesToLoad(INDEX, [identity]).map((f) => f.id),
			[sample.family]
		);
		const entry = catalogueHotstrings(INDEX, FAMILIES, [identity]).filter(
			(h) => h.trigger === sample.trigger
		);
		assert.equal(entry.length, 1, `${identity} ships ${sample.trigger} once`);
		const matcher = new HotstringMatcher(entry, OPTIONS);
		// The Lua harness types the buffer, then the terminator when nothing fired yet.
		let line = '';
		let fired = null;
		for (const key of [...Array.from(sample.buffer), sample.terminator]) {
			const expansion = matcher.match(line, key);
			if (expansion) {
				fired = { expansion, key, line };
				break;
			}
			line += key;
		}
		assert.equal(fired !== null, sample.expected.matched);
		if (!fired) return;
		const { expansion, key } = fired;
		const immediate = expansion.hotstring.expand === 'immediate';
		const echoed = !immediate && !OPTIONS.consumed.includes(key);
		const output = echoed ? expansion.insert.slice(0, -key.length) : expansion.insert;
		assert.equal(expandOutput(output).text, sample.expected.replacement);
		// The drivers' hook has already forwarded an immediate trigger's last key.
		const erased = Array.from(fired.line.slice(fired.line.length - expansion.deleteCount)).length;
		assert.equal(erased + (immediate ? 1 : 0), sample.expected.backspace_count);
	});
}
