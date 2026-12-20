// apps/video/src/common/styles.ts
//
// Visual identity imported from the website instead of restated: the brand
// variables and navy gradient (global.css), the name gradient
// (ergopti_name.css) and the app page's tokens on .ep-root
// (its page stylesheet). Scenes read them through var(--…) and these classes.

import { loadFont as loadMono } from '@remotion/google-fonts/FiraCode';
import { loadFont as loadSans } from '@remotion/google-fonts/NotoSans';

import '../../../site/src/web/lib/css/global.css';
import '../../../site/src/web/lib/css/ergopti_name.css';
import '../../../site/src/web/routes/ergoptia/ergoptia.css';

export const SANS = loadSans('normal', {
	weights: ['400', '500', '600', '700', '800'],
	subsets: ['latin', 'latin-ext']
}).fontFamily;
export const MONO = loadMono('normal', {
	weights: ['400', '500'],
	subsets: ['latin', 'latin-ext']
}).fontFamily;

/** Class carrying the site's navy gradient. */
export const BG_CLASS = 'bg-blue';
/** Class scoping the app page's tokens. */
export const TOKENS_CLASS = 'ep-root';
/** Class painting text with the product name gradient. */
export const NAME_GRADIENT_CLASS = 'namecolor';
