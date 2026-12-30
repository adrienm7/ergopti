// tools/audit/product-name-rules.cjs

/**
 * ==============================================================================
 * MODULE: Product Name Rules
 * DESCRIPTION:
 * Reads, checks and compiles the rules of product-name-occurrences.rules.json,
 * and says which rule an occurrence of the layout's name falls under. The
 * inventory (product-name-occurrences.cjs) counts with them and
 * rename-app-names.cjs renames with them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { globToRegExp } = require('../lib/quality/literal-ratchet.cjs');

const RULES_REL = repoPaths.rel('tools', 'audit', 'product-name-occurrences.rules.json');
const CLASSES = [
	'layout',
	'lab',
	'lab_rename',
	'domain',
	'reverse_dns',
	'repo',
	'former_record',
	'app'
];

/** A text as a regular expression that matches it alone. */
function escapeRegExp(text) {
	return text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

/**
 * Expands the name templates of a rule regex from the products manifest.
 * @param {string} source Regex source with {PRODUCT.former.FIELD}, {PRODUCT.current.FIELD}, {rdns}, {rdns.former}.
 * @param {object} manifest Products manifest.
 * @returns {string}
 */
function expandNames(source, manifest = products.manifest) {
	const alt = (values) => {
		const kept = [...new Set(values.filter((v) => typeof v === 'string' && v))];
		if (!kept.length) throw new Error(`${RULES_REL}: a template expands to no name.`);
		return kept
			.sort((a, b) => b.length - a.length)
			.map(escapeRegExp)
			.join('|');
	};
	return source.replace(
		/\{(?:(\w+)\.(former|current)\.(\w+)|rdns(\.former)?)\}/g,
		(_, id, era, field, former) => {
			if (!id) return alt(former ? manifest.reverse_dns.former : [manifest.reverse_dns.current]);
			const product = manifest.products[id];
			if (!product) throw new Error(`${RULES_REL}: unknown product ${id} in a template.`);
			if (era === 'former')
				return alt(
					product.former.filter((entry) => !entry.folder_only).map((entry) => entry[field])
				);
			return alt([product.current[field]]);
		}
	);
}

/**
 * A path of the rules file, its path ids expanded. {APP} and {APP.x} name the
 * application root's ids, and the name templates work here too: the rules spell
 * no product name.
 * @param {string} source
 * @returns {string}
 */
function expandPath(source) {
	return repoPaths.expand(expandNames(source).replace(/\{APP(?=[.}])/g, `{${repoPaths.APP_ID}`));
}

/** The path patterns of a rules-file list. */
function globs(list) {
	return (list || []).map((glob) => globToRegExp(expandPath(glob)));
}

/**
 * Refuses a rule whose class, reason or step is wrong.
 * @param {object} rule One rule of the file.
 * @param {Set<string>} steps The declared step ids.
 */
function checkRule(rule, steps) {
	const refuse = (problem) => {
		throw new Error(`${RULES_REL}: rule ${rule.id} ${problem}.`);
	};
	if (!CLASSES.includes(rule.class)) refuse(`has an unknown class ${rule.class}`);
	if (typeof rule.why !== 'string' || !rule.why) refuse('does not say why');
	const defers = rule.defer !== undefined;
	const renames = rule.step !== undefined;
	if (rule.class !== 'app') {
		if (defers || renames) refuse('is no app rule: only an app rule can defer or name a step');
	} else if (defers === renames)
		throw new Error(`${RULES_REL}: app rule ${rule.id} needs either a step or a defer reason.`);
	if (renames && !steps.has(rule.step)) refuse(`names an unknown step ${rule.step}`);
}

/**
 * Compiles the conditions of one checked rule.
 * @param {object} rule One rule of the file.
 * @param {object} manifest Products manifest.
 * @returns {object}
 */
function compileRule(rule, manifest) {
	const re = (key) =>
		rule[key] === undefined ? null : new RegExp(expandNames(rule[key], manifest), rule.flags || '');
	const conditions = {
		path: rule.path ? globs(rule.path) : null,
		segment: re('segment'),
		span: re('span'),
		near: re('near'),
		line: re('line')
	};
	if (Object.values(conditions).every((condition) => condition === null))
		throw new Error(`${RULES_REL}: rule ${rule.id} states no condition.`);
	return {
		id: rule.id,
		class: rule.class,
		deferred: typeof rule.defer === 'string',
		step: rule.step || null,
		record: rule.class === 'former_record',
		...conditions,
		notPath: globs(rule.not_path),
		whole: re('whole'),
		notSpan: re('not_span')
	};
}

/**
 * Compiles the rules file.
 * @param {object} raw Parsed rules file.
 * @param {object} [manifest] Products manifest.
 * @returns {{exclude: RegExp[], areas: {id: string, path: RegExp[]}[], shipped: RegExp[],
 *   shippedNot: RegExp[], byPlace: Set<string>, reviewed: RegExp[], rules: object[]}}
 */
function compileRules(raw, manifest = products.manifest) {
	if (raw.schema !== 1) throw new Error(`${RULES_REL}: unsupported schema ${raw.schema}.`);
	const ids = new Set();
	const steps = new Set((raw.steps || []).map((step) => step.id));
	const rules = raw.rules.map((rule) => {
		if (ids.has(rule.id)) throw new Error(`${RULES_REL}: duplicate rule id ${rule.id}.`);
		ids.add(rule.id);
		checkRule(rule, steps);
		return compileRule(rule, manifest);
	});
	return {
		exclude: globs(raw.exclude),
		areas: raw.areas.map((area) => ({ id: area.id, path: globs(area.path) })),
		byPlace: new Set((raw.steps || []).filter((step) => step.by_place).map((step) => step.id)),
		shipped: globs(raw.shipped && raw.shipped.path),
		shippedNot: globs(raw.shipped && raw.shipped.not_path),
		reviewed: ((raw.reviewed_literals || {}).names || []).map(
			(name) => new RegExp(`^(?:${name})$`)
		),
		rules
	};
}

/** The conditions a rule reads in the text of an occurrence, by the part they read. */
const TEXT_CONDITIONS = ['segment', 'whole', 'span', 'near', 'line'];

/** Whether an occurrence meets every condition of a compiled rule. */
function matches(rule, hit) {
	if (rule.path && !rule.path.some((re) => re.test(hit.file))) return false;
	if (rule.notPath.some((re) => re.test(hit.file))) return false;
	if (rule.notSpan && rule.notSpan.test(hit.span)) return false;
	return TEXT_CONDITIONS.every((part) => !rule[part] || rule[part].test(hit[part]));
}

/**
 * The first rule matching one occurrence.
 * @param {object[]} rules Compiled rules.
 * @param {{file: string, segment: string, span: string, line: string}} hit
 * @returns {object|null}
 */
function classify(rules, hit) {
	return rules.find((rule) => matches(rule, hit)) || null;
}

/** The parsed rules of a checkout. */
function readRules(root) {
	return JSON.parse(fs.readFileSync(path.join(root, RULES_REL), 'utf8'));
}

module.exports = {
	RULES_REL,
	classify,
	compileRules,
	escapeRegExp,
	expandNames,
	expandPath,
	readRules
};
