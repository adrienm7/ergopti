// apps/video/src/common/styles.ts
//
// The film's visual identity (theme.css). Scenes read it through var(--…) and
// these classes.

import { loadFont as loadMono } from '@remotion/google-fonts/FiraCode';
import { loadFont as loadSans } from '@remotion/google-fonts/NotoSans';

import './styles/theme.css';

export const SANS = loadSans('normal', {
	weights: ['400', '500', '600', '700', '800'],
	subsets: ['latin', 'latin-ext']
}).fontFamily;
export const MONO = loadMono('normal', {
	weights: ['400', '500'],
	subsets: ['latin', 'latin-ext']
}).fontFamily;

/** Class carrying the navy gradient. */
export const BG_CLASS = 'bg-blue';
/** Class scoping the film's tokens. */
export const TOKENS_CLASS = 'ep-root';
/** Class painting text with the product name gradient. */
export const NAME_GRADIENT_CLASS = 'namecolor';
