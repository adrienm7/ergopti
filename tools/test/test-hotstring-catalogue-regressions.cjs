// tools/test/test-hotstring-catalogue-regressions.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Hotstring Catalogue Regression Vectors
 * DESCRIPTION:
 * Replays _shared/tests/corpus/hotstrings/catalogue_regression_vectors.json
 * against the SHIPPED catalogue: every rule of the sections a vector names (by
 * default every section « Restore recommended » turns on) is loaded together,
 * then the vector's text is typed key by key through the dependency-free
 * hotstring engine of packages/features/hotstrings-web, which replays the drivers'
 * shared corpus in its own tests. A vector pins what a sentence becomes, so a
 * rule that fires inside another word (« prochaine » gave « prochaîne ») or a
 * correction that stops working fails here, whichever file the rule moved to.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const {
	CATALOGUE,
	catalogueFiles,
	load,
	type,
	matcherClass
} = require('../lib/hotstring-web-replay.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = path.join(ROOT, 'apps', 'ergoptia', '_shared');
const CORPUS = path.join(
	SHARED,
	'tests',
	'corpus',
	'hotstrings',
	'catalogue_regression_vectors.json'
);
const MANIFEST = path.join(SHARED, 'settings', 'data', 'features', 'manifest.toml');

/**
 * The sections « Restore recommended » turns on, as "group.section".
 * @returns {Set<string>} Recommended section identities.
 */
function recommendedSections() {
	const text = fs
		.readFileSync(MANIFEST, 'utf8')
		.replace(
			/^\[\[features\.([^\]]+)\]\]$/gm,
			(_match, section) => `[[entries]]\nsection = "${section}"`
		);
	const recommended = new Set();
	for (const entry of parse(text).entries)
		if (entry.section.startsWith('hotstrings.') && entry.recommended?.enabled === true)
			recommended.add(`${entry.section.slice('hotstrings.'.length)}.${entry.id}`);
	return recommended;
}

async function main() {
	const HotstringMatcher = await matcherClass();
	const corpus = JSON.parse(fs.readFileSync(CORPUS, 'utf8'));
	assert.ok(Array.isArray(corpus.vectors) && corpus.vectors.length > 0, 'the corpus has vectors');
	const recommended = recommendedSections();
	const known = new Set(
		catalogueFiles().flatMap(({ group, file }) =>
			(parse(fs.readFileSync(file, 'utf8'))._meta.sections_order ?? [])
				.filter((section) => section !== '-')
				.map((section) => `${group}.${section}`)
		)
	);
	const engines = new Map();
	const failures = [];
	const ids = new Set();
	for (const vector of corpus.vectors) {
		assert.ok(typeof vector.id === 'string' && !ids.has(vector.id), `vector id ${vector.id}`);
		ids.add(vector.id);
		const sections = vector.sections ?? 'recommended';
		if (Array.isArray(sections))
			for (const identity of sections)
				assert.ok(known.has(identity), `${vector.id}: ${identity} is no shipped section`);
		const key = JSON.stringify(sections);
		if (!engines.has(key)) {
			const selected =
				sections === 'recommended'
					? (identity) => recommended.has(identity)
					: (identity) => sections.includes(identity);
			engines.set(key, new HotstringMatcher(load(selected)));
		}
		const actual = type(engines.get(key), vector.typed);
		if (actual !== vector.expected)
			failures.push(
				`${vector.id}: typed ${JSON.stringify(vector.typed)} gave ${JSON.stringify(actual)}, ` +
					`expected ${JSON.stringify(vector.expected)}`
			);
	}
	if (failures.length) {
		console.error('\x1b[31m[FAIL] shipped hotstring catalogue regressions:\x1b[0m');
		for (const failure of failures) console.error('    - ' + failure);
		process.exit(1);
	}
	console.log(
		`\x1b[32m[OK] ${corpus.vectors.length} catalogue regression vector(s) type as expected on the shipped data.\x1b[0m`
	);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
