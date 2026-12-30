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
 * rule states either the `step` of rename-app-names.cjs that renames it, or a
 * `defer` reason, counted apart; an occurrence no rule matches is reported as
 * unclassified.
 *
 * Each source counts once: the exact copies the build keeps of a package (the
 * module mounts, the mirrored folders) are left out, as they follow their source.
 * Until 2026-12-29 they were counted, so every move into a package raised the
 * count of names to rename without adding one.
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
const identifiers = require('../lib/product/identifiers.cjs');
const products = require('../lib/product/products.cjs');
const {
	RULES_REL,
	classify,
	compileRules,
	escapeRegExp,
	expandNames,
	expandPath,
	readRules
} = require('./product-name-rules.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { mountOutputs } = require('../build/build-module-mounts.cjs');
const { mirrorOutputs } = require('../build/build-remote-mirrors.cjs');

// This script, by its repository path.
const SELF_REL = repoPaths.rel('tools', 'audit', path.basename(__filename));
const REPORT_REL = repoPaths.rel('docs.audits', 'product-name-occurrences.json');
const UNCLASSIFIED = 'unclassified';

// The layout's name, from the manifest, matched case-insensitively and never as
// the start of the application's name.
const LAYOUT_SLUG = products.name('layout', 'slug');
const APP_SLUG = products.name('app', 'slug');

/** Matches the layout's name where it does not start the application's. */
function nameHit(layout, app) {
	if (app === layout)
		throw new Error(`The inventory cannot tell the app from the layout: both are ${app}.`);
	const ending = app.startsWith(layout) ? `(?!${escapeRegExp(app.slice(layout.length))})` : '';
	return new RegExp(`${escapeRegExp(layout)}${ending}`, 'gi');
}

const HIT = nameHit(LAYOUT_SLUG, APP_SLUG);
const SEGMENT_CHAR = /[\p{L}\p{N}_+➕-]/u;
const SPAN_CHAR = /[\p{L}\p{N}_+➕\-./\\@:]/u;
// Characters of line context kept on each side of a hit.
const LINE_WINDOW = 240;
// Characters of phrase context (`near`) kept on each side of a hit: a clause, so
// the words of another sentence of a long line say nothing about this one.
const NEAR_WINDOW = 60;
// What a wrapped comment or list puts between two words of one sentence.
const WRAP = /\s*\n\s*(?:--+|\/\/+|#+|;+|\*+|>)?\s*/g;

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
	// Neither character class holds a line break, so a cut never leaves its line.
	while (a > min && accepts.test(text[a - 1])) a--;
	while (b < max && accepts.test(text[b])) b++;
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
 * The phrase around a hit, read across the line breaks and the comment marks of
 * a wrapped sentence, the hit itself between ⟦ and ⟧.
 * @returns {string}
 */
function phrase(text, start, end) {
	const flat = (part) => part.replace(WRAP, ' ');
	// Twice the window is cut first: the marks of a wrapped line take room.
	const before = flat(text.slice(Math.max(0, start - 2 * NEAR_WINDOW), start));
	const after = flat(text.slice(end, end + 2 * NEAR_WINDOW));
	return `${before.slice(-NEAR_WINDOW)}⟦${text.slice(start, end)}⟧${after.slice(0, NEAR_WINDOW)}`;
}

/**
 * Every occurrence in one file's text.
 * @param {string} file Repository-relative path.
 * @param {string} text File content.
 * @returns {{file: string, index: number, lineNo: number, segment: string, whole: string,
 *   span: string, near: string, line: string}[]}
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
			index: m.index,
			lineNo,
			segment: tail(text, m.index, end),
			whole: around(text, m.index, end, SEGMENT_CHAR),
			span: around(text, m.index, end, SPAN_CHAR),
			near: phrase(text, m.index, end),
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
 * @param {string} root The checkout scanned.
 */
function scan(compiled, visit, root) {
	// git grep lists the text files holding the name without reading the whole
	// tree in Node (it skips binaries itself, -I).
	// Git lists them in path order.
	const copies = new Set([
		...mountOutputs('sources'),
		...mountOutputs('generated'),
		...mirrorOutputs()
	]);
	const files = gitPaths(root, ['grep', '-z', '-l', '-I', '-i', '-e', LAYOUT_SLUG]).filter(
		(f) => !copies.has(f) && !compiled.exclude.some((re) => re.test(f))
	);
	for (const file of files) {
		const text = fs.readFileSync(path.join(root, file), 'utf8');
		const area = (compiled.areas.find((a) => a.path.some((re) => re.test(file))) || { id: 'other' })
			.id;
		for (const hit of occurrences(file, text)) visit(hit, classify(compiled.rules, hit), area);
	}
}

/**
 * Builds the summary: counts per class, per class and area, per rule, and the
 * most frequent unclassified and app segments.
 * @param {object} compiled Compiled rules.
 * @param {string} [root] The checkout scanned, this repository by default.
 * @returns {object}
 */
function summarize(compiled, root = repoPaths.REPO_ROOT) {
	const byClass = {};
	const byArea = {};
	const byRule = {};
	const segments = { [UNCLASSIFIED]: {}, app: {} };
	let total = 0;
	const files = new Set();
	scan(
		compiled,
		(hit, rule, area) => {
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
		},
		root
	);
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

function loadCompiled(root) {
	return compileRules(readRules(root));
}

// ──────────────────────────────────────────────────────────────────────────────
// Self-test
// ──────────────────────────────────────────────────────────────────────────────

function selfTest(root) {
	const compiled = loadCompiled(root);
	const app = products.manifest.products.app;
	const former = app.former.find((entry) => !entry.folder_only);
	const layout = products.manifest.products.layout.current.display;
	const at = (file, text) => {
		const [hit] = occurrences(file, text);
		const rule = classify(compiled.rules, hit);
		return rule ? rule.class : UNCLASSIFIED;
	};
	const TOOL_FILE = repoPaths.rel('tools', 'x.cjs');
	assert.equal(at(TOOL_FILE, `see https://${LAYOUT_SLUG}.fr/lab`), 'domain');
	assert.equal(at(TOOL_FILE, `id = "${products.manifest.reverse_dns.current}.app"`), 'reverse_dns');
	assert.equal(
		at(TOOL_FILE, `git clone https://${identifiers.hosts.github}/adrienm7/${LAYOUT_SLUG}`),
		'repo'
	);
	assert.equal(at(TOOL_FILE, `exe = "${former.file_stem}.exe"`), 'former_record');
	assert.equal(at(TOOL_FILE, `// quit ${layout} first`), 'app');
	assert.equal(at(TOOL_FILE, `variant = "${LAYOUT_SLUG}_base"`), 'layout');
	assert.equal(at(TOOL_FILE, `the ${layout} Lab editor`), 'lab');
	assert.equal(at('CHANGELOG.md', `${former.file_stem}.exe`), 'former_record');
	console.log('product-name occurrences self-test: OK');
}

// ──────────────────────────────────────────────────────────────────────────────
// CLI
// ──────────────────────────────────────────────────────────────────────────────

/**
 * Runs one command line.
 * @param {string[]} argv The command line.
 * @param {{root?: string}} [input] The checkout read and written, this repository by default.
 */
function main(argv, { root = repoPaths.REPO_ROOT } = {}) {
	if (argv.includes('--self-test')) return selfTest(root);
	const compiled = loadCompiled(root);
	const listAt = argv.indexOf('--list');
	if (listAt !== -1) {
		const wanted = argv[listAt + 1];
		const ruleAt = argv.indexOf('--rule');
		const areaAt = argv.indexOf('--area');
		const ruleId = ruleAt === -1 ? null : argv[ruleAt + 1];
		const areaId = areaAt === -1 ? null : argv[areaAt + 1];
		const lines = [];
		scan(
			compiled,
			(hit, rule, area) => {
				const cls = rule ? (rule.deferred ? 'app_deferred' : rule.class) : UNCLASSIFIED;
				if (cls !== wanted && !(wanted === 'app' && cls === 'app_deferred' && ruleId)) return;
				if (ruleId && (!rule || rule.id !== ruleId)) return;
				if (areaId && area !== areaId) return;
				lines.push(`${hit.file}:${hit.lineNo}:${hit.segment}\t${hit.line.trim().slice(0, 160)}`);
			},
			root
		);
		process.stdout.write(lines.join('\n') + (lines.length ? '\n' : ''));
		return;
	}
	const summary = summarize(compiled, root);
	if (argv.includes('--write')) {
		fs.writeFileSync(path.join(root, REPORT_REL), JSON.stringify(summary, null, '\t') + '\n');
		console.log(`Wrote ${REPORT_REL}.`);
	}
	console.log(`${summary.total} occurrences in ${summary.files} files.`);
	for (const [cls, n] of Object.entries(summary.by_class)) console.log(`  ${cls}: ${n}`);
}

if (require.main === module) main(process.argv.slice(2));

module.exports = {
	compileRules,
	classify,
	occurrences,
	expandNames,
	expandPath,
	summarize,
	main,
	nameHit,
	readRules,
	scan
};
