// apps/site/src/web/routes/(former)/[[lang=language]]/learn/blog/[[slug]]/+page.js

import { TRANSLATIONS } from '#lib/i18n/languages.js';
import { FORMER_POSTS } from '#lib/js/siteNavigation.js';

// Written as a folder, so a static host also serves the address with its trailing slash.
export const trailingSlash = 'always';

// The page only forwards: no client app boots while the inline script leaves it.
export const csr = false;

/** The blog's list and each of its texts, in every language, for the prerenderer. */
export function entries() {
	return [undefined, ...TRANSLATIONS].flatMap((lang) =>
		[undefined, ...FORMER_POSTS].map((slug) => ({ lang, slug }))
	);
}
