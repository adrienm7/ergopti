// packages/layout/layouts/src/web/keylayout_model.js

/**
 * ==============================================================================
 * MODULE: Keylayout Model (web)
 * DESCRIPTION:
 * Compiles a canonical .keylayout (schema 1) into the lookup model the
 * browser's keystroke emulation walks: the level each modifier combination
 * selects, what a key types on it, and the layout's dead-key state machine as
 * macOS runs it. The browser twin of the compilation half of
 * _shared/layouts/engine/composer/keylayout_emulation.lua, with the same names
 * in camelCase.
 *
 * FEATURES & RATIONALE:
 * 1. The layout alone: no setting, no session. keylayout_emulation.js decides
 *    with this model under the [layout] options.
 * 2. Every key of every level is resolved once at compile time, so a broken
 *    action or chain raises at load, never inside a key handler.
 * ==============================================================================
 */

// ============================
// ======= 1/ Constants =======
// ============================

/** The dead-key state of a layout at rest (Apple TN2056). */
export const NEUTRAL = 'none';

// Longest baseMapSet chain followed, as the Windows parser.
const MAX_BASE_DEPTH = 8;

// The eight Shift/CapsLock/Option combinations, in the order levels are keyed.
const COMBOS = [];
for (const shift of [false, true])
	for (const caps of [false, true])
		for (const option of [false, true]) COMBOS.push({ shift, caps, option });

/**
 * The level key of a combination: "s", "c" and "o" for each modifier held.
 * @param {boolean} shift
 * @param {boolean} caps
 * @param {boolean} option
 * @returns {string}
 */
export function comboKey(shift, caps, option) {
	return (shift ? 's' : '') + (caps ? 'c' : '') + (option ? 'o' : '');
}

// ============================
// ======= 2/ Text Helpers ====
// ============================

// C0 and C1 control characters (Kalamine marks unused keys with U+0010).
const CONTROL = /[\u0000-\u001f\u007f-\u009f]/u;

/**
 * Whether a text types something visible: not empty and free of control characters.
 * @param {unknown} text
 * @returns {boolean}
 */
export function printable(text) {
	return typeof text === 'string' && text !== '' && !CONTROL.test(text);
}

// ============================
// ======= 3/ Compilation =====
// ============================

/**
 * The keyMap index the layout selects when exactly `pressed` modifiers are down.
 * @param {object} model - A compiled model.
 * @param {Record<string, boolean>} pressed - Modifier tokens held (shift, caps, option, command, control).
 * @returns {number}
 */
export function keyMapIndex(model, pressed) {
	for (const select of model.selects) {
		for (const modifier of select.modifiers) {
			let matches = true;
			for (const name of modifier.required)
				if (!pressed[name]) {
					matches = false;
					break;
				}
			if (matches)
				for (const name of Object.keys(pressed))
					if (pressed[name] && !modifier.required.has(name) && !modifier.optional.has(name)) {
						matches = false;
						break;
					}
			if (matches) return select.index;
		}
	}
	return model.defaultIndex;
}

function keyEntry(model, index, code) {
	let set = model.mapSet;
	let at = index;
	for (let depth = 0; depth < MAX_BASE_DEPTH; depth += 1) {
		const maps = model.sets.get(set);
		if (maps === undefined) throw new Error(`The .keylayout keyMapSet '${set}' is not defined.`);
		const keys = maps.get(at);
		const entry = keys && keys.get(code);
		if (entry !== undefined) return entry;
		const bases = model.bases.get(set);
		const base = bases && bases.get(at);
		if (base === undefined) return null;
		set = base.set;
		at = base.index;
	}
	throw new Error('The .keylayout keyMap base chain is too deep.');
}

const NONE = Object.freeze({ kind: 'none', text: '', state: '', action: '' });

/**
 * What `code` types in keyMap `index` from the neutral state.
 * @param {object} model
 * @param {number} index
 * @param {number} code - macOS key code.
 * @returns {{kind: 'none'|'text'|'dead', text: string, state: string, action: string}}
 */
export function resolve(model, index, code) {
	const entry = keyEntry(model, index, code);
	if (entry === null) return NONE;
	if (entry.output !== undefined) {
		if (printable(entry.output)) return { kind: 'text', text: entry.output, state: '', action: '' };
		return NONE;
	}
	const action = model.actions.get(entry.action);
	if (action === undefined)
		throw new Error(`A .keylayout key uses the undefined action '${entry.action}'.`);
	const when = action.get(NEUTRAL);
	if (when === undefined) return { kind: 'none', text: '', state: '', action: entry.action };
	if (when.next !== '') {
		const alone = model.terminators.get(when.next);
		return {
			kind: 'dead',
			text: alone !== undefined && alone !== '' ? alone : entry.action,
			state: when.next,
			action: entry.action
		};
	}
	if (printable(when.output))
		return { kind: 'text', text: when.output, state: '', action: entry.action };
	return { kind: 'none', text: '', state: '', action: entry.action };
}

/**
 * One keystroke of the dead-key state machine, as macOS runs it.
 * @param {object} model
 * @param {string} state - Current state (NEUTRAL at rest).
 * @param {number} index - keyMap index of the modifiers held.
 * @param {number} code - macOS key code.
 * @returns {[string, string]} The text to type ('' while a dead key is pending), the next state.
 */
export function step(model, state, index, code) {
	let pending = '';
	if (state !== NEUTRAL) {
		const entry = keyEntry(model, index, code);
		if (entry !== null && entry.action !== undefined) {
			const action = model.actions.get(entry.action);
			const when = action && action.get(state);
			if (when !== undefined) {
				const output = printable(when.output) ? when.output : '';
				return [output, when.next !== '' ? when.next : NEUTRAL];
			}
		}
		const terminator = model.terminators.get(state);
		pending = printable(terminator) ? terminator : '';
	}
	const resolved = resolve(model, index, code);
	if (resolved.kind === 'dead') return [pending, resolved.state];
	return [pending + resolved.text, NEUTRAL];
}

// Native base characters address the layout's actions by their neutral output,
// never by the physical position: a key left to the OS still completes a
// pending dead key. The keypad may type a character by an action of its own,
// with other results after a dead key (Optimot); the emulation leaves every
// keypad key to the OS without composing it, so the action of a key it knows
// (`reached`) is the character's rule, and any other action typing it is not.
function buildCompositions(model, reached) {
	const result = new Map();
	const typed = (action) => {
		const neutral = action.get(NEUTRAL);
		if (neutral === undefined || neutral.next !== '' || !printable(neutral.output)) return null;
		return neutral.output;
	};
	const known = new Set([...reached].map((id) => typed(model.actions.get(id))));
	for (const [id, action] of model.actions) {
		const text = typed(action);
		if (text === null || (known.has(text) && !reached.has(id))) continue;
		for (const [state, when] of action) {
			if (state === NEUTRAL) continue;
			if (!result.has(state)) result.set(state, new Map());
			const previous = result.get(state).get(text);
			if (
				previous !== undefined &&
				(previous.output !== when.output || previous.next !== when.next)
			)
				throw new Error(
					`The layout has an ambiguous native composition of '${text}' in state ${state} (action ${id}).`
				);
			result.get(state).set(text, { output: when.output, next: when.next });
		}
	}
	return result;
}

/**
 * The macOS key code each physical key has under a layout's keycode convention.
 * @param {{conventions: string[], keys: {code: string, mac: number|Record<string, number>}[]}} keycodes
 *   The decoded _shared/layouts/data/mac_keycodes.json (or its web projection).
 * @param {string} convention - "iso" or "ansi".
 * @returns {Map<string, number>} KeyboardEvent.code -> macOS key code.
 */
export function macCodes(keycodes, convention) {
	if (!keycodes || !Array.isArray(keycodes.conventions) || !Array.isArray(keycodes.keys))
		throw new Error('The emulation needs the shared macOS keycode table.');
	if (!keycodes.conventions.includes(convention))
		throw new Error(`Unknown keycode convention '${convention}'.`);
	const codes = new Map();
	for (const key of keycodes.keys) {
		const mac =
			key && typeof key.mac === 'object' && key.mac !== null ? key.mac[convention] : key && key.mac;
		if (!key || typeof key.code !== 'string' || typeof mac !== 'number')
			throw new Error('The macOS keycode table holds a malformed key.');
		codes.set(key.code, mac);
	}
	return codes;
}

// The modifier combinations of each keyMap, as sets.
function compileSelects(selects) {
	return selects.map((select) => ({
		index: select.index,
		modifiers: select.modifiers.map((modifier) => ({
			required: new Set(modifier.required),
			optional: new Set(modifier.optional)
		}))
	}));
}

// Each action's output and next state, by the state it starts from.
function compileActions(actions) {
	const states = (whens) =>
		new Map(
			whens.map((when) => [when.state, { output: when.output ?? '', next: when.next ?? '' }])
		);
	return new Map(actions.map((action) => [action.id, states(action.whens)]));
}

// Fills the model's keyMaps, by set and index, and the base each one inherits.
function compileKeyMaps(model, keyMapSets) {
	for (const set of keyMapSets) {
		const maps = new Map();
		const bases = new Map();
		model.sets.set(set.id, maps);
		model.bases.set(set.id, bases);
		for (const { index, keys, base } of set.key_maps) {
			maps.set(index, new Map(keys.map((key) => [key.code, compileKey(key)])));
			if (base !== undefined) bases.set(index, { set: base.set, index: base.index });
		}
	}
}

function compileKey(key) {
	return key.output !== undefined ? { output: key.output } : { action: key.action };
}

// Fills the keyMap index of every modifier combination.
function compileLevels(model, composer) {
	const { levels } = model;
	for (const { shift, caps, option } of COMBOS)
		levels[comboKey(shift, caps, option)] = keyMapIndex(model, { shift, caps, option });
	levels.command = keyMapIndex(model, { command: true });
	// A registry layout types every chord from its Command level; the composed
	// layout selects a keyMap of its own for Ctrl and Alt.
	levels.win = levels.command;
	levels.ctrl = levels.command;
	levels.alt = levels.command;
	if (!composer) return;
	const ctrl = keyMapIndex(model, { control: true });
	if (ctrl !== model.defaultIndex) levels.ctrl = ctrl;
	const alt = keyMapIndex(model, { option: true, command: true });
	if (alt !== model.defaultIndex) levels.alt = alt;
}

/**
 * Compiles a canonical .keylayout into the lookup model the keystroke path walks.
 * @param {object} canonical - Schema-1 canonical form (keyviz readKeylayout).
 * @param {object} keycodes - The macOS keycode table.
 * @param {string} convention - The layout's keycode_convention.
 * @param {{composer?: boolean}} [options] - composer: the composed layout,
 *   whose Ctrl and Alt chords read their own keyMap.
 * @returns {object} The compiled model.
 */
export function compile(canonical, keycodes, convention, options = {}) {
	if (!canonical || canonical.schema !== 1)
		throw new Error('The emulation needs a canonical .keylayout (schema 1).');
	const model = {
		name: canonical.name,
		mapSet: canonical.map_set,
		defaultIndex: canonical.default_index,
		selects: compileSelects(canonical.selects),
		sets: new Map(),
		bases: new Map(),
		actions: compileActions(canonical.actions),
		terminators: new Map(canonical.terminators.map(({ state, output }) => [state, output])),
		levels: {},
		macCodes: macCodes(keycodes, convention),
		compositions: null
	};
	compileKeyMaps(model, canonical.key_map_sets);
	compileLevels(model, options && options.composer === true);
	// Resolve every key of every level once: a broken action or chain raises
	// here, at load, never inside a key handler.
	const reached = new Set();
	for (const index of Object.values(model.levels))
		for (const code of model.macCodes.values()) {
			const { action } = resolve(model, index, code);
			if (action !== '') reached.add(action);
		}
	model.compositions = buildCompositions(model, reached);
	return model;
}
