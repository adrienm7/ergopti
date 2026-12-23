// packages/features/keyboard-web/src/web/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/keyboard-web
 * DESCRIPTION:
 * The public entry of the browser adapters of the keyboard features:
 * CapsWord, the navigation layer, and the repeat and magic keys. Each lives in
 * its own small module; this file only re-exports them.
 *
 * FEATURES & RATIONALE:
 * 1. Tree-shakeable: named re-exports, no side effect at import beyond the
 *    modules' load-time checks of their generated data.
 * 2. One entry: nothing else of the package is imported from outside it.
 * ==============================================================================
 */

// ===========================
// ======= 1/ Exports ========
// ===========================

export {
	CAPS_WORD_DEFAULTS,
	KEY_KINDS,
	POINTER_KINDS,
	capsWordKeyName,
	capsWordText,
	compilePolicy,
	endsOnChord,
	endsOnKey,
	endsOnKeystroke,
	endsOnPointer,
	endsOnText,
	idleDelayMs,
	idleExpired,
	isTerminatorKey,
	pointerKindOfEvent,
	terminatorRows,
	validateIdleTimeout,
	validateTerminators,
	withTerminator
} from './caps_word.js';

export { CAPS_WORD_END, createCapsWord } from './caps_word_session.js';

export {
	NAV_EMULATION,
	NAV_PLATFORMS,
	createNavLayer,
	layerIds,
	navAction,
	navBinding
} from './nav_layer.js';

export {
	DEFAULT_MAGIC_KEY,
	MAGIC_KEY_MARKER,
	REPEAT_KEY_ENABLED,
	defaultDelimiterChars,
	isHotstringWordChar,
	layoutMagicKey,
	repeatKey
} from './repeat_key.js';
