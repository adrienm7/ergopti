// packages/layout/keyviz/src/common/layers.js

/**
 * ==============================================================================
 * MODULE: Layer State
 * DESCRIPTION:
 * What the board shows, as a small state: a layer (every slot, the base alone,
 * one modifier combination or an overlay such as a navigation layer) and an
 * optional open dead key. Clicking a modifier key latches or releases it,
 * clicking a dead key opens or closes it, and the built-in layer selector
 * picks a state directly; all three go through nextLayerState, so a page that
 * owns the state (its own controls) and the board always agree.
 *
 * FEATURES & RATIONALE:
 * 1. Modifiers combine as on a keyboard: Shift and AltGr latch together
 *    (Shift AltGr), Caps Lock joins them, Ctrl and an overlay layer stand
 *    alone. A combination the layout does not define is refused, the state
 *    stays as it was.
 * 2. Shift keeps an open dead key (its Shift outputs); any other modifier
 *    closes it, as a dead key followed by AltGr would on a real keyboard. Opened
 *    from the base view, it shows what it gives alone, one character per key.
 * 3. Pure functions over plain objects: the state round-trips through a
 *    select value (layerStateId), so a page stores it as one string.
 * 4. A page that stores only that string loses the view the keys were pressed
 *    from: releasing them returns its board to every slot.
 * ==============================================================================
 */

/** The modifiers a key can latch, in combination-id order. */
export const MODIFIERS = Object.freeze(['caps', 'shift', 'option', 'command', 'layer']);

/** The modifier each functional legend id latches. */
export const MODIFIER_LEGENDS = Object.freeze({
	caps_lock: 'caps',
	shift: 'shift',
	alt_graph: 'option',
	// A Mac's own keys for the same layers.
	option: 'option',
	command: 'command',
	control: 'command',
	layer: 'layer'
});

/** The state of a board that shows every slot of its layout. */
export const INITIAL_LAYER_STATE = Object.freeze({ layer: 'all', deadKey: null });

// What the base view shows once every key pressed on it is released.
const BASE_LAYER_STATE = Object.freeze({ layer: 'base', deadKey: null });

// Modifiers that combine with each other; the others stand alone.
const COMBINING = Object.freeze(['caps', 'shift', 'option']);
// Layers that are views, not modifier combinations.
const VIEWS = Object.freeze(['all', 'base']);
const DEAD_PREFIX = 'dead:';

/**
 * The modifiers latched in a layer.
 * @param {string} layer - A layer of a layer state.
 * @returns {string[]} MODIFIERS members.
 */
export function layerModifiers(layer) {
	if (VIEWS.includes(layer)) return [];
	if (layer === 'command' || layer === 'layer') return [layer];
	return layer.split('_').filter((part) => COMBINING.includes(part));
}

/** The layer of a set of modifiers: their combination id. */
function layerOf(modifiers) {
	return MODIFIERS.filter((modifier) => modifiers.includes(modifier)).join('_');
}

/**
 * Whether a layer state can be drawn for a layout.
 * @param {object} model - From parseKeylayout.
 * @param {{layer: string, deadKey: string|null}} state
 * @param {Object<string, object|null>} [overlays] - Overlay layers the board offers, by layer id.
 * @returns {boolean}
 */
export function layerStateAvailable(model, state, overlays = {}) {
	if (
		state.deadKey !== null &&
		!Object.prototype.hasOwnProperty.call(model.deadKeys, state.deadKey)
	)
		return false;
	if (VIEWS.includes(state.layer)) return true;
	if (state.layer === 'layer' || Object.prototype.hasOwnProperty.call(overlays, state.layer))
		return state.deadKey === null && Object.prototype.hasOwnProperty.call(overlays, state.layer);
	return Object.prototype.hasOwnProperty.call(model.combinations, state.layer);
}

/** The state Escape leads to: what was pressed is released, and a view chosen alone is left. */
function escaped(state, released) {
	if (state.deadKey === null && state.layer === 'all') return state;
	return state.deadKey === null && state.layer === 'base' ? INITIAL_LAYER_STATE : released;
}

/**
 * The state after an action, or the same state when the action is refused.
 * @param {object} model - From parseKeylayout.
 * @param {{layer: string, deadKey: string|null, view?: 'base'}} state - The current
 *   state; `view` is the view its keys were pressed from.
 * @param {{modifier?: string, deadKey?: string, escape?: boolean, select?: object}} action -
 *   A modifier key clicked, a dead key clicked, Escape, or a state picked.
 * @param {Object<string, object|null>} [overlays] - Overlay layers the board offers, by layer id.
 * @returns {{layer: string, deadKey: string|null, view?: 'base'}}
 * @throws {Error} On an unknown action or modifier.
 */
export function nextLayerState(model, state, action, overlays = {}) {
	// Keys pressed on the base view remember it, to return there once released.
	const fromBase = state.layer === 'base' || state.view === 'base';
	const released = fromBase ? BASE_LAYER_STATE : INITIAL_LAYER_STATE;
	let next;
	if (action.select) next = action.select;
	else if (action.escape) next = escaped(state, released);
	else if (action.deadKey !== undefined)
		next = state.deadKey === action.deadKey ? released : { ...released, deadKey: action.deadKey };
	else if (action.modifier !== undefined) {
		const modifier = action.modifier;
		if (!MODIFIERS.includes(modifier)) throw new Error(`keyviz: unknown modifier « ${modifier} »`);
		const current = layerModifiers(state.layer);
		const on = !current.includes(modifier);
		let modifiers;
		if (!COMBINING.includes(modifier)) modifiers = on ? [modifier] : [];
		else {
			const kept = current.filter((item) => COMBINING.includes(item) && item !== modifier);
			modifiers = on ? [...kept, modifier] : kept;
		}
		const deadKey = modifier === 'shift' ? state.deadKey : null;
		if (modifiers.length === 0) next = { ...released, deadKey };
		else next = { layer: layerOf(modifiers), deadKey, ...(fromBase ? { view: 'base' } : {}) };
	} else throw new Error('keyviz: unknown layer action');
	return layerStateAvailable(model, next, overlays) ? next : state;
}

/**
 * The buildViewModel options that draw a layer state.
 * @param {{layer: string, deadKey: string|null}} state
 * @param {Object<string, object|null>} [overlays] - Overlay layers by layer id.
 * @returns {object} single, slots, deadKey and overlay options (unset ones undefined).
 */
export function layerStateOptions(state, overlays = {}) {
	const options = {
		single: undefined,
		slots: undefined,
		overlay: undefined,
		deadKey: state.deadKey,
		layerState: state
	};
	if (state.layer === 'layer' || Object.prototype.hasOwnProperty.call(overlays, state.layer))
		options.overlay = overlays[state.layer] ?? undefined;
	else if (state.layer === 'base') options.single = 'base';
	else if (state.layer !== 'all') options.single = state.layer;
	else if (state.deadKey !== null) options.slots = ['base', 'shift'];
	return options;
}

/**
 * A layer state as one string, for a select value or a page store.
 * @param {{layer: string, deadKey: string|null}} state
 * @returns {string}
 */
export function layerStateId(state) {
	if (state.deadKey === null) return state.layer;
	return state.layer === 'all'
		? DEAD_PREFIX + state.deadKey
		: `${DEAD_PREFIX}${state.deadKey}+${state.layer}`;
}

/**
 * The layer state a string names.
 * @param {string} id - From layerStateId.
 * @returns {{layer: string, deadKey: string|null}}
 */
export function parseLayerStateId(id) {
	if (!id.startsWith(DEAD_PREFIX)) return { layer: id, deadKey: null };
	const [deadKey, layer] = id.slice(DEAD_PREFIX.length).split('+');
	return { layer: layer ?? 'all', deadKey };
}

/**
 * The states a layer selector offers: every slot, the base, each modifier
 * combination the layout defines, the overlays, then each dead key a layer
 * reaches directly.
 * @param {object} model - From parseKeylayout.
 * @param {object} labels - Merged labels (mergeLabels).
 * @param {Object<string, object|null>|undefined} overlays - Overlay layers the board offers, by layer id.
 * @param {(terminator: string) => string} deadLegend - The legend of a dead key.
 * @returns {Array<{id: string, label: string, state: object}>}
 */
export function layerStateChoices(model, labels, overlays, deadLegend) {
	const choices = [
		{ id: 'all', label: labels.allLayers, state: INITIAL_LAYER_STATE },
		{ id: 'base', label: labels.layers.base, state: { layer: 'base', deadKey: null } }
	];
	const seen = new Set([model.combinations.base]);
	for (const layer of ['shift', 'option', 'shift_option', 'caps', 'command']) {
		const target = model.combinations[layer];
		if (target === undefined || seen.has(target)) continue;
		seen.add(target);
		choices.push({
			id: layer,
			label: labels.layers[layer] ?? layer,
			state: { layer, deadKey: null }
		});
	}
	// Every overlay the board offers, in the order the page gives them: the
	// navigation layer a hold latches, and layers a page only selects.
	for (const [id, overlay] of Object.entries(overlays ?? {}))
		choices.push({
			id,
			label: overlay?.name ?? labels.layers[id] ?? id,
			state: { layer: id, deadKey: null }
		});
	const states = new Map();
	for (const cells of Object.values(model.keys))
		for (const cell of Object.values(cells))
			if (cell.kind === 'dead' && !states.has(cell.state)) states.set(cell.state, cell.terminator);
	for (const [deadKey, terminator] of states)
		choices.push({
			id: DEAD_PREFIX + deadKey,
			label: `${labels.deadKeyChoice} ${deadLegend(terminator)}`,
			state: { layer: 'all', deadKey }
		});
	return choices;
}
