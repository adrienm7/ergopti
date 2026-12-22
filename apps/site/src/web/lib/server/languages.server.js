// apps/site/src/web/lib/server/languages.server.js

import { readJson, repoPaths } from './driver-files.server.js';

const data = (name) => readJson(repoPaths.abs('ergoptia.shared', 'core/i18n/data', name));

/**
 * The languages the app is translated into, each under its own name, in the app's order.
 * @returns {{code: string, name: string}[]}
 */
export function appLanguages() {
	const names = data('locale_names.json').locales;
	return data('locale_order.json').order.map((code) => ({ code, name: names[code].name }));
}
