// apps/site/src/web/params.js

import { defineParams } from '@sveltejs/kit/params';
import { TRANSLATIONS } from './lib/i18n/languages.js';
import { FEATURE_PAGES } from './lib/navigation.js';

/** What the [name=matcher] parts of an address accept: a language is the code of a translation,
 *  and beside the pages of the systems, a feature is whatever is not one. */
export const params = defineParams({
	language: (value) => (TRANSLATIONS.includes(value) ? value : undefined),
	feature: (value) => (Object.hasOwn(FEATURE_PAGES, value) ? undefined : value)
});
