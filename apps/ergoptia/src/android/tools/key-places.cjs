// apps/ergoptia/src/android/tools/key-places.cjs

/**
 * ==============================================================================
 * MODULE: Places Of The Keys On A Running Android
 * DESCRIPTION:
 * Judges what the probe (tests/device) says of the keyboard's window: which keys
 * Android covers with its bars, whether an empty band hides the application, and
 * whether a key moved between two answers. type-on-systems.cjs asks the phone.
 * ==============================================================================
 */

'use strict';

/** Android tells each bar apart since its version 11. */
const BARS_SINCE = 30;

/**
 * What the system keeps for its bars on each side of the keyboard's window, in pixels.
 * @param {object} state An answer of the probe.
 * @returns {{left: number, top: number, right: number, bottom: number}}
 */
function barsOf({ api, barFrame, insets, line, screen, usable, window }) {
	const free = { left: 0, top: 0, right: 0, bottom: 0 };
	if (api < BARS_SINCE) {
		// These systems keep their bar out of what an application may use, below or beside it
		const [right, bottom] = [0, 1].map((i) => Math.max(0, window[i + 2] - usable[i]));
		return screen[0] === usable[0] ? { ...free, bottom } : { ...free, right };
	}
	const { navigationBars, captionBar } = insets;
	// Once their frame is hidden, Android still announces its arrow and its globe but draws the line alone:
	// before its version 15 it counts them in the navigation bar, from then on in a bar of their own
	if (barFrame === 'hidden')
		return { ...navigationBars, bottom: Math.min(navigationBars.bottom, line || Infinity) };
	return Object.fromEntries(
		Object.keys(free).map((side) => [side, Math.max(navigationBars[side], captionBar[side])])
	);
}

/** Every view of a tree that a test keeps. */
function viewsOf(tree, kept) {
	return [
		...(kept(tree) ? [tree] : []),
		...(tree.inside ?? []).flatMap((view) => viewsOf(view, kept))
	];
}

/** The buttons Android draws in the keyboard's window and that are on the screen. */
const buttonsOf = ({ tree }) =>
	viewsOf(tree, ({ class: name, shown }) => shown && /navigationbar\.KeyButtonView$/.test(name));

const overlaps = (a, b) => a[0] < b[2] && b[0] < a[2] && a[1] < b[3] && b[1] < a[3];

/**
 * The keys that the system covers.
 * @param {object} state An answer of the probe.
 * @returns {string[]} Their names, those outside the free part of the window first.
 */
function covered(state) {
	const { window, keys } = state;
	const bars = barsOf(state);
	const free = [window[0] + bars.left, window[1], window[2] - bars.right, window[3] - bars.bottom];
	const buttons = buttonsOf(state);
	return keys
		.filter(
			({ place }) =>
				place[0] < free[0] ||
				place[2] > free[2] ||
				place[3] > free[3] ||
				buttons.some((button) => overlaps(button.place, place))
		)
		.map(({ says }) => says);
}

/**
 * The empty band under the last keys, which hides the application for nothing.
 * @param {object} state An answer of the probe.
 * @returns {number} Its height in pixels; 0 when less than a key would fit in it.
 */
function emptyBelow(state) {
	const [, top, , bottom] = state.keys
		.map(({ place }) => place)
		.reduce((lowest, place) => (place[3] > lowest[3] ? place : lowest));
	const empty = state.window[3] - barsOf(state).bottom - bottom;
	return empty >= bottom - top ? empty : 0;
}

/** The controls under a floating keyboard: Android's bar must not cover them either. */
const CONTROLS = ['Place du clavier', 'Déplacer le clavier', 'Changer la taille du clavier'];

/**
 * The controls of a floating keyboard as more keys to judge.
 * @param {object} state An answer of the probe.
 * @returns {object} The same with its controls among its keys.
 */
function withControls(state) {
	const controls = viewsOf(state.tree, ({ says, shown }) => shown && CONTROLS.includes(says));
	const missing = CONTROLS.filter((name) => !controls.some(({ says }) => says === name));
	if (missing.length > 0) throw new Error(`the keyboard does not float: no ${missing.join(', ')}`);
	return { ...state, keys: [...state.keys, ...controls] };
}

/** What is wrong in the places of the keys. */
function placed(state, when) {
	const under = covered(state);
	const empty = emptyBelow(state);
	return [
		...(under.length > 0 ? [`under the bar of Android${when}: ${under.join(', ')}`] : []),
		...(empty > 0 ? [`an empty band of ${empty} pixels under the keys${when}`] : [])
	];
}

/** The middle of a place, where a finger presses. */
const middle = ([left, top, right, bottom]) => ({
	x: Math.round((left + right) / 2),
	y: Math.round((top + bottom) / 2)
});

/**
 * Whether the keys are no longer where they were; a finger would then press the wrong one.
 * @param {object} before An answer of the probe.
 * @param {object} after A later one.
 * @returns {string} The first key that moved and its two places, or an empty text.
 */
function moved(before, after) {
	const places = new Map(before.keys.map(({ says, place }) => [says.toLowerCase(), place]));
	const key = (after?.keys ?? []).find(({ says, place }) => {
		const was = places.get(says.toLowerCase());
		return was && says.length === 1 && String(was) !== String(place);
	});
	return key ? `« ${key.says} » from ${places.get(key.says.toLowerCase())} to ${key.place}` : '';
}

module.exports = Object.freeze({
	BARS_SINCE,
	barsOf,
	buttonsOf,
	covered,
	emptyBelow,
	middle,
	moved,
	placed,
	viewsOf,
	withControls
});
