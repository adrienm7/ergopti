// packages/features/hotstrings/src/web/index.js

/**
 * ==============================================================================
 * MODULE: Hotstrings (web entry)
 * DESCRIPTION:
 * The public entry of @ergopti/hotstrings/web: the shipped catalogue as the
 * Hotstring list @ergopti/hotstrings-web runs, and the drivers' output token
 * grammar. The matcher, the Backspace undo and the placeholders are
 * @ergopti/hotstrings-web's; this entry never re-exports or re-implements them.
 *
 * FEATURES & RATIONALE:
 * 1. Tree-shakeable named exports, no side effects.
 * 2. Data in, data out: the caller passes index.json and the family files it
 *    loaded from _generated/web/catalogue/.
 * ==============================================================================
 */

export {
	CATALOGUE_FORMAT,
	SELECTION_MODES,
	catalogueHotstrings,
	checkIndex,
	defaultSelection,
	familiesToLoad,
	familySections,
	loadCatalogue,
	matcherOptions
} from './catalogue.js';
export { parseOutput, toMatcherOutput } from './output_tokens.js';
