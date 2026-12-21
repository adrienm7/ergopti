// tools/codegen/codegen-site-data-keys.cjs

/**
 * ==============================================================================
 * MODULE: Site Data Keys Generator
 * DESCRIPTION:
 * Writes apps/site/src/web/content/data/_generated/data_keys.json, one flat
 * table of every figure an article or page may quote through a
 * « {{data:<key>}} » placeholder: the layout metrics per layout, metric and
 * corpus, each corpus's character shares, the default score weights and the
 * feature counts. Content authors write the key; the value always comes from
 * the repository.
 *
 * FEATURES & RATIONALE:
 * 1. One source each: the metrics and counts are read from the two generated
 *    files beside this one (layout_metrics.json, site_content.json), the
 *    weights and character counts from the analyzer and its corpus tables,
 *    so no value is computed twice in two ways.
 * 2. Stable names: analysis.<layout>.<metric>.<corpus>,
 *    corpus.<corpus>.char_share.<char> and .bigram_share_with.<letter>,
 *    examples.top_letters.<corpus>, analysis.weights.<metric>,
 *    analysis.grades.<metric>.<grade>, analysis.model.<parameter>,
 *    layout.<id>.version, tap_hold.<app slug>.default_activation_ms,
 *    hotstrings.<app slug>.count and counts.<path>, agreed with the Learn
 *    content.
 * 3. Fail fast: a key produced twice or a value that is not a finite number
 *    or a string stops the build.
 *
 * USAGE:
 *   node tools/codegen/codegen-site-data-keys.cjs          write the table
 *   node tools/codegen/codegen-site-data-keys.cjs --check  fail when it is stale
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const toml = require('smol-toml');
const products = require('../lib/products.cjs');

const ROOT = repoPaths.REPO_ROOT;

/** The folder of the site's generated data. */
const GENERATED = 'content/data/_generated';

/** The table this generator writes. */
const OUTPUT = repoPaths.rel('site', `${GENERATED}/data_keys.json`);

/** The digits of a character or bigram share, in percent. */
const SHARE_DIGITS = 3;

/** How many letters examples.top_letters lists, most frequent first. */
const TOP_LETTERS = 10;

/** The finger names of the analyzer's finger ids, both hands sharing one. */
const FINGER_NAMES = Object.freeze({ p: 'pinky', r: 'ring', m: 'middle', i: 'index', t: 'thumb' });

/**
 * Reads a generated site file.
 * @param {string} name Its file name.
 * @returns {any} The parsed JSON.
 * @throws {Error} When it is missing.
 */
function readGenerated(name) {
	const file = repoPaths.abs('site', `${GENERATED}/${name}`);
	if (!fs.existsSync(file)) throw new Error(`${GENERATED}/${name}: missing; run npm run gen`);
	return JSON.parse(fs.readFileSync(file, 'utf8'));
}

/**
 * Loads the analyzer with the n-gram tables of some corpora.
 * @param {string[]} corpusIds The corpora.
 * @returns {{engine: object, data: object, tables: Record<string, object>}} The engine, its
 *   data and the tables.
 */
function loadAnalyzer(corpusIds) {
	const sandbox = {};
	vm.createContext(sandbox);
	const files = [
		repoPaths.rel('analyzer', '_generated/analysis_data.js'),
		repoPaths.rel('analyzer', 'src/common/analysis_engine.js'),
		...corpusIds.map((id) => repoPaths.rel('analyzer', `_generated/corpus_${id}.js`))
	];
	for (const rel of files)
		vm.runInContext(fs.readFileSync(path.join(ROOT, rel), 'utf8'), sandbox, { filename: rel });
	return {
		engine: vm.runInContext('LAYOUT_ANALYSIS', sandbox),
		data: vm.runInContext('LAYOUT_ANALYSIS_DATA', sandbox),
		tables: vm.runInContext('LAYOUT_ANALYSIS_CORPORA', sandbox)
	};
}

/**
 * Builds the table.
 * @returns {{keys: Record<string, {value: number|string, unit: string|null}>,
 *   sources: Record<string, string>}} The values by key, and the file each key family is read from.
 * @throws {Error} On a duplicate key or an invalid value.
 */
function buildKeys() {
	const metrics = readGenerated('layout_metrics.json');
	const content = readGenerated('site_content.json');
	const keys = {};
	const sources = {};
	// A family is the key up to its first variable part (analysis.<layout>, corpus.<id>, ...).
	const put = (key, value, unit, source, family) => {
		if (Object.hasOwn(keys, key)) throw new Error(`data key ${key} produced twice`);
		if (!(typeof value === 'string' || (typeof value === 'number' && Number.isFinite(value))))
			throw new Error(`data key ${key}: ${JSON.stringify(value)} is not a value`);
		if (Object.hasOwn(sources, family) && sources[family] !== source)
			throw new Error(`data key family ${family} read from two files`);
		sources[family] = source;
		keys[key] = { value, unit };
	};
	const metricsSource = repoPaths.rel('site', `${GENERATED}/layout_metrics.json`);
	const units = new Map(metrics.metrics.map((metric) => [metric.id, metric.unit]));
	for (const corpus of metrics.corpora)
		for (const result of corpus.results) {
			put(
				`analysis.${result.layout}.mark.${corpus.id}`,
				result.mark,
				'index',
				metricsSource,
				'analysis.<layout>.<metric>.<corpus>'
			);
			// A metric the layout cannot measure (an empty share) has no figure to quote.
			for (const [finger, share] of Object.entries(result.finger_shares))
				put(
					`analysis.${result.layout}.finger_load_${finger}.${corpus.id}`,
					share,
					'%',
					metricsSource,
					'analysis.<layout>.<metric>.<corpus>'
				);
			for (const [metric, value] of Object.entries(result.metrics))
				if (typeof value === 'number' && Number.isFinite(value))
					put(
						`analysis.${result.layout}.${metric}.${corpus.id}`,
						value,
						units.get(metric),
						metricsSource,
						'analysis.<layout>.<metric>.<corpus>'
					);
		}
	const corpusIds = metrics.corpora.map((corpus) => corpus.id);
	const { engine, data, tables } = loadAnalyzer(corpusIds);
	const share = (count, total) =>
		Math.round((count / total) * 100 * 10 ** SHARE_DIGITS) / 10 ** SHARE_DIGITS;
	const analyzerSource = repoPaths.rel('analyzer', '_generated');
	for (const id of corpusIds) {
		const source = `${analyzerSource}/corpus_${id}.js`;
		const { chars, bigrams } = tables[id];
		const total = Object.values(chars).reduce((sum, count) => sum + count, 0);
		for (const char of Object.keys(chars).sort())
			put(
				`corpus.${id}.char_share.${char}`,
				share(chars[char], total),
				'%',
				source,
				`corpus.${id}`
			);
		// Letters folded to lower case, ranked by occurrences (ties by code point).
		const letters = new Map();
		for (const [char, count] of Object.entries(chars)) {
			const lower = char.toLowerCase();
			if (/^\p{Ll}$/u.test(lower)) letters.set(lower, (letters.get(lower) || 0) + count);
		}
		const ranked = [...letters].sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1));
		put(
			`examples.top_letters.${id}`,
			ranked
				.slice(0, TOP_LETTERS)
				.map(([letter]) => letter)
				.join(','),
			null,
			source,
			`examples.top_letters.${id}`
		);
		// The share of bigram occurrences holding a lower-case letter, either case typed.
		const bigramTotal = Object.values(bigrams).reduce((sum, count) => sum + count, 0);
		for (const [letter] of ranked) {
			let holding = 0;
			for (const [bigram, count] of Object.entries(bigrams))
				if ([...bigram].some((char) => char.toLowerCase() === letter)) holding += count;
			put(
				`corpus.${id}.bigram_share_with.${letter}`,
				share(holding, bigramTotal),
				'%',
				source,
				`corpus.${id}`
			);
		}
	}
	for (const [metric, weight] of Object.entries(engine.defaultWeights()))
		put(
			`analysis.weights.${metric}`,
			weight,
			null,
			`${analyzerSource}/analysis_data.js`,
			'analysis.weights'
		);
	const dataSource = `${analyzerSource}/analysis_data.js`;
	for (const [metric, grades] of Object.entries(engine.defaultGrades()))
		if (grades && typeof grades === 'object')
			for (const [grade, factor] of Object.entries(grades))
				if (typeof factor === 'number')
					put(`analysis.grades.${metric}.${grade}`, factor, null, dataSource, 'analysis.grades');
	const factors = data.model.same_finger_factor;
	for (const [finger, factor] of Object.entries(factors))
		put(`analysis.model.same_finger_factor.${finger}`, factor, null, dataSource, 'analysis.model');
	for (const [letter, name] of Object.entries(FINGER_NAMES)) {
		const [left, right] = [factors[`l${letter}`], factors[`r${letter}`]];
		if (left !== right)
			throw new Error(
				`same_finger_factor of the ${name}s differs between hands: ${left}, ${right}`
			);
		put(`analysis.model.same_finger_factor.${name}`, left, null, dataSource, 'analysis.model');
	}
	put(
		'analysis.model.sfs_distance_share',
		engine.SFS_DISTANCE_SHARE,
		null,
		repoPaths.rel('analyzer', 'src/common/analysis_engine.js'),
		'analysis.model.sfs_distance_share'
	);
	put('analysis.model.coverage_cap', data.model.coverage_cap, null, dataSource, 'analysis.model');
	const registryRel = repoPaths.rel('layouts.registry', 'index.json');
	for (const layout of JSON.parse(fs.readFileSync(path.join(ROOT, registryRel), 'utf8')).layouts)
		put(`layout.${layout.id}.version`, layout.version, null, registryRel, 'layout');
	const timingRel = repoPaths.rel('ergoptia.shared', 'core/timing/data/constants.toml');
	const timing = toml.parse(fs.readFileSync(path.join(ROOT, timingRel), 'utf8'));
	put(
		`tap_hold.${products.name('app', 'slug')}.default_activation_ms`,
		timing.tap_hold.default_activation_ms,
		'ms',
		timingRel,
		'tap_hold'
	);
	const contentSource = repoPaths.rel('site', `${GENERATED}/site_content.json`);
	put(
		`hotstrings.${products.name('app', 'slug')}.count`,
		content.counts.hotstrings,
		null,
		contentSource,
		'hotstrings'
	);
	const slug = products.name('app', 'slug');
	for (const [os, platform] of Object.entries(content.platforms)) {
		// An OS without a declared status carries no badge, so no key.
		if (platform.status === null) continue;
		put(`platforms.${slug}.${os}.badge`, platform.status, null, contentSource, 'platforms');
		put(
			`platforms.${slug}.${os}.gaps.count`,
			platform.gaps.length,
			null,
			contentSource,
			'platforms'
		);
	}
	const flatten = (prefix, value) => {
		if (Array.isArray(value)) put(`${prefix}.count`, value.length, null, contentSource, 'counts');
		else if (value !== null && typeof value === 'object')
			for (const [key, child] of Object.entries(value)) flatten(`${prefix}.${key}`, child);
		else put(prefix, value, null, contentSource, 'counts');
	};
	flatten('counts', content.counts);
	const sorted = (table) =>
		Object.fromEntries(
			Object.keys(table)
				.sort()
				.map((key) => [key, table[key]])
		);
	return { keys: sorted(keys), sources: sorted(sources) };
}

/**
 * The table's file text.
 * @returns {string} Tab-indented JSON with a final newline.
 */
function render() {
	return `${JSON.stringify(
		{
			schema_version: 1,
			generator: 'tools/codegen/codegen-site-data-keys.cjs',
			...buildKeys()
		},
		null,
		'\t'
	)}\n`;
}

if (require.main === module) {
	const text = render();
	const file = path.join(ROOT, OUTPUT);
	if (process.argv.includes('--check')) {
		if (!fs.existsSync(file) || fs.readFileSync(file, 'utf8') !== text) {
			console.error(`${OUTPUT} is stale; run node tools/codegen/codegen-site-data-keys.cjs`);
			process.exit(1);
		}
	} else fs.writeFileSync(file, text);
}

module.exports = Object.freeze({ OUTPUT, buildKeys, render });
