// tools/test/test-gesture-row-reason-length.cjs

/**
 * ==============================================================================
 * MODULE: Greyed Gesture Rows Stay Short
 * DESCRIPTION:
 * A gesture slot that cannot run (not configured or not verified on Windows,
 * taken or not verified on macOS, beyond what the touchpad counts on Linux)
 * is greyed in the Gestures menu with a reason. Windows used to append the
 * whole reason, about 150 characters with its recovery step, to each of its
 * ten rows, and Linux the whole platform reason to each unreachable slot, so
 * the menu grew as wide as a paragraph (maintainer request, 2026-12-03).
 * A row now shows only the head of its reason (the text before its first
 * colon, the renderers' reason head); the whole reason stays in the
 * « Infos… » dialog (Windows) or the row's tooltip (macOS and Linux).
 * This gate holds, in every locale, each head under MAX_HEAD characters and
 * each recovery-bearing reason longer than its head, and checks that the
 * drivers hand the reason as a key rather than as label text.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/products.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const SP = path.join(ROOT, 'static', 'ergopti_plus');
const LOCALES = path.join(SP, '_shared', 'core', 'i18n', 'data', 'locales');

// The widest reason head a greyed gesture row may carry, in characters.
const MAX_HEAD = 32;

// Reasons whose row shows the head and whose dialog or tooltip the rest.
const HEADED = [
	'gestures.system.slot_unavailable',
	'gestures.system.slot_unverified',
	'platform_reason.touchpad_cannot_count_that_many'
];
// Short suffixes macOS appends whole; its « Infos… » dialog explains them.
const SUFFIXES = ['menu.gestures.slot_taken_by_macos', 'menu.gestures.slot_unverified_macos'];

// Each driver row that must name its reason by key, never by text.
const DRIVER_SITES = [
	{
		file: 'windows/gestures/ui/menu/gestures.ahk',
		has: 'Row["disabled_reason_key"] := ReasonKey',
		lacks: '" — " . Reason'
	},
	{
		file: 'linux/gestures/ui/menu/gestures.lua',
		has: 'disabled_reason_key = "platform_reason.touchpad_cannot_count_that_many"',
		lacks: 'i18n_safe("platform_reason.touchpad_cannot_count_that_many")'
	}
];

/**
 * The head the renderers show: the text before the first ASCII or full-width colon.
 * @param {string} text A translated reason.
 * @returns {string|null} The trimmed head, or null when the text has no colon.
 */
function reasonHead(text) {
	const cuts = [':', '：'].map((mark) => text.indexOf(mark)).filter((at) => at >= 0);
	if (cuts.length === 0) return null;
	return text.slice(0, Math.min(...cuts)).trim();
}

const problems = [];
const files = fs.readdirSync(LOCALES).filter((name) => name.endsWith('.json'));
assert.equal(files.length, 21, 'the 21 locales are present');
for (const name of files) {
	const strings = fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES, name), 'utf8')));
	const locale = name.slice(0, -'.json'.length);
	for (const key of HEADED) {
		const text = strings[key];
		if (typeof text !== 'string') {
			problems.push(`${locale}: ${key} is missing`);
			continue;
		}
		const head = reasonHead(text);
		if (head === null || head === '') problems.push(`${locale}: ${key} has no head before a colon`);
		else if ([...head].length > MAX_HEAD)
			problems.push(
				`${locale}: the head of ${key} is ${[...head].length} characters (« ${head} »)`
			);
		else if ([...text].length <= [...head].length + 1)
			problems.push(`${locale}: ${key} holds no explanation after its head`);
	}
	for (const key of SUFFIXES) {
		const text = strings[key];
		if (typeof text !== 'string') problems.push(`${locale}: ${key} is missing`);
		else if ([...text].length > MAX_HEAD)
			problems.push(`${locale}: ${key} is ${[...text].length} characters (« ${text} »)`);
	}
}
for (const site of DRIVER_SITES) {
	const source = fs.readFileSync(path.join(SP, site.file), 'utf8');
	if (!source.includes(site.has)) problems.push(`${site.file} no longer hands the reason as a key`);
	if (source.includes(site.lacks))
		problems.push(`${site.file} writes the whole reason into the label`);
}

assert.deepEqual(problems, [], problems.join('\n'));
console.log(
	`PASS test-gesture-row-reason-length (${HEADED.length + SUFFIXES.length} reasons, ${files.length} locales, head <= ${MAX_HEAD})`
);
