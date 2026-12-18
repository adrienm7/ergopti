// tools/test/test-keep-awake-text-names-no-key.cjs

/**
 * ==============================================================================
 * MODULE: Keep-Awake Text Names No Key
 * DESCRIPTION:
 * Keep-awake is an action. Ctrl+M is only its default binding: the user can
 * move it to another shortcut or a gesture, or bind it to nothing. A text that
 * names Ctrl+M is wrong as soon as the binding changes, and any physical input
 * ends a running session anyway, so the start notice says only that the mode
 * is on (maintainer correction, 2026-12-10).
 *
 * WHY IT EXISTS: the macOS banner read « ☕ Keep-awake actif — Ctrl+M pour
 * désactiver », the Linux notice told the user to run the action again, and
 * the metrics tips, the library subtitle and its « Utiliser pour Ctrl+M »
 * button all named the default key. This gate checks, in every locale, that
 * no string names Ctrl+M, that the one start notice carries no instruction,
 * that the retired notice keys stay gone, and that the three drivers show
 * that one notice.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/products.cjs');

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..', '..');
const PLUS = path.join(ROOT, 'static', 'ergopti_plus');
const LOCALES = path.join(PLUS, '_shared', 'core', 'i18n', 'data', 'locales');

// A floor, so a scan that reads nothing cannot pass.
const MIN_LOCALES = 21;

// The one start notice the three drivers show.
const START_KEY = 'keepawake.started';

// Notice keys that named a key or told the user how to stop the mode.
const RETIRED_KEYS = ['shortcuts.keep_awake_on', 'shortcuts.keep_awake_inhibitor_on'];

// Ctrl+M in the spellings the catalogues used (Strg is German), and the macOS glyph.
const NAMES_CTRL_M = /(?:\b(?:Ctrl|Strg|Control)\s*\+\s*M\b|⌃\s*M\b)/u;

// A clause after a dash is where the start notice used to say how to stop it.
const INSTRUCTION_SEPARATOR = /\s[—–-]\s/u;

// Each driver's start notice source and the call it must make with START_KEY.
const DRIVERS = [
	['windows', 'windows/shortcuts/engine/win.ahk', `t("${START_KEY}")`],
	['macos', 'macos/shortcuts/engine/actions/system.lua', `i18n.get("${START_KEY}")`],
	['linux', 'linux/shortcuts/engine/keep_awake.lua', `notify("${START_KEY}")`]
];

const errors = [];
const files = fs
	.readdirSync(LOCALES)
	.filter((f) => f.endsWith('.json'))
	.sort();
if (files.length < MIN_LOCALES) {
	errors.push(`found ${files.length} locale catalogue(s), expected at least ${MIN_LOCALES}`);
}

let scanned = 0;
for (const file of files) {
	const catalogue = fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES, file), 'utf8')));
	for (const [key, value] of Object.entries(catalogue)) {
		if (typeof value !== 'string') continue;
		scanned += 1;
		if (NAMES_CTRL_M.test(value)) {
			errors.push(
				`${file}: ${key} names Ctrl+M, the keep-awake action's default binding:\n        ${value}`
			);
		}
	}
	const start = catalogue[START_KEY];
	if (typeof start !== 'string' || start.trim() === '') {
		errors.push(`${file}: ${START_KEY} is missing`);
	} else if (INSTRUCTION_SEPARATOR.test(start)) {
		errors.push(`${file}: ${START_KEY} adds an instruction after a dash: ${start}`);
	}
	for (const key of RETIRED_KEYS) {
		if (key in catalogue) errors.push(`${file}: retired key ${key} is back`);
	}
}

for (const [driver, relative, call] of DRIVERS) {
	const source = fs.readFileSync(path.join(PLUS, relative), 'utf8');
	if (!source.includes(call))
		errors.push(`${driver}: ${relative} no longer shows ${START_KEY} (${call})`);
	for (const key of RETIRED_KEYS) {
		if (source.includes(`"${key}"`))
			errors.push(`${driver}: ${relative} still shows retired key ${key}`);
	}
}

if (scanned === 0 && errors.length === 0)
	errors.push('no locale string was scanned — the gate compared nothing');

if (errors.length > 0) {
	console.error('\x1b[31m[FAIL] a keep-awake text names a fixed key or an instruction:\x1b[0m');
	for (const e of errors) console.error('    - ' + e);
	process.exit(1);
}

console.log(
	`\x1b[32m[OK] ${scanned} string(s) in ${files.length} locale(s) name no Ctrl+M, and the three drivers ` +
		`show the plain ${START_KEY} notice.\x1b[0m`
);
