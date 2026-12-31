// tools/codegen/app/codegen-locale-tables.cjs

/**
 * ==============================================================================
 * MODULE: Locale Table Codegen
 * DESCRIPTION:
 * Emits each driver's language-menu table from the two shared sources:
 * locale_order.json (display order) and locale_names.json (native name + flag),
 * and beside it the variants of a language (French of Canada), which only the
 * settings about how the user writes offer.
 *
 * WHY THIS EXISTS:
 * The order was already single-sourced and gated. The NAMES were not — three
 * hand-maintained tables, and one of them had silently fallen behind: the Linux
 * `display_name()` map carried 16 of the 21 locales, and its lookup ends in
 * `return names[code] or code`. So `da`, `no`, `cs`, `he` and `hi` rendered in
 * the Linux language menu as those raw two-letter codes, sitting between
 * `Nederlands` and `Русский`, while the other sixteen showed their native names.
 * Nothing failed; five rows just looked like a bug nobody had filed.
 *
 * macOS and Windows agreed on all 21 names, which is what made the shared file
 * derivable rather than a judgment call.
 *
 * WHAT STAYS PER-DRIVER:
 * The presentation column. macOS and Linux show a flag emoji; Windows shows a
 * "[XX]" tag, because flag emoji do not render in Win32 menus — that is a real
 * platform constraint, not drift, so the generator emits the right column for
 * each target rather than forcing one representation on all three. The Windows
 * tag is derived from the code and therefore carries no data of its own.
 *
 * USAGE:  node tools/codegen/app/codegen-locale-tables.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { appPath } = require('../../lib/paths.cjs');
const { quoteAhk, quoteLua } = require('../../lib/text/text-escape.cjs');

const ROOT = path.resolve(__dirname, '..', '..', '..');
const SHARED = appPath('common');

const order = JSON.parse(
	fs.readFileSync(path.join(SHARED, 'core/i18n/data/locale_order.json'), 'utf8')
).order;
const { locales: names, variants } = JSON.parse(
	fs.readFileSync(path.join(SHARED, 'core/i18n/data/locale_names.json'), 'utf8')
);

// Fail before writing anything: a locale in the order with no name would emit a
// table whose row is silently blank, which is the failure being fixed.
const missing = order.filter((c) => !names[c] || !names[c].name);
if (missing.length > 0) {
	console.error(
		`[ERROR] locale_order.json lists ${missing.join(', ')} but locale_names.json has no name for ` +
			'them — every ordered locale needs a native name or its menu row renders as a bare code.'
	);
	process.exit(1);
}
const extra = Object.keys(names).filter((c) => !order.includes(c));
if (extra.length > 0) {
	console.error(
		`[ERROR] locale_names.json names ${extra.join(', ')}, which locale_order.json does not list — ` +
			'an unordered locale never appears in any menu, so the name is unreachable.'
	);
	process.exit(1);
}

const broken = Object.keys(variants).filter((code) => {
	const { of, name, flag } = variants[code];
	return !order.includes(of) || order.includes(code) || !name || !flag;
});
if (broken.length > 0) {
	console.error(
		`[ERROR] locale_names.json: the variant(s) ${broken.join(', ')} need an ordered language (« of »), ` +
			'a name, a flag, and a code no interface language has.'
	);
	process.exit(1);
}

/**
 * Pads an already-quoted token to a fixed display width, counting codepoints.
 *
 * The padding goes AFTER the closing quote, never inside the string. The
 * hand-written tables this replaces aligned that way; padding inside would put
 * trailing spaces into the name the menu actually renders — invisible in a diff
 * and visible in the UI.
 */
function padToken(token, width) {
	const len = Array.from(token).length;
	return token + ' '.repeat(Math.max(0, width - len));
}

const HEADER_WHY = [
	'The display ORDER comes from common/core/i18n/data/locale_order.json and the native',
	'names from common/core/i18n/data/locale_names.json. Both are shared, because three',
	'hand-maintained copies is how the Linux table came to hold 16 of 21 locales',
	'— its five missing rows rendered as bare two-letter codes in the menu.'
];

// ── macOS: { code, flag, name } ─────────────────────────────────────────────

function emitMacos() {
	const rows = order.map((c) => {
		const e = names[c];
		return `\t{ code = ${quoteLua(c)}, flag = ${quoteLua(e.flag)}, name = ${padToken(quoteLua(e.name), 14)} },`;
	});
	return (
		'--- _generated/locale_table.lua\n' +
		'--- AUTO-GENERATED from common/core/i18n/data/locale_order.json + locale_names.json.\n' +
		'--- DO NOT EDIT BY HAND — run `npm run codegen:locale-tables` to refresh.\n' +
		'\n' +
		'--- ==============================================================================\n' +
		'--- MODULE: Locale Table (macOS)\n' +
		'--- DESCRIPTION:\n' +
		'--- The language menu rows, in canonical display order.\n' +
		'---\n' +
		HEADER_WHY.map((l) => '--- ' + l).join('\n') +
		'\n' +
		'--- ==============================================================================\n' +
		'\n' +
		'return {\n' +
		rows.join('\n') +
		'\n}\n'
	);
}

// ── Linux: code → name (its menu resolves the flag separately) ──────────────

function emitLinux() {
	const rows = order.map(
		(c) =>
			`\t{ code = ${quoteLua(c)}, flag = ${quoteLua(names[c].flag)}, name = ${quoteLua(names[c].name)} },`
	);
	return (
		'--- _generated/locale_table.lua\n' +
		'--- AUTO-GENERATED from common/core/i18n/data/locale_order.json + locale_names.json.\n' +
		'--- DO NOT EDIT BY HAND — run `npm run codegen:locale-tables` to refresh.\n' +
		'\n' +
		'--- ==============================================================================\n' +
		'--- MODULE: Locale Table (Linux)\n' +
		'--- DESCRIPTION:\n' +
		'--- The language menu rows, in canonical display order.\n' +
		'---\n' +
		HEADER_WHY.map((l) => '--- ' + l).join('\n') +
		'\n' +
		'--- ==============================================================================\n' +
		'\n' +
		'return {\n' +
		rows.join('\n') +
		'\n}\n'
	);
}

// ── macOS and Linux: the variants, which no interface menu lists ────────────

function emitLuaVariants(system) {
	const rows = Object.entries(variants).map(
		([code, { name, flag }]) =>
			`\t{ code = ${quoteLua(code)}, flag = ${quoteLua(flag)}, name = ${quoteLua(name)} },`
	);
	return (
		'--- _generated/locale_variants.lua\n' +
		'--- AUTO-GENERATED from common/core/i18n/data/locale_names.json.\n' +
		'--- DO NOT EDIT BY HAND — run `npm run codegen:locale-tables` to refresh.\n' +
		'\n' +
		'--- ==============================================================================\n' +
		`--- MODULE: Locale Variants (${system})\n` +
		'--- DESCRIPTION:\n' +
		'--- The written varieties of a language that have no translation of their own. Kept\n' +
		'--- apart from the locale table, because the interface cannot be shown in one.\n' +
		'--- ==============================================================================\n' +
		'\n' +
		'return {\n' +
		rows.join('\n') +
		'\n}\n'
	);
}

// ── Windows: [XX] tag instead of a flag ─────────────────────────────────────

function emitWindows() {
	const row = (c, { name }) =>
		`\t\t{ Code: ${quoteAhk(c)}, Tag: ${quoteAhk(`[${c.toUpperCase()}]`)}, Name: ${padToken(quoteAhk(name), 14)} },`;
	const rows = order.map((c) => row(c, names[c]));
	return (
		'﻿; _generated/locale_table.ahk\n' +
		'; AUTO-GENERATED from common/core/i18n/data/locale_order.json + locale_names.json.\n' +
		'; DO NOT EDIT BY HAND — run `npm run codegen:locale-tables` to refresh.\n' +
		'#Requires AutoHotkey v2.0\n' +
		'\n' +
		'; ==============================================================================\n' +
		'; MODULE: Locale Table (Windows)\n' +
		'; DESCRIPTION:\n' +
		'; The language menu rows, in canonical display order.\n' +
		';\n' +
		HEADER_WHY.map((l) => '; ' + l).join('\n') +
		'\n' +
		'; The presentation column is a "[XX]" tag rather than a flag emoji, because\n' +
		'; flag emoji do not render in Win32 menus. It is derived from the code, so it\n' +
		'; carries no data of its own and cannot drift from one.\n' +
		'; ==============================================================================\n' +
		'\n' +
		'; A function, not a global initializer, so include order cannot matter.\n' +
		'LocaleTableData() {\n' +
		'\treturn [\n' +
		rows.join('\n') +
		'\n\t]\n' +
		'}\n' +
		'\n' +
		'; The written varieties of a language that have no translation of their own: the\n' +
		'; interface cannot be shown in one.\n' +
		'LocaleVariantData() {\n' +
		'\treturn [\n' +
		Object.entries(variants)
			.map(([c, variant]) => row(c, variant))
			.join('\n') +
		'\n\t]\n' +
		'}\n'
	);
}

const targets = [
	[appPath('macos/_generated/locale_table.lua'), emitMacos()],
	[appPath('linux/_generated/locale_table.lua'), emitLinux()],
	[appPath('macos/_generated/locale_variants.lua'), emitLuaVariants('macOS')],
	[appPath('linux/_generated/locale_variants.lua'), emitLuaVariants('Linux')],
	[appPath('windows/_generated/locale_table.ahk'), emitWindows()]
];

for (const [abs, content] of targets) {
	fs.mkdirSync(path.dirname(abs), { recursive: true });
	fs.writeFileSync(abs, content.replace(/\r\n/g, '\n'), 'utf8');
	console.log(`  wrote ${path.relative(ROOT, abs).split(path.sep).join('/')}`);
}

console.log(`[OK] locale tables generated for three drivers: ${order.length} locale(s) each.`);
