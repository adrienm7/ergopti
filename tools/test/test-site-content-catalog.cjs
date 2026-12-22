// tools/test/test-site-content-catalog.cjs

/**
 * ==============================================================================
 * MODULE: Site Content Catalogue Gate
 * DESCRIPTION:
 * Holds the hand-edited comparison data of apps/site/src/web/content/data/catalog/ to its
 * contract: every fact names the page it was read on and the day, an
 * unconfirmed fact is null with a note, ids are unique snake_case, each
 * positioning note names a product of a dataset, the layout facts link only
 * to measured layouts, and no figure or product name is typed in the notes.
 *
 * WHAT IS CHECKED:
 * 1. Facts: each {value, source_url, retrieved} has an https source, an ISO
 *    date no later than the dataset's, and a note when its value is null.
 * 2. Ids: unique, snake_case, per dataset.
 * 3. Positioning: each note's dataset and id exist, both lists are filled,
 *    every {@...} placeholder is a product placeholder, no product name is
 *    typed, and the project's side quotes no figure (the generated files do).
 * 4. Metrics link: each layout's metrics_layout is null or a layout of the
 *    metrics selection.
 * 5. Schemas: each file names its JSON Schema, whose top-level keys it holds.
 * 6. The checker itself refuses planted faults (a fact without source, a null
 *    without note), so it can fail.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');

const CATALOG = repoPaths.abs('site', 'content/data/catalog');

/** Each sourced dataset and the key of its list. */
const DATASETS = Object.freeze({
	software_alternatives: 'products',
	typing_trainers: 'trainers',
	layouts_facts: 'layouts'
});

const ID = /^[a-z0-9][a-z0-9_]*$/;
const DATE = /^\d{4}-\d{2}-\d{2}$/;

/**
 * Lists the problems of one fact.
 * @param {object} fact The {value, source_url, retrieved, note} object.
 * @param {string} retrieved The dataset's retrieval date.
 * @returns {string[]} Its problems, without its path.
 */
function oneFactProblems(fact, retrieved) {
	const problems = [];
	if (!Object.hasOwn(fact, 'value')) problems.push('no value');
	if (typeof fact.source_url !== 'string' || !/^https:\/\/\S+$/.test(fact.source_url))
		problems.push('source_url is not an https URL');
	if (typeof fact.retrieved !== 'string' || !DATE.test(fact.retrieved))
		problems.push('retrieved is not a date');
	else if (fact.retrieved > retrieved) problems.push(`retrieved after the dataset (${retrieved})`);
	if (fact.value === null && !(typeof fact.note === 'string' && fact.note.trim()))
		problems.push('null without a note');
	return problems;
}

/**
 * Lists the problems of every fact under a value, by path.
 * @param {any} value The dataset or a part of it.
 * @param {string} where Its path.
 * @param {string} retrieved The dataset's retrieval date.
 * @param {string[]} problems Collects the problems.
 * @returns {number} The facts seen.
 */
function factProblems(value, where, retrieved, problems) {
	if (Array.isArray(value))
		return value.reduce(
			(sum, item, index) => sum + factProblems(item, `${where}[${index}]`, retrieved, problems),
			0
		);
	if (value === null || typeof value !== 'object') return 0;
	let seen = 0;
	if (Object.hasOwn(value, 'value') || Object.hasOwn(value, 'source_url')) {
		seen = 1;
		for (const problem of oneFactProblems(value, retrieved)) problems.push(`${where}: ${problem}`);
	}
	for (const [key, child] of Object.entries(value))
		if (key !== 'value') seen += factProblems(child, `${where}.${key}`, retrieved, problems);
	return seen;
}

// ===========================================
// ======= 1/ The checker can fail =======
// ===========================================

{
	const problems = [];
	factProblems(
		{
			a: { value: 1, retrieved: '2026-01-01' },
			b: { value: null, source_url: 'https://x.org', retrieved: '2026-01-01' }
		},
		'planted',
		'2026-12-31',
		problems
	);
	assert.deepEqual(problems, [
		'planted.a: source_url is not an https URL',
		'planted.b: null without a note'
	]);
}

// ===================================
// ======= 2/ Facts and ids =======
// ===================================

const datasets = {};
for (const [name, key] of Object.entries(DATASETS)) {
	const data = JSON.parse(fs.readFileSync(path.join(CATALOG, `${name}.json`), 'utf8'));
	assert.equal(data.schema_version, 1, `${name}: schema_version`);
	assert.match(data.retrieved, DATE, `${name}: retrieved`);
	assert.ok(Array.isArray(data[key]) && data[key].length > 0, `${name}: no ${key}`);
	const problems = [];
	const facts = factProblems(data[key], name, data.retrieved, problems);
	assert.deepEqual(problems, [], `${name}: ${problems.length} fact problems`);
	assert.ok(facts >= data[key].length * 3, `${name}: only ${facts} facts`);
	const ids = data[key].map((entry) => entry.id);
	for (const id of ids) assert.match(id, ID, `${name}: id « ${id} »`);
	assert.equal(new Set(ids).size, ids.length, `${name}: duplicate id`);
	for (const entry of data[key])
		assert.equal(typeof entry.name, 'string', `${name}.${entry.id}: name`);
	datasets[name] = new Set(ids);
}

// ================================
// ======= 3/ Positioning =======
// ================================

{
	const positioning = JSON.parse(fs.readFileSync(path.join(CATALOG, 'positioning.json'), 'utf8'));
	const placeholders = new Set(Object.keys(products.textPlaceholders()));
	const typedNames = products.spellings();
	const keys = new Set();
	for (const note of positioning.notes) {
		const where = `positioning ${note.dataset}.${note.id}`;
		assert.ok(datasets[note.dataset], `${where}: unknown dataset`);
		assert.ok(datasets[note.dataset].has(note.id), `${where}: unknown id`);
		assert.ok(!keys.has(`${note.dataset}.${note.id}`), `${where}: duplicate`);
		keys.add(`${note.dataset}.${note.id}`);
		assert.ok(note.they_do_better.length > 0 && note.we_differ.length > 0, `${where}: empty list`);
		// A figure about the project belongs to the generated counts and metrics;
		// a competitor's own facts may hold digits (X11, Windows 11, NF Z71-300).
		for (const text of note.we_differ)
			assert.doesNotMatch(text, /\d/, `${where}: a figure is typed (« ${text} »)`);
		for (const text of [note.summary, ...note.they_do_better, ...note.we_differ]) {
			for (const [, placeholder] of text.matchAll(products.PLACEHOLDER))
				assert.ok(placeholders.has(placeholder), `${where}: unknown placeholder {@${placeholder}}`);
			for (const spelling of typedNames)
				assert.ok(!text.includes(spelling), `${where}: « ${spelling} » typed, use a placeholder`);
		}
	}
	for (const name of ['software_alternatives', 'typing_trainers'])
		for (const id of datasets[name])
			assert.ok(keys.has(`${name}.${id}`), `positioning: no note for ${name}.${id}`);
}

// =============================
// ======= 4/ Schemas =======
// =============================

// Each file names its JSON Schema, so an editor flags a mistake as it is typed;
// this gate stays the enforcer and names the faulty field.
for (const name of [...Object.keys(DATASETS), 'positioning', 'layout_metrics_selection']) {
	const data = JSON.parse(fs.readFileSync(path.join(CATALOG, `${name}.json`), 'utf8'));
	assert.equal(data.$schema, `./schema/${name}.schema.json`, `${name}: $schema`);
	const schema = JSON.parse(
		fs.readFileSync(path.join(CATALOG, 'schema', `${name}.schema.json`), 'utf8')
	);
	assert.equal(
		schema.$schema,
		'https://json-schema.org/draft/2020-12/schema',
		`${name}: schema dialect`
	);
	for (const key of schema.required)
		assert.ok(Object.hasOwn(data, key), `${name}: the schema requires « ${key} »`);
	for (const key of Object.keys(data))
		assert.ok(Object.hasOwn(schema.properties, key), `${name}: « ${key} » is not in its schema`);
}

// ================================
// ======= 5/ Metrics link =======
// ================================

{
	const selection = JSON.parse(
		fs.readFileSync(path.join(CATALOG, 'layout_metrics_selection.json'), 'utf8')
	);
	const layouts = JSON.parse(fs.readFileSync(path.join(CATALOG, 'layouts_facts.json'), 'utf8'));
	for (const layout of layouts.layouts)
		assert.ok(
			layout.metrics_layout === null || selection.layouts.includes(layout.metrics_layout),
			`layouts_facts.${layout.id}: metrics_layout ${layout.metrics_layout} is not measured`
		);
}

console.log('site content catalogue: facts sourced, ids unique, positioning consistent');
