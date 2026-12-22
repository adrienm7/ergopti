// apps/site/src/web/params.js

import { defineParams } from '@sveltejs/kit/params';
import { TRANSLATIONS } from './lib/i18n/languages.js';

/** What the [name=matcher] parts of an address accept: a language is the code of a translation. */
export const params = defineParams({
	language: (value) => (TRANSLATIONS.includes(value) ? value : undefined)
});
