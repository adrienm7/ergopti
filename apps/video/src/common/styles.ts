// apps/video/src/common/styles.ts
//
// The film's visual identity (theme.css), the site's. Scenes read it through var(--…) and
// these classes.

import { loadFont as loadMono } from '@remotion/google-fonts/FiraCode';
import { loadFont as loadSans } from '@remotion/google-fonts/InterTight';

import '@ergopti/site-tokens.css';
import './styles/theme.css';

export const SANS = loadSans('normal', {
	weights: ['400', '500', '600', '700', '800'],
	subsets: ['latin', 'latin-ext']
}).fontFamily;
export const MONO = loadMono('normal', {
	weights: ['400', '500'],
	subsets: ['latin', 'latin-ext']
}).fontFamily;

/** Class painting the site's dark ground. */
export const BG_CLASS = 'ground';
/** Class scoping the film's tokens. */
export const TOKENS_CLASS = 'film-root';
/** Class painting text with the hues of the site's fingers. */
export const NAME_GRADIENT_CLASS = 'name-spectrum';
