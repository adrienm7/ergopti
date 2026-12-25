// tools/test/test-locale-order-single-source.cjs
/**
 * ==============================================================================
 * MODULE: Locale Display-Order Single-Source Guard
 * DESCRIPTION:
 * Verifies that the language-menu display order is single-sourced from
 * _shared/core/i18n/data/locale_order.json and can never desync across the surfaces that
 * list locales:
 *   - The order array covers EXACTLY the locale JSON files shipped in
 *     _shared/core/i18n/data/locales/ (no missing, no extra, no duplicates) — so adding
 *     or removing a locale forces a matching order edit.
 *   - The macOS locale table (macos/_generated/locale_table.lua) is emitted in
 *     that order. It used to be hand-written in infra/i18n.lua, with the native
 *     NAMES hand-written in three places — and the Linux copy had fallen five
 *     locales behind, so both columns are generated now.
 *   - The Windows locale table (windows/_generated/locale_table.ahk) is emitted in
 *     that order.
 *   - The presentation film (driver-facts.mjs) and the Linux
 *     driver (linux/core/i18n/engine/i18n.lua) read locale_order.json at runtime rather
 *     than sorting on their own.
 *
 * ROOT CAUSE ENCODED:
 * The four surfaces each computed their own order (macOS: name in UTF-8 byte
 * order; Windows: StrCompare by name; Linux: alphabetical by code; site:
 * Latin-first localeCompare) so Čeština landed in a different place on each.
 * They now derive from one file; this gate keeps every surface pinned to it.
 * ==============================================================================
 */
'use strict';
const fs = require('fs');
const p = require('path');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = p.resolve(__dirname, '..', '..');
const SHARED = p.join(ROOT, 'apps/ergoptia/src/_shared');
const ORDER_PATH = p.join(SHARED, 'core/i18n/data/locale_order.json');
const LOCALES_DIR = p.join(SHARED, 'core/i18n/data/locales');

const errors = [];
const read = (rel) => fs.readFileSync(p.isAbsolute(rel) ? rel : p.join(ROOT, rel), 'utf-8');

// ── 1. The order file itself ────────────────────────────────────────────────
let order = [];
try {
	const doc = JSON.parse(read(ORDER_PATH));
	if (!Array.isArray(doc.order)) {
		errors.push('locale_order.json has no "order" array.');
	} else {
		order = doc.order;
	}
} catch (e) {
	errors.push(`locale_order.json is missing or invalid JSON: ${e.message}`);
}

if (order.length > 0) {
	const dupes = order.filter((c, i) => order.indexOf(c) !== i);
	if (dupes.length)
		errors.push(`locale_order.json has duplicate codes: ${[...new Set(dupes)].join(', ')}`);

	// ── 2. Exact coverage of the shipped locale files ───────────────────────
	const shipped = fs
		.readdirSync(LOCALES_DIR)
		.filter((f) => f.endsWith('.json') && !f.startsWith('_'))
		.map((f) => f.replace(/\.json$/, ''))
		.sort();
	const ordered = [...order].sort();
	const missing = shipped.filter((c) => !order.includes(c));
	const extra = order.filter((c) => !shipped.includes(c));
	if (missing.length)
		errors.push(`Locales shipped but absent from locale_order.json: ${missing.join(', ')}`);
	if (extra.length)
		errors.push(`Codes in locale_order.json with no locale file: ${extra.join(', ')}`);
	void ordered;

	// ── 3. macOS table declared in canonical order ──────────────────────────
	const luaCodes = [
		...read('apps/ergoptia/src/macos/_generated/locale_table.lua').matchAll(
			/code\s*=\s*"([a-z]+)"/g
		)
	].map((m) => m[1]);
	if (luaCodes.join(',') !== order.join(',')) {
		errors.push(
			`macOS locale table order != locale_order.json.\n    order.json: ${order.join(' ')}\n    generated : ${luaCodes.join(' ')}`
		);
	}

	// ── 4. Windows table declared in canonical order ────────────────────────
	const ahkCodes = [
		...read('apps/ergoptia/src/windows/_generated/locale_table.ahk').matchAll(/Code:\s*"([a-z]+)"/g)
	].map((m) => m[1]);
	if (ahkCodes.join(',') !== order.join(',')) {
		errors.push(
			`Windows locale table order != locale_order.json.\n    order.json: ${order.join(' ')}\n    generated : ${ahkCodes.join(' ')}`
		);
	}
}

// ── 5. The film + Linux read the shared file (do not roll their own order) ───────
const film = read(repoPaths.abs('video', 'src', 'common', 'scripts', 'driver-facts.mjs'));
if (!/locale_order\.json/.test(film)) {
	errors.push(
		'driver-facts.mjs does not read locale_order.json — it must single-source the order.'
	);
}
const linux = read('apps/ergoptia/src/linux/core/i18n/engine/i18n.lua');
if (!/locale_order\.json/.test(linux)) {
	errors.push(
		'linux/core/i18n/engine/i18n.lua does not read locale_order.json — it must single-source the order.'
	);
}

// ── 6. No generator or build tool counts the locales with a literal ──────────
// Three refused to run once a language was added (« expected 21 locales, found
// 22 »): a count comes from locale-set.cjs.
const TYPED_COUNT = /\b(?:length|size)\s*[!=]==?\s*21\b/;
if (!TYPED_COUNT.test('codes.length !== 21')) errors.push('the typed-count check matches nothing.');
let toolsRead = 0;
for (const folder of ['tools.lib', 'tools.build', 'tools.codegen']) {
	const dir = repoPaths.abs(folder);
	const before = toolsRead;
	for (const name of fs.readdirSync(dir, { recursive: true })) {
		if (!/\.(?:cjs|js|mjs)$/.test(name)) continue;
		toolsRead++;
		if (TYPED_COUNT.test(read(p.join(dir, name))))
			errors.push(`${name} types the number of locales; read locale-set.cjs.`);
	}
	// Each folder on its own: one read at a single level hides behind the others.
	if (toolsRead - before < 50) errors.push(`only ${toolsRead - before} tools were read in ${dir}.`);
}

// ── Report ───────────────────────────────────────────────────────────────────
if (errors.length) {
	console.error('✗ locale display-order single-source guard FAILED:\n');
	for (const e of errors) console.error('  • ' + e);
	process.exit(1);
}
console.log(
	`✓ locale display order single-sourced from locale_order.json (${order.length} locales, 4 surfaces pinned).`
);
