// packages/features/emulator/src/web/emulator.js

/**
 * ==============================================================================
 * MODULE: Web Emulator
 * DESCRIPTION:
 * Composes the web adapters into one live emulation of the app: physical key
 * events go in, the edits a text field must apply come out. The order is the
 * drivers' own: the tap-hold engine decides taps and holds, a held layer key
 * routes keys to the navigation layer, the layout emulation types the rest,
 * CapsWord capitalises it, the magic key repeats a letter, the hotstring
 * matcher expands, and the recorder measures what was typed.
 *
 * FEATURES & RATIONALE:
 * 1. No rule of its own: every decision is one of an adapter's (layouts,
 *    tap-hold, keyboard-web, hotstrings with @ergopti/hotstrings-web,
 *    metrics). The composer only routes events between them, so the parity
 *    each adapter holds with the drivers holds here too.
 * 2. Injected parts: each feature is optional and passed in, so a page loads
 *    only what it demos and the TypeScript hotstring engine stays the page's
 *    import (it needs a build step).
 * 3. This module routes the events; typing.js turns a key's text into edits,
 *    with its own text buffer as the drivers.
 * 4. Pure: no DOM and no clock; every event carries its time.
 * 5. Output is a list of operations a page applies: insert, delete, pass,
 *    key (a navigation keystroke), shortcut, action, layer, caps_word.
 * ==============================================================================
 */

import { SHORTCUT, TYPE, TYPE_PASS, emulation } from '@ergopti/layouts';
import { OPS } from './operations.js';
import { forget, keyWithoutText, reportCapsWord, typeText } from './typing.js';

// ============================
// ======= 1/ Constants =======
// ============================

// The tap-hold hold-picker roles, as layout modifier flags.
const ROLE_FLAGS = Object.freeze({
	shift: 'shift',
	ctrl: 'ctrl',
	alt: 'alt',
	alt_gr: 'option',
	win: 'win'
});
const CAPS_WORD_ACTION = 'caps_word';
// The modifiers a chord names, in the order it spells them.
const CHORD_MODIFIERS = Object.freeze(['ctrl', 'alt', 'win', 'shift']);

// What an optional part must hold to work, and the refusal of one that cannot.
const OPTIONAL_PARTS = Object.freeze({
	tapHold: {
		works: ({ engine, names }) => Boolean(engine && names),
		needs: 'tap-hold needs its engine and key names'
	},
	hotstrings: {
		works: ({ matcher }) => typeof matcher?.match === 'function',
		needs: 'hotstrings need a matcher'
	},
	typography: {
		works: ({ engine, undo }) => Boolean(engine && undo),
		needs: 'typography needs its engine and undo'
	},
	repeat: {
		works: ({ magicKey, resolve }) => typeof magicKey === 'string' && typeof resolve === 'function',
		needs: 'the repeat key needs the magic key and its rule'
	}
});

// ============================
// ======= 2/ State ===========
// ============================

/**
 * The emulator's state: its parts, the typed buffer (typing.js TypingState)
 * and what the tap-hold engine holds.
 * @typedef {object} EmulatorState
 * @property {string} buffer - The text typed since the last caret move.
 * @property {number} lastAt - The time of the last event.
 * @property {Set<string>} held - The roles of the modifiers the holds put down.
 * @property {string|null} layer - The layer held.
 * @property {object} typist
 * @property {{engine: object, names: object}} [tapHold]
 * @property {object} [nav]
 * @property {object} [capsWord]
 * @property {object} [repeat]
 * @property {object} [hotstrings]
 * @property {object} [typography]
 * @property {boolean} startKnown - Whether the buffer begins at a word start.
 * @property {object} [recorder]
 */

/**
 * The parts of an emulator, refused when one cannot work.
 * @param {object} parts - createEmulator's argument.
 * @returns {object} The parts.
 */
function requireParts(parts) {
	if (!parts || !parts.typist || typeof parts.typist.press !== 'function')
		throw new Error('emulator: a layout typist is required');
	const { typist, tapHold, nav, capsWord, repeat, hotstrings, typography, recorder } = parts;
	for (const [name, { works, needs }] of Object.entries(OPTIONAL_PARTS))
		if (parts[name] && !works(parts[name])) throw new Error(`emulator: ${needs}`);
	return { typist, tapHold, nav, capsWord, repeat, hotstrings, typography, recorder };
}

/**
 * Moves the emulator's time forward.
 * @param {EmulatorState} state
 * @param {number} at
 * @throws {Error} On a time that is no number or goes back.
 */
function clock(state, at) {
	if (typeof at !== 'number' || !Number.isFinite(at))
		throw new TypeError('emulator: a time is required');
	if (at < state.lastAt) throw new Error('emulator: time went back');
	state.lastAt = at;
}

// ============================
// ======= 3/ Routing =========
// ============================

/**
 * @typedef {object} KeyInput
 * @property {string} code - KeyboardEvent.code.
 * @property {number} at - The time, in ms.
 * @property {string} [key] - What the visitor's own layout types.
 * @property {boolean} [repeat]
 * @property {boolean} [shift]
 * @property {boolean} [caps]
 * @property {boolean} [option]
 * @property {boolean} [ctrl]
 * @property {boolean} [alt]
 * @property {boolean} [win]
 */

/**
 * The physical side of a key press, which every event it causes shares.
 * @typedef {object} Press
 * @property {Record<string, boolean>} modifiers - The modifiers the hand holds.
 * @property {string} [native] - What the visitor's own layout types.
 * @property {number} at
 */

/**
 * The operations of a navigation layer action.
 * @param {EmulatorState} state
 * @param {object} action - nav.press()'s answer.
 * @param {object[]} ops
 */
function navOps(state, action, ops) {
	if (action.emulation === 'text') {
		forget(state);
		for (const chord of action.chords)
			ops.push({ op: OPS.KEY, key: chord.key, mods: chord.mods || [] });
	} else if (action.emulation === 'announce')
		ops.push({
			op: OPS.ACTION,
			action: action.action || action.canonical,
			labelKey: action.labelKey
		});
}

/**
 * One key reaching applications, after the tap-hold decision.
 * @param {EmulatorState} state
 * @param {string} code
 * @param {Press} press
 * @param {object[]} ops
 */
function logicalDown(state, code, { modifiers, native, at }, ops) {
	if (state.layer !== null && state.nav) {
		const action = state.nav.press(code);
		if (action !== null) {
			navOps(state, action, ops);
			return;
		}
	}
	const flags = { ...modifiers };
	for (const role of state.held) flags[ROLE_FLAGS[role]] = true;
	const { decision, text } = state.typist.press(code, flags, native);
	if (decision === TYPE || decision === TYPE_PASS) {
		typeText(state, text, code, at, ops);
		if (decision === TYPE_PASS) keyWithoutText(state, code, at, ops);
		return;
	}
	const mods = CHORD_MODIFIERS.filter((name) => flags[name]);
	if (decision === SHORTCUT) ops.push({ op: OPS.SHORTCUT, mods, char: text });
	else if (flags.ctrl || flags.alt || flags.win)
		ops.push({ op: OPS.SHORTCUT, mods, char: null, code });
	else keyWithoutText(state, code, at, ops);
}

/**
 * Switches CapsWord.
 * @param {EmulatorState} state
 * @param {number} at
 * @param {object[]} ops
 */
function toggleCapsWord(state, at, ops) {
	if (!state.capsWord) throw new Error('emulator: no CapsWord session');
	const active = state.capsWord.toggle(at);
	ops.push({ op: OPS.CAPS_WORD, active, reason: null });
}

/**
 * A key the tap-hold engine puts down or repeats: a hold's modifier, or a key
 * applications receive.
 * @param {EmulatorState} state
 * @param {object} event
 * @param {Press} press
 * @param {object[]} ops
 */
function engineKeyDown(state, event, press, ops) {
	const { names } = state.tapHold;
	const role = names.modifierRole(event.key);
	if (role !== null) state.held.add(role);
	else logicalDown(state, names.codeOfKey(event.key), press, ops);
}

// What each event of the tap-hold engine does; any other type shows nothing.
const ON_ENGINE_EVENT = Object.freeze({
	down: engineKeyDown,
	repeat: engineKeyDown,
	up(state, event) {
		const role = state.tapHold.names.modifierRole(event.key);
		if (role !== null) state.held.delete(role);
	},
	text(state, event, press, ops) {
		typeText(state, event.text, null, press.at, ops);
	},
	layer(state, event, press, ops) {
		state.layer = event.active ? event.layer : null;
		if (state.nav) event.active ? state.nav.enter() : state.nav.leave();
		ops.push({ op: OPS.LAYER, layer: event.layer, active: event.active });
	},
	layer_key(state, event, press, ops) {
		if (event.edge !== 'down' || !state.nav) return;
		const action = state.nav.press(state.tapHold.names.codeOfKey(event.key));
		if (action !== null) navOps(state, action, ops);
	},
	action(state, event, press, ops) {
		if (event.action === CAPS_WORD_ACTION && state.capsWord) toggleCapsWord(state, press.at, ops);
		else ops.push({ op: OPS.ACTION, action: event.action });
	}
});

/**
 * Turns the tap-hold engine's events into logical presses.
 * @param {EmulatorState} state
 * @param {object[]} events
 * @param {Press} press
 * @param {object[]} ops
 */
function routeEngineEvents(state, events, press, ops) {
	for (const event of events)
		if (Object.hasOwn(ON_ENGINE_EVENT, event.type))
			ON_ENGINE_EVENT[event.type](state, event, press, ops);
}

/**
 * Hands one physical event to the tap-hold engine, after the time it lets pass.
 * @param {EmulatorState} state
 * @param {'down'|'up'|'repeat'} type
 * @param {string} code
 * @param {Press} press
 * @param {object[]} ops
 */
function decideTapHold(state, type, code, press, ops) {
	const { engine, names } = state.tapHold;
	const { at } = press;
	const key = names.keyOfCode(code);
	routeEngineEvents(state, [...engine.tick(at), ...engine.process({ type, key, at })], press, ops);
}

/** The press of an event no key goes down with. */
const releasedAt = (at) => ({ modifiers: {}, native: undefined, at });

// ============================
// ======= 4/ Emulator ========
// ============================

/**
 * A physical key went down.
 * @param {EmulatorState} state
 * @param {KeyInput} event
 * @returns {object[]} The operations to apply.
 */
function keydown(state, event) {
	const { code, key, at, repeat, shift, caps, option, ctrl, alt, win } = event;
	clock(state, at);
	const ops = [];
	const press = {
		modifiers: {
			shift: !!shift,
			caps: !!caps,
			option: !!option,
			ctrl: !!ctrl,
			alt: !!alt,
			win: !!win
		},
		native: typeof key === 'string' && [...key].length === 1 ? key : undefined,
		at
	};
	if (state.tapHold) decideTapHold(state, repeat ? 'repeat' : 'down', code, press, ops);
	else logicalDown(state, code, press, ops);
	return ops;
}

/**
 * A physical key came up.
 * @param {EmulatorState} state
 * @param {{code: string, at: number}} event
 * @returns {object[]} The operations to apply.
 */
function keyup(state, { code, at }) {
	clock(state, at);
	const ops = [];
	if (state.tapHold) decideTapHold(state, 'up', code, releasedAt(at), ops);
	return ops;
}

/**
 * The page's timer: tap-hold thresholds and the CapsWord idle timeout.
 * @param {EmulatorState} state
 * @param {number} at
 * @returns {object[]} The operations to apply.
 */
function tick(state, at) {
	const { tapHold, capsWord, recorder } = state;
	clock(state, at);
	const ops = [];
	if (tapHold) routeEngineEvents(state, tapHold.engine.tick(at), releasedAt(at), ops);
	if (capsWord && capsWord.active) reportCapsWord(capsWord.tick(at), ops);
	if (recorder) recorder.tick(at);
	return ops;
}

/**
 * A click or another pointer event: the caret may move, CapsWord may end.
 * @param {EmulatorState} state
 * @param {string|null} kind - keyboard-web pointerKindOfEvent(event).
 * @param {number} at
 * @returns {object[]} The operations to apply.
 */
function pointer(state, kind, at) {
	clock(state, at);
	const ops = [];
	reset(state);
	if (state.tapHold) state.tapHold.engine.activity();
	if (state.capsWord) reportCapsWord(state.capsWord.pointer(kind), ops);
	return ops;
}

/**
 * Forgets the typed buffer and any pending dead key (a new field).
 * @param {EmulatorState} state
 */
function reset(state) {
	forget(state);
	state.typist.reset();
}

/**
 * Creates an emulator. The features come from the other packages of the scope,
 * named here without it: a scope reads as a JSDoc tag.
 * @param {object} parts
 * @param {object} parts.typist - createTypist(...) of layouts (required).
 * @param {{engine: object, names: object}} [parts.tapHold] - The engine and the key names of tap-hold.
 * @param {object} [parts.nav] - createNavLayer(...) of keyboard-web, for a hold_layer.
 * @param {object} [parts.capsWord] - createCapsWord(policy) of keyboard-web.
 * @param {{magicKey: string, delimiterChars: unknown, resolve: Function}} [parts.repeat] -
 *   The magic key and repeatKey of keyboard-web.
 * @param {{matcher: object, undo?: object, expand?: Function}} [parts.hotstrings] -
 *   A HotstringMatcher of hotstrings-web, its ExpansionUndo and expandOutput.
 * @param {{engine: object, undo: object}} [parts.typography] -
 *   A TypographyEngine of hotstrings-web and an ExpansionUndo of its own.
 * @param {object} [parts.recorder] - createRecorder(...) of metrics.
 * @returns The emulator: keydown, keyup, tick, pointer, toggleCapsWord, reset, buffer, layer.
 */
export function createEmulator(parts) {
	/** @type {EmulatorState} */
	const state = {
		...requireParts(parts),
		buffer: '',
		startKnown: true,
		lastAt: -Infinity,
		held: new Set(),
		layer: null
	};
	return Object.freeze({
		/** A physical key went down. @param {KeyInput} event @returns {object[]} */
		keydown: (event) => keydown(state, event),
		/** A physical key went up. @param {KeyInput} event @returns {object[]} */
		keyup: (event) => keyup(state, event),
		/** Lets time pass: thresholds and timeouts. @param {number} at @returns {object[]} */
		tick: (at) => tick(state, at),
		/** A pointer event. @param {string|null} kind @param {number} at @returns {object[]} */
		pointer: (kind, at) => pointer(state, kind, at),
		/** Switches CapsWord (a menu or a tap action). @param {number} at @returns {object[]} */
		toggleCapsWord(at) {
			const ops = [];
			clock(state, at);
			toggleCapsWord(state, at, ops);
			return ops;
		},
		reset() {
			reset(state);
			// A new field is empty: its first character starts a word.
			state.startKnown = true;
		},
		/** What the emulator typed since the last caret move. */
		get buffer() {
			return state.buffer;
		},
		/** The layer held, or null. */
		get layer() {
			return state.layer;
		}
	});
}

// ============================
// ======= 5/ Helpers =========
// ============================

/**
 * The emulator's event of a browser KeyboardEvent.
 * @param {KeyboardEvent} event
 * @returns {KeyInput}
 */
export function fromKeyboardEvent(event) {
	const altGraph = event.getModifierState('AltGraph');
	return {
		code: event.code,
		key: event.key,
		at: event.timeStamp,
		repeat: event.repeat,
		shift: event.shiftKey,
		caps: event.getModifierState('CapsLock'),
		option: altGraph,
		ctrl: event.ctrlKey && !altGraph,
		alt: event.altKey && !altGraph,
		win: event.metaKey
	};
}

/**
 * Plans how to type a text with a layout, for the tap-hold one-shot Shift:
 * the key and modifiers of each character, or null when the layout cannot.
 * @param {object} model - The compiled layout.
 * @param {(code: string) => string} keyOf - KeyboardEvent.code -> engine key name.
 * @returns {(text: string) => {key: string, mods: string[]}[] | null}
 */
export function textPlanner(model, keyOf) {
	const levels = [
		[false, false, []],
		[true, false, ['shift']],
		[false, true, ['altgr']],
		[true, true, ['shift', 'altgr']]
	];
	const byChar = new Map();
	for (const [shift, option, mods] of levels) {
		const index = model.levels[emulation.comboKey(shift, false, option)];
		for (const [code, mac] of model.macCodes) {
			const resolved = emulation.resolve(model, index, mac);
			if (resolved.kind === 'text' && !byChar.has(resolved.text))
				byChar.set(resolved.text, { key: keyOf(code), mods });
		}
	}
	return (text) => {
		const plan = [];
		for (const char of text) {
			const step = byChar.get(char);
			if (!step) return null;
			plan.push(step);
		}
		return plan;
	};
}
