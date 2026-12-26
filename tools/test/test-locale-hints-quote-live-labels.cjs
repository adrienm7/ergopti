// tools/test/test-locale-hints-quote-live-labels.cjs

/**
 * ==============================================================================
 * MODULE: A Hint That Names A Menu Row Quotes Its Current Label
 * DESCRIPTION:
 * Some messages tell the user where to click: « icône → 📊 Métriques →
 * « Activer les métriques » ». Such a path is only useful while every step it
 * quotes is the label the tray actually draws, in the same locale.
 *
 * WHY IT EXISTS: the Metrics switch became a checkbox labelled « Activer les
 * métriques », and the Windows dialog shown when Metrics is off went on sending
 * users to « ❌ Métriques désactivées (cliquer pour activer) », a row that no
 * longer exists in any language. Nothing links the two strings, so nothing
 * noticed. The same drift sent AI messages to an « AI menu » whose tray label
 * is « ✨ Intelligence artificielle ». Each pair below is a hint and the label
 * keys it must quote; a prose hint may drop the label's leading icon.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/product/products.cjs');

const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const LOCALES = path.join(ROOT, repoPaths.rel('i18n'), 'data', 'locales');

// A floor, so a scan that reads nothing cannot pass.
const MIN_LOCALES = 21;

// A label's leading icon and its space, which a sentence naming the menu omits.
const LEADING_ICON = /^\p{Extended_Pictographic}\uFE0F?\s+/u;

// Each hint and the menu labels, in click order, it must quote verbatim; with
// withoutIcon, the labels are quoted without their leading icon.
const HINTS = [
	...[
		'dialog.action_picker.count_default',
		'mlx.repair_reveal_hint',
		'mlx.cause_unsupported_alternatives',
		'ollama.runtime_missing_body'
	].map((hint) => ({ hint, labels: ['menu.llm.title'], withoutIcon: true }))
];

const errors = [];
const files = fs
	.readdirSync(LOCALES)
	.filter((f) => f.endsWith('.json'))
	.sort();
if (files.length < MIN_LOCALES) {
	errors.push(`found ${files.length} locale catalogue(s), expected at least ${MIN_LOCALES}`);
}

let checked = 0;
for (const file of files) {
	const catalogue = fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES, file), 'utf8')));
	for (const { hint, labels, withoutIcon } of HINTS) {
		const text = catalogue[hint];
		if (typeof text !== 'string' || text === '') {
			errors.push(`${file}: ${hint} is missing`);
			continue;
		}
		let from = 0;
		for (const key of labels) {
			const raw = catalogue[key];
			if (typeof raw !== 'string' || raw === '') {
				errors.push(`${file}: ${key} is missing, so ${hint} has nothing to quote`);
				continue;
			}
			const label = withoutIcon ? raw.replace(LEADING_ICON, '') : raw;
			if (withoutIcon && label === raw) {
				errors.push(
					`${file}: ${key} ("${raw}") has no leading icon to drop — update ${hint}'s pairing`
				);
				continue;
			}
			const at = text.indexOf(label, from);
			if (at < 0) {
				errors.push(
					`${file}: ${hint} does not quote ${key} ("${label}") after the step before it — it sends the ` +
						`user to a row the tray does not draw:\n        ${text}`
				);
				continue;
			}
			from = at + label.length;
			checked += 1;
		}
	}
}

if (checked === 0 && errors.length === 0) {
	errors.push('no hint was checked — the gate compared nothing');
}

if (errors.length > 0) {
	console.error('\x1b[31m[FAIL] a hint quotes a menu label the tray no longer draws:\x1b[0m');
	for (const e of errors) console.error('    - ' + e);
	process.exit(1);
}

console.log(
	`\x1b[32m[OK] ${HINTS.length} hint(s) quote the live menu labels in ${files.length} locale(s) ` +
		`(${checked} quotation(s) checked).\x1b[0m`
);
