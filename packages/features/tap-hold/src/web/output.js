// packages/features/tap-hold/src/web/output.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Output (web)
 * DESCRIPTION:
 * What the tap-hold engine sends: the keys its holds press and release, the
 * events it passes through, the key a tap types and the held layer. Each
 * function takes the engine state (engine.js TapHoldEngine) and appends to, or
 * returns, the events of one call.
 *
 * FEATURES & RATIONALE:
 * 1. A key is counted per holder: only the first press and the last release of
 *    a key reach applications, and never while the hand holds it.
 * 2. No decision here: events.js and taps.js decide, this module sends.
 * ==============================================================================
 */

/** @typedef {import('./engine.js').TapHoldEngine} TapHoldEngine */
/** @typedef {import('./engine.js').EngineEvent} EngineEvent */

// ============================
// ======= 1/ Edges ===========
// ============================

/** The edges of a key event. */
export const DOWN = 'down';
export const UP = 'up';
export const REPEAT = 'repeat';

// Modifiers whose lone release opens a menu bar or a launcher: Alt, AltGr
// (plain Alt on some layouts) and Super.
const MENU_MODIFIERS = new Set(['left_alt', 'alt_gr', 'win', 'MetaRight']);

// ============================
// ======= 2/ Keys ============
// ============================

/**
 * Whether a key is a modifier key.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @returns {boolean}
 */
export function isModifier(self, key) {
	return self.names.modifierRole(key) !== null;
}

/**
 * Marks every held tap-hold key but one as used in a chord. An undecided roll
 * key is not, unless the cause is the pointer.
 * @param {TapHoldEngine} self
 * @param {string|null} except
 * @param {boolean} [pointer]
 */
export function cancelTaps(self, except, pointer) {
	for (const [key, state] of self.held) {
		if (key !== except && (pointer || !state.undecided)) state.cancelled = true;
	}
}

/**
 * Presses a key for one more of this engine's holders; only the first sends
 * it, and not when the hand already holds it.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {string} key
 */
export function press(self, out, key) {
	const refs = (self.keyRefs.get(key) || 0) + 1;
	self.keyRefs.set(key, refs);
	if (refs === 1) {
		self.keyOrder.push(key);
		if (!self.passedDown.has(key)) out.push({ type: DOWN, key });
	}
}

/**
 * Releases a key for one holder; only the last sends it up, and only when the
 * hand does not still hold it.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {string} key
 */
export function release(self, out, key) {
	const refs = (self.keyRefs.get(key) || 0) - 1;
	if (refs > 0) {
		self.keyRefs.set(key, refs);
		return;
	}
	self.keyRefs.delete(key);
	const index = self.keyOrder.lastIndexOf(key);
	if (index >= 0) self.keyOrder.splice(index, 1);
	if (!self.passedDown.has(key)) out.push({ type: UP, key });
}

/**
 * Passes an event through, tracking what the hand holds. A key this engine
 * already holds is not pressed again.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @param {string} edge
 * @returns {EngineEvent[]}
 */
export function pass(self, key, edge) {
	if (edge === REPEAT) return [{ type: REPEAT, key }];
	if (isModifier(self, key)) {
		if (edge === DOWN) self.modifiersDown.add(key);
		else self.modifiersDown.delete(key);
	}
	if (edge === DOWN) self.passedDown.add(key);
	else self.passedDown.delete(key);
	if (self.keyRefs.has(key)) return [];
	return [{ type: /** @type {'down'|'up'} */ (edge), key }];
}

/**
 * Whether a modifier is down: passed through, or emitted by a hold.
 * @param {TapHoldEngine} self
 * @returns {boolean}
 */
export function modifierHeld(self) {
	if (self.modifiersDown.size > 0) return true;
	for (const state of self.held.values()) if (state.emitted.length > 0) return true;
	return false;
}

/**
 * Masks a lone Alt or Super hold before its release, so the tap that follows
 * does not land in a menu bar; the drivers tap F24 here.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {object} state
 */
export function maskLoneRelease(self, out, state) {
	if (state.cancelled) return;
	for (const mod of state.emitted) {
		if (MENU_MODIFIERS.has(mod) && self.keyRefs.get(mod) === 1 && !self.passedDown.has(mod)) {
			out.push({ type: 'mask' });
			return;
		}
	}
}

/**
 * A key typed by a tap; already held, it is lifted and pressed again.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {string} key
 */
export function tapKey(self, out, key) {
	if (self.keyRefs.has(key) || self.passedDown.has(key)) {
		out.push({ type: UP, key, handoff: 'suspended' });
		out.push({ type: DOWN, key, handoff: 'restored' });
	} else {
		out.push({ type: DOWN, key });
		out.push({ type: UP, key });
	}
}

// ============================
// ======= 3/ Layer ===========
// ============================

/**
 * Enters the hold's layer.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 * @param {string} layer
 */
export function enterLayer(self, out, layer) {
	self.layerDepth += 1;
	if (self.layerDepth === 1) {
		self.layerName = layer;
		out.push({ type: 'layer', layer, active: true });
	}
}

/**
 * Leaves the hold's layer.
 * @param {TapHoldEngine} self
 * @param {EngineEvent[]} out
 */
export function leaveLayer(self, out) {
	self.layerDepth = Math.max(0, self.layerDepth - 1);
	if (self.layerDepth === 0) {
		out.push({ type: 'layer', layer: self.layerName, active: false });
		self.layerName = null;
	}
}

/**
 * A key the held layer maps: the caller's layer module runs it until release.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @returns {EngineEvent[]}
 */
export function pressLayerKey(self, key) {
	self.layerKeys.set(key, self.layerName);
	return [{ type: 'layer_key', layer: self.layerName, key, edge: DOWN }];
}

/**
 * Whether the held layer maps a key.
 * @param {TapHoldEngine} self
 * @param {string} key
 * @returns {boolean}
 */
export function layerMaps(self, key) {
	return (
		self.layerDepth > 0 && self.layerMaps !== null && self.layerMaps(self.layerName, key) === true
	);
}
