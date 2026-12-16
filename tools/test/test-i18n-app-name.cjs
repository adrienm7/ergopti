// tools/test/test-i18n-app-name.cjs

/**
 * ==============================================================================
 * MODULE: Application Name In User Text
 * DESCRIPTION:
 * The application is named by manifest/products.json `products.app`, the
 * keyboard layout by `products.layout`. Texts that can only mean the
 * application (its remapping engine, its Ollama, its uninstall, its field
 * report...) must never name it with the layout's name, in any locale.
 *
 * ROOT CAUSE ENCODED:
 * The 1.2.0 dialog « Installer le moteur de remappage d’Ergopti » and about a
 * hundred other strings per locale still called the application by the layout's
 * name after the rename (field log 2026-12-16): nothing told an application
 * text from a layout text, so the rename's find-and-replace stopped at the
 * ambiguous word. The prefixes below hold texts about the application only; a
 * key whose text names both stays outside them.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..', '..');
const LOCALES = path.join(
	ROOT,
	'static',
	'ergopti_plus',
	'_shared',
	'core',
	'i18n',
	'data',
	'locales'
);
const products = JSON.parse(
	fs.readFileSync(path.join(ROOT, 'manifest', 'products.json'), 'utf8')
).products;
const LAYOUT = products.layout.current.display;
const APP = products.app.current.display;

// Key prefixes whose texts can only mean the application.
const APPLICATION_PREFIXES = [
	'karabiner.owned_',
	'karabiner.install_progress.',
	'karabiner.vhid_update.',
	'menu.tapholds.owned_',
	'menu.llm.ollama_runtime.',
	'ollama.uninstall.',
	'dialog.uninstall.',
	'field_report.',
	'network.relay.',
	'system.curl.',
	'apps.cloner.'
];

const escaped = LAYOUT.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
// The layout's name standing alone: not the start of a longer word (the app's
// own name included), not « Ergopti+ » nor the Lab, and not a Germanic genitive
// of it, which names the layout's owner the same way.
const BARE = new RegExp(`${escaped}(?![\\p{L}\\p{N}_+➕])(?!\\s?Lab)|\\b${escaped}s\\b`, 'u');
// CJK particles follow the name without a space.
const CJK = new RegExp(`${escaped}(?=[\\u3000-\\u9fff\\uac00-\\ud7af])`, 'u');

if (!APP.startsWith(LAYOUT) || APP === LAYOUT) {
	throw new Error(
		`The checks assume the application name extends the layout's (${APP}, ${LAYOUT}).`
	);
}

const errors = [];
let checked = 0;
for (const file of fs
	.readdirSync(LOCALES)
	.filter((name) => name.endsWith('.json'))
	.sort()) {
	const catalogue = JSON.parse(fs.readFileSync(path.join(LOCALES, file), 'utf8'));
	for (const [key, value] of Object.entries(catalogue)) {
		if (typeof value !== 'string' || !APPLICATION_PREFIXES.some((prefix) => key.startsWith(prefix)))
			continue;
		checked += 1;
		if (BARE.test(value) || CJK.test(value)) {
			errors.push(
				`${file} ${key}: names the application « ${LAYOUT} » instead of « ${APP} »: ${value.slice(0, 90)}`
			);
		}
	}
}

if (checked === 0) errors.push('No application text was checked: the prefixes match no key.');
if (errors.length > 0) {
	console.error(errors.join('\n'));
	console.error(`\n${errors.length} application text(s) use the layout's name.`);
	process.exit(1);
}
console.log(`OK: ${checked} application texts across the locales name ${APP}.`);
