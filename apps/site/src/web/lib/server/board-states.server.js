// apps/site/src/web/lib/server/board-states.server.js

/**
 * ==============================================================================
 * MODULE: Board States
 * DESCRIPTION:
 * What a drawn keyboard shows once some of its keys are pressed: one drawing per
 * state (Shift, AltGr, both, Caps Lock, a dead key, a dead key with Shift), and
 * on each drawing where a press on its keys leads. js/board.js only follows it.
 *
 * FEATURES & RATIONALE:
 * 1. The rules are keyviz's own (nextLayerState) and the layers those of the
 *    layout's file, so a page never says what a modifier does.
 * 2. A drawing carries its own moves: a page holds none of them, whatever the
 *    number of dead keys, and its drawings and their moves never disagree.
 * 3. A press starts from one character per key: a key pressed is asked what it
 *    gives now. The states a list adds (all the layers at once) lead there too.
 * 4. One dead key deep: a dead key typed after another is not followed.
 * ==============================================================================
 */

import {
	buildViewModel,
	deadKeyText,
	getGeometry,
	layerStateId,
	layerStateOptions,
	nextLayerState,
	renderSvg
} from '@ergopti/keyviz';
import { SITE_GEOMETRY } from '../keyboard/siteGeometry.js';
import { pictureOf } from './layout-keys.server.js';

/** The state a drawing starts from and goes back to. */
const START = Object.freeze({ layer: 'base', deadKey: null });
/** What a move back to the start is written as: the page has that drawing already. */
const BACK = '';
/** What an address holds of a dead key's name in its file. */
const UNSAFE = /[^a-z0-9]+/g;

/**
 * The name of a state's file.
 * @param {{layer: string, deadKey: string|null}} state A state of the board.
 * @param {(deadKey: string) => string} [deadName] The short name of a dead key of the layout.
 * @returns {string} Such as `shift-option`, or `dead-circumflex-shift`.
 */
export function stateId({ layer, deadKey }, deadName = (name) => name) {
	const shown = layer.replaceAll('_', '-');
	if (deadKey === null) return shown;
	const dead = `dead-${deadName(deadKey).toLowerCase().replace(UNSAFE, '-')}`;
	return layer === 'all' ? dead : `${dead}-${shown}`;
}

/** What pressing a drawn key asks for, or nothing for a key that only types. */
function actionOf({ modifier, deadState }, state) {
	if (modifier) return { modifier };
	if (deadState && [null, deadState].includes(state.deadKey)) return { deadKey: deadState };
	return null;
}

/** The view of a state, each key with what it gives there. */
const viewOf = ({ model, geometry, keys }, state) =>
	buildViewModel(model, getGeometry(geometry), { ...layerStateOptions(state), keys });

/**
 * The state each key of a view leads to, by its modifier or its dead key. The dead keys of
 * the plain drawing lead to theirs from every state: a page has a button for each.
 */
function movesOf(board, view, state) {
	const { model } = board;
	const from =
		state.layer === 'all' ? { ...state, layer: START.layer } : { ...state, view: START.layer };
	const moves = new Map();
	const plain = state === START ? [] : viewOf({ ...board, keys: undefined }, START).keys;
	const pressed = [
		...plain.filter(({ deadState }) => deadState).map(({ deadState }) => ({ deadKey: deadState })),
		...view.keys.map((key) => actionOf(key, state))
	];
	for (const action of pressed) {
		const next = action && nextLayerState(model, from, action);
		// The same state back is a press the layout has no answer to.
		if (next && next !== from) moves.set(action.modifier ?? action.deadKey, next);
	}
	return moves;
}

/**
 * Every state the keys of a layout lead to.
 * @param {object} board What is drawn: its `model`, its `geometry` and its marked `keys`.
 * @returns {{layer: string, deadKey: string|null}[]} The states, the start first.
 */
export function reachedStates(board) {
	const { model, geometry = SITE_GEOMETRY } = board;
	const plain = { model, geometry };
	const found = new Map([[layerStateId(START), START]]);
	// A state found while the list is read is read in its turn.
	for (const state of found.values())
		for (const next of movesOf(plain, viewOf(plain, state), state).values())
			if (!found.has(layerStateId(next))) found.set(layerStateId(next), next);
	return [...found.values()];
}

/**
 * The drawing of one state, with where its keys lead.
 * @param {{model: object, geometry?: string, keys?: object,
 *   deadName?: (deadKey: string) => string}} board What is drawn, with the short names of its dead keys.
 * @param {{layer: string, deadKey: string|null}} state The state.
 * @param {string} id The drawing's own name on its page.
 * @returns {string} SVG; its `data-board` holds the state and the file each key leads to.
 */
export function stateDrawing({ model, geometry = SITE_GEOMETRY, keys, deadName }, state, id) {
	const view = viewOf({ model, geometry, keys }, state);
	const moves = Object.fromEntries(
		[...movesOf({ model, geometry }, view, state)].map(([key, next]) => {
			const isStart = next.layer === START.layer && next.deadKey === null;
			return [key, isStart ? BACK : stateId(next, deadName)];
		})
	);
	const { layer, deadKey } = state;
	const carried = { layer: stateId({ layer, deadKey: null }), dead: deadKey, moves };
	const sign = deadKey === null ? {} : { sign: view.deadKeyLegend };
	const data = JSON.stringify({ ...carried, ...sign });
	const svg = pictureOf(renderSvg(view, { keyRole: 'img', id }));
	return svg.replace('<svg ', `<svg data-board="${attribute(data)}" `);
}

/** A text as the value of an attribute between double quotes. */
const attribute = (text) =>
	text.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;');

/**
 * The words a page gives the keys and the states of its drawing.
 * @param {(key: string, values?: object) => any} t The page's translator.
 * @param {Object<string, string>} [names] The names of the layout's dead keys, by their name in
 *   its file; one without a name is said by its sign.
 * @returns {{layers: Object<string, {name: string, caption: string}>, dead: string,
 *   after: Object<string, string>, names: Object<string, string>}} `dead` names a dead key and
 *   `after` captions what follows it, both around a « {name} » the page's script fills.
 */
export function boardWords(t, names = {}) {
	const words = (id) => ({
		name: t(`board.layers.${id}.name`),
		caption: t(`board.layers.${id}.caption`)
	});
	const name = '{name}';
	return {
		layers: Object.fromEntries(PRESSED_LAYERS.map((id) => [id, words(id)])),
		dead: t('board.dead_key', { name }),
		after: { base: t('board.after.base', { name }), shift: t('board.after.shift', { name }) },
		names
	};
}

/**
 * The keys of a plain drawing that change its layer, once each, as buttons under it: the
 * modifiers, then the dead keys.
 * @param {object} model A layout, as keyviz reads it.
 * @param {ReturnType<typeof boardWords>} words The words of its keys.
 * @param {string} [geometry] The keyboard it is drawn on.
 * @returns {{press: string, name: string, label?: string}[]} What each presses, its name, and the
 *   whole name of a dead key shown by its sign.
 */
export function startButtons(model, { layers, dead, names }, geometry = SITE_GEOMETRY) {
	const board = { model, geometry };
	const moves = movesOf(board, viewOf(board, START), START);
	const modifiers = PRESSED_LAYERS.filter((id) => moves.has(id));
	const deadKeys = [...moves.keys()].filter((press) => !modifiers.includes(press));
	return [
		...modifiers.map((press) => ({ press, name: layers[press].name })),
		...deadKeys.map((press) => {
			if (names[press]) return { press, name: names[press] };
			const name = deadKeyText(model.deadKeys[press].terminator);
			return { press, name, label: dead.replace('{name}', () => name) };
		})
	];
}

/** The layers a press leads to, as their files are named. */
const PRESSED_LAYERS = Object.freeze([
	'base',
	'shift',
	'option',
	'shift-option',
	'caps',
	'caps-shift',
	'caps-option',
	'caps-shift-option',
	'command'
]);
