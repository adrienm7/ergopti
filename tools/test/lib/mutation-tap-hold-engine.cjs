// tools/test/lib/mutation-tap-hold-engine.cjs

/**
 * ==============================================================================
 * MODULE: Tap-Hold Engine Driver for Mutation Tests
 * DESCRIPTION:
 * Builds the real browser tap-hold engine on the generated data and plays a
 * short script of key events on it, spelling what applications receive.
 *
 * FEATURES & RATIONALE:
 * 1. A script reads like the hand: « +caps_lock@0 -caps_lock@100 » presses
 *    and releases, « ~ » repeats, « ?@300 » lets time pass.
 * 2. The answer is one word per event, so a whole gesture compares at once.
 * ==============================================================================
 */

'use strict';

const { load, generated } = require('./mutation-web-load.cjs');

const EDGES = Object.freeze({ '+': 'down', '-': 'up', '~': 'repeat' });
const SIGNS = Object.freeze({ down: '+', up: '-', repeat: '~' });
const HANDOFF = Object.freeze({ suspended: '(', restored: ')' });

/** One event as one word. */
function word(event) {
	if (SIGNS[event.type]) return SIGNS[event.type] + event.key + (HANDOFF[event.handoff] || '');
	if (event.type === 'action') return `!${event.action}`;
	if (event.type === 'text') return `"${event.text}"`;
	if (event.type === 'layer') return `${event.active ? 'in' : 'out'}:${event.layer}`;
	if (event.type === 'layer_key') return `${event.layer}${SIGNS[event.edge]}${event.key}`;
	if (event.type === 'one_shot_shift') return 'arm';
	return event.type;
}

const spell = (events) => events.map(word).join(' ');

/** Plays one script step on an engine. */
function step(engine, text) {
	const [what, at] = text.split('@');
	if (what === '?') return engine.tick(Number(at));
	return engine.process({ type: EDGES[what[0]], key: what.slice(1), at: Number(at) });
}

/** Plays « +a@0 -a@1 » and returns everything that came out, spelled. */
const play = (engine, script) => spell(script.split(' ').flatMap((text) => step(engine, text)));

const tapHoldData = async () => (await generated('tap-hold', 'tap_hold_data.js')).TAP_HOLD_DATA;

/**
 * An engine over `bindings`; a binding with no threshold gets 200 ms.
 * @param {Record<string, object>} bindings
 * @param {object} [options] Further engine options.
 */
async function engineOf(bindings, options = {}) {
	const { createTapHoldEngine } = await load('tap-hold', 'engine.js');
	const withThreshold = Object.fromEntries(
		Object.entries(bindings).map(([id, binding]) => [id, { threshold_ms: 200, ...binding }])
	);
	return createTapHoldEngine({
		defaults: await tapHoldData(),
		bindings: withThreshold,
		...options
	});
}

/**
 * The callbacks of a small layout: letters and space, Shift giving capitals.
 * @param {object} [over] Callbacks to replace.
 */
async function layout(over = {}) {
	const { createOneShotResult } = await load('tap-hold', 'one_shot.js');
	const textOf = { KeyA: 'a', KeyB: 'b', Digit1: '1', space: ' ', Period: '.', KeyJ: 'j' };
	return {
		keyText: (key) => textOf[key] ?? null,
		planText: (text) => {
			const lower = text.toLowerCase();
			const key = Object.keys(textOf).find((name) => textOf[name] === lower);
			if (!key) return null;
			return [{ key, mods: text === lower ? [] : ['shift'] }];
		},
		oneShotResult: createOneShotResult(await tapHoldData(), '★'),
		...over
	};
}

module.exports = { engineOf, layout, play, spell, tapHoldData };
