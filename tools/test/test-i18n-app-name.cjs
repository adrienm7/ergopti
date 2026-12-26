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
 * key whose text names both stays outside them. Since 2026-12-17 the texts
 * name the products through {@app} and {@layout}, so an application text must
 * not hold {@layout}.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const repoPaths = require('../lib/repo-paths.cjs');
const LOCALES = repoPaths.abs('ergoptia.shared', 'core', 'i18n', 'data', 'locales');
const products = require('../lib/product/products.cjs').manifest.products;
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

// The texts name the products through placeholders (test-i18n-product-placeholders.cjs):
// an application text must never take the layout's.
const LAYOUT_PLACEHOLDER = /\{@layout\}/;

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
		if (LAYOUT_PLACEHOLDER.test(value)) {
			errors.push(
				`${file} ${key}: names the application with the layout's {@layout} (« ${LAYOUT} ») instead of {@app} (« ${APP} »): ${value.slice(0, 90)}`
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
