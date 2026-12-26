// tools/audit/product-name-occurrences.cjs

/**
 * ==============================================================================
 * MODULE: Product Name Occurrence Inventory
 * DESCRIPTION:
 * Lists every occurrence of the layout's name that is not the application's
 * name (case-insensitive « ergopti » not followed by « a »: Ergopti, its plus variant,
 * the former application spellings, ERGOPTI_*...) in the tracked text files and
 * classifies each one with the data rules of product-name-occurrences.rules.json:
 * layout, lab, domain, reverse_dns, repo, former_record, or app (means the
 * application, so it should be renamed after manifest/products.json). An app
 * occurrence whose rule states a `defer` reason is counted apart; an occurrence
 * no rule matches is reported as unclassified.
 *
 * It is a measurement for the application rename (maintainer request 2026-12-17),
 * not a gate: the gates that hold the names are test-product-name-literals.cjs
 * (former spellings, shrinking baseline) and test-i18n-app-name.cjs (user text).
 * The rules name no product literal: their templates expand from the products
 * and paths manifests, so the inventory follows a later rename unchanged.
 *
 * USAGE (node and the path of this file, from the repository root):
 *   (no option)                print the summary
 *   --write                    rewrite the report
 *   --list CLASS [--rule ID] [--area AREA]
 *       print file:line:segment for each occurrence of CLASS (or « unclassified »)
 *   --self-test
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { globToRegExp, readText } = require('../lib/quality/literal-ratchet.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');

// This script and its rules, beside it, by their repository paths.
const SELF_REL = repoPaths.rel('tools', 'audit', path.basename(__filename));
const RULES_REL = SELF_REL.replace(/\.cjs$/, '.rules.json');
const identifiers = require('../lib/product/identifiers.cjs');
const REPORT_REL = repoPaths.rel('docs.audits', 'product-name-occurrences.json');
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
const UNCLASSIFIED = 'unclassified';

// The layout's name, from the manifest, matched case-insensitively and never as
// the start of the application's name.
const LAYOUT_SLUG = products.name('layout', 'slug');
const APP_SLUG = products.name('app', 'slug');
if (APP_SLUG === LAYOUT_SLUG)
	throw new Error(`The inventory cannot tell the app from the layout: both are ${APP_SLUG}.`);
const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const APP_ENDING = APP_SLUG.startsWith(LAYOUT_SLUG)
	? `(?!${esc(APP_SLUG.slice(LAYOUT_SLUG.length))})`
	: '';
const HIT = new RegExp(`${esc(LAYOUT_SLUG)}${APP_ENDING}`, 'gi');
const SEGMENT_CHAR = /[\p{L}\p{N}_+➕-]/u;
const SPAN_CHAR = /[\p{L}\p{N}_+➕\-./\\@:]/u;
// Characters of line context kept on each side of a hit.
const LINE_WINDOW = 240;

// ──────────────────────────────────────────────────────────────────────────────
// Rules
// ──────────────────────────────────────────────────────────────────────────────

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
			.map(esc)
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
 * Compiles the rules file.
 * @param {object} raw Parsed rules file.
 * @param {object} [manifest] Products manifest.
 * @returns {{exclude: RegExp[], areas: {id: string, path: RegExp[]}[], rules: object[]}}
 */
function compileRules(raw, manifest = products.manifest) {
	if (raw.schema !== 1) throw new Error(`${RULES_REL}: unsupported schema ${raw.schema}.`);
	// {APP} and {APP.x} name the application root's path ids: derived here, so the
	// rules spell no product name.
	const globs = (list) =>
		(list || []).map((g) =>
			globToRegExp(repoPaths.expand(g.replace(/\{APP(?=[.}])/g, `{${repoPaths.APP_ID}`)))
		);
	const ids = new Set();
	const rules = raw.rules.map((rule) => {
		if (!CLASSES.includes(rule.class))
			throw new Error(`${RULES_REL}: rule ${rule.id} has an unknown class ${rule.class}.`);
		if (ids.has(rule.id)) throw new Error(`${RULES_REL}: duplicate rule id ${rule.id}.`);
		ids.add(rule.id);
		if (typeof rule.why !== 'string' || !rule.why)
			throw new Error(`${RULES_REL}: rule ${rule.id} does not say why.`);
		if (rule.defer !== undefined && rule.class !== 'app')
			throw new Error(`${RULES_REL}: rule ${rule.id}: only an app rule can defer.`);
		const re = (key) =>
			rule[key] === undefined
				? null
				: new RegExp(expandNames(rule[key], manifest), rule.flags || '');
		const compiled = {
			id: rule.id,
			class: rule.class,
			deferred: typeof rule.defer === 'string',
			path: rule.path ? globs(rule.path) : null,
			notPath: globs(rule.not_path),
			segment: re('segment'),
			whole: re('whole'),
			span: re('span'),
			notSpan: re('not_span'),
			line: re('line')
		};
		if (!compiled.path && !compiled.segment && !compiled.span && !compiled.line)
			throw new Error(`${RULES_REL}: rule ${rule.id} states no condition.`);
		return compiled;
	});
	return {
		exclude: globs(raw.exclude),
		areas: raw.areas.map((area) => ({ id: area.id, path: globs(area.path) })),
		rules
	};
}

/**
 * The first rule matching one occurrence.
 * @param {object[]} rules Compiled rules.
 * @param {{file: string, segment: string, span: string, line: string}} hit
 * @returns {object|null}
 */
function classify(rules, hit) {
	for (const rule of rules) {
		if (rule.path && !rule.path.some((re) => re.test(hit.file))) continue;
		if (rule.notPath.some((re) => re.test(hit.file))) continue;
		if (rule.segment && !rule.segment.test(hit.segment)) continue;
		if (rule.whole && !rule.whole.test(hit.whole)) continue;
		if (rule.span && !rule.span.test(hit.span)) continue;
		if (rule.notSpan && rule.notSpan.test(hit.span)) continue;
		if (rule.line && !rule.line.test(hit.line)) continue;
		return rule;
	}
	return null;
}

// ──────────────────────────────────────────────────────────────────────────────
// Scan
// ──────────────────────────────────────────────────────────────────────────────

/**
 * Extends a hit to the run of characters a predicate accepts.
 * @returns {string}
 */
function around(text, start, end, accepts) {
	let a = start;
	let b = end;
	const min = Math.max(0, start - LINE_WINDOW);
	const max = Math.min(text.length, end + LINE_WINDOW);
	while (a > min && text[a - 1] !== '\n' && accepts.test(text[a - 1])) a--;
	while (b < max && text[b] !== '\n' && accepts.test(text[b])) b++;
	return text.slice(a, b);
}

/**
 * The identifier from the hit to its end: rules anchor on the name itself, not
 * on a prefix (`linux_`, `Get-`, an escaped `\\n`) glued before it.
 * @returns {string}
 */
function tail(text, start, end) {
	let b = end;
	const max = Math.min(text.length, end + LINE_WINDOW);
	while (b < max && SEGMENT_CHAR.test(text[b])) b++;
	return text.slice(start, b);
}

/**
 * Every occurrence in one file's text.
 * @param {string} file Repository-relative path.
 * @param {string} text File content.
 * @returns {{file: string, lineNo: number, segment: string, whole: string, span: string, line: string}[]}
 */
function occurrences(file, text) {
	const out = [];
	let lineStart = 0;
	let lineNo = 1;
	let cursor = 0;
	for (const m of text.matchAll(HIT)) {
		for (
			let nl = text.indexOf('\n', cursor);
			nl !== -1 && nl < m.index;
			nl = text.indexOf('\n', nl + 1)
		) {
			lineNo++;
			lineStart = nl + 1;
		}
		cursor = m.index;
		const end = m.index + m[0].length;
		const lineEnd = text.indexOf('\n', m.index);
		// A minified or one-line file is one huge line: its context is the
		// LINE_WINDOW characters on each side of the hit.
		out.push({
			file,
			lineNo,
			segment: tail(text, m.index, end),
			whole: around(text, m.index, end, SEGMENT_CHAR),
			span: around(text, m.index, end, SPAN_CHAR),
			line: text.slice(
				Math.max(lineStart, m.index - LINE_WINDOW),
				Math.min(lineEnd === -1 ? text.length : lineEnd, end + LINE_WINDOW)
			)
		});
	}
	return out;
}

/**
 * Scans the tracked files and classifies every occurrence.
 * @param {object} compiled Compiled rules.
 * @param {(hit: object, rule: object|null, area: string) => void} visit
 */
function scan(compiled, visit) {
	// git grep lists the text files holding the name without reading the whole
	// tree in Node (it skips binaries itself, -I).
	const files = gitPaths(repoPaths.REPO_ROOT, ['grep', '-z', '-l', '-I', '-i', '-e', LAYOUT_SLUG])
		.filter((f) => !compiled.exclude.some((re) => re.test(f)))
		.sort();
	for (const file of files) {
		const text = readText(file);
		if (text === null || !HIT.test(text)) continue;
		HIT.lastIndex = 0;
		const area = (compiled.areas.find((a) => a.path.some((re) => re.test(file))) || { id: 'other' })
			.id;
		for (const hit of occurrences(file, text)) visit(hit, classify(compiled.rules, hit), area);
	}
}

/**
 * Builds the summary: counts per class, per class and area, per rule, and the
 * most frequent unclassified and app segments.
 * @param {object} compiled Compiled rules.
 * @returns {object}
 */
function summarize(compiled) {
	const byClass = {};
	const byArea = {};
	const byRule = {};
	const segments = { [UNCLASSIFIED]: {}, app: {} };
	let total = 0;
	const files = new Set();
	scan(compiled, (hit, rule, area) => {
		total++;
		files.add(hit.file);
		const cls = rule ? (rule.deferred ? 'app_deferred' : rule.class) : UNCLASSIFIED;
		byClass[cls] = (byClass[cls] || 0) + 1;
		byArea[cls] = byArea[cls] || {};
		byArea[cls][area] = (byArea[cls][area] || 0) + 1;
		if (rule) byRule[rule.id] = (byRule[rule.id] || 0) + 1;
		const bucket =
			cls === 'app' ? segments.app : cls === UNCLASSIFIED ? segments[UNCLASSIFIED] : null;
		if (bucket) bucket[hit.segment] = (bucket[hit.segment] || 0) + 1;
	});
	const top = (counts, n) =>
		Object.fromEntries(
			Object.entries(counts)
				.sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
				.slice(0, n)
		);
	const sorted = (o) =>
		Object.fromEntries(Object.entries(o).sort((a, b) => a[0].localeCompare(b[0])));
	return {
		_comment: `Written by ${SELF_REL} --write from ${RULES_REL}; do not edit. app_deferred counts app occurrences whose rule states why they keep their name for now.`,
		total,
		files: files.size,
		by_class: sorted(byClass),
		by_class_and_area: Object.fromEntries(
			Object.entries(sorted(byArea)).map(([k, v]) => [k, sorted(v)])
		),
		by_rule: sorted(byRule),
		top_app_segments: top(segments.app, 60),
		top_unclassified_segments: top(segments[UNCLASSIFIED], 60)
	};
}

function loadCompiled() {
	return compileRules(
		JSON.parse(fs.readFileSync(path.join(repoPaths.REPO_ROOT, RULES_REL), 'utf8'))
	);
}

// ──────────────────────────────────────────────────────────────────────────────
// Self-test
// ──────────────────────────────────────────────────────────────────────────────

function selfTest() {
	const compiled = loadCompiled();
	const app = products.manifest.products.app;
	const former = app.former.find((entry) => !entry.folder_only);
	const layout = products.manifest.products.layout.current.display;
	const at = (file, text) => {
		const [hit] = occurrences(file, text);
		assert.ok(hit, `no hit in ${text}`);
		const rule = classify(compiled.rules, hit);
		return rule ? rule.class : UNCLASSIFIED;
	};
	const TOOL_FILE = repoPaths.rel('tools', 'x.cjs');
	assert.equal(occurrences('x', `${app.current.display} ${app.current.slug}`).length, 0);
	assert.equal(at(TOOL_FILE, `see https://${LAYOUT_SLUG}.fr/lab`), 'domain');
	assert.equal(at(TOOL_FILE, `id = "${products.manifest.reverse_dns.current}.app"`), 'reverse_dns');
	assert.equal(
		at(TOOL_FILE, `git clone https://${identifiers.hosts.github}/adrienm7/${LAYOUT_SLUG}`),
		'repo'
	);
	assert.equal(at(TOOL_FILE, `exe = "${former.file_stem}.exe"`), 'app');
	assert.equal(at(TOOL_FILE, `variant = "${LAYOUT_SLUG}_base"`), 'layout');
	assert.equal(at(TOOL_FILE, `the ${layout} Lab editor`), 'lab');
	assert.equal(at('CHANGELOG.md', `${former.file_stem}.exe`), 'former_record');
	const occ = occurrences('x', `a\nb ${LAYOUT_SLUG}_nav_owner.dll c`);
	assert.deepEqual(
		{ lineNo: occ[0].lineNo, segment: occ[0].segment },
		{ lineNo: 2, segment: `${LAYOUT_SLUG}_nav_owner` }
	);
	assert.throws(() =>
		compileRules({
			schema: 1,
			exclude: [],
			areas: [],
			rules: [{ id: 'x', class: 'nope', why: 'w', line: 'a' }]
		})
	);
	assert.throws(() =>
		compileRules({
			schema: 1,
			exclude: [],
			areas: [],
			rules: [{ id: 'x', class: 'layout', why: 'w' }]
		})
	);
	console.log('product-name occurrences self-test: OK');
}

// ──────────────────────────────────────────────────────────────────────────────
// CLI
// ──────────────────────────────────────────────────────────────────────────────

function main(argv) {
	if (argv.includes('--self-test')) return selfTest();
	const compiled = loadCompiled();
	const listAt = argv.indexOf('--list');
	if (listAt !== -1) {
		const wanted = argv[listAt + 1];
		const ruleAt = argv.indexOf('--rule');
		const areaAt = argv.indexOf('--area');
		const ruleId = ruleAt === -1 ? null : argv[ruleAt + 1];
		const areaId = areaAt === -1 ? null : argv[areaAt + 1];
		const lines = [];
		scan(compiled, (hit, rule, area) => {
			const cls = rule ? (rule.deferred ? 'app_deferred' : rule.class) : UNCLASSIFIED;
			if (cls !== wanted && !(wanted === 'app' && cls === 'app_deferred' && ruleId)) return;
			if (ruleId && (!rule || rule.id !== ruleId)) return;
			if (areaId && area !== areaId) return;
			lines.push(`${hit.file}:${hit.lineNo}:${hit.segment}\t${hit.line.trim().slice(0, 160)}`);
		});
		process.stdout.write(lines.join('\n') + (lines.length ? '\n' : ''));
		return;
	}
	const summary = summarize(compiled);
	if (argv.includes('--write')) {
		fs.writeFileSync(
			path.join(repoPaths.REPO_ROOT, REPORT_REL),
			JSON.stringify(summary, null, '\t') + '\n'
		);
		console.log(`Wrote ${REPORT_REL}.`);
	}
	console.log(`${summary.total} occurrences in ${summary.files} files.`);
	for (const [cls, n] of Object.entries(summary.by_class)) console.log(`  ${cls}: ${n}`);
}

if (require.main === module) main(process.argv.slice(2));

module.exports = { compileRules, classify, occurrences, expandNames, summarize };
