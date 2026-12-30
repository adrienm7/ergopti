// apps/site/src/web/lib/server/data.server.js

/**
 * ==============================================================================
 * MODULE: Site Data
 * DESCRIPTION:
 * What the pages show of the generated content data and of the layout's own
 * file. Every function answers one question and throws when the data no longer
 * holds what a page names, which stops the build instead of printing a gap.
 * ==============================================================================
 */

import { layerStateChoices, layerStateOptions, mergeLabels, parseKeylayout } from '@ergopti/keyviz';
import keylayout from '#layouts-registry/ergopti/ergopti.keylayout?raw';
import content from '../../content/data/_generated/site_content.json';
import dataKeys from '../../content/data/_generated/data_keys.json';
import metrics from '../../content/data/_generated/layout_metrics.json';

import { reachedStates, stateDrawing, stateId } from './board-states.server.js';
import { appText } from './driver-files.server.js';
import { hotstringFamilies } from './hotstring-catalogue.server.js';
import { HOME_KEYS, referenceLayout, stillBoard } from './layout-keys.server.js';
import { translator } from '../i18n/index.js';

export { content };

const LAYOUT = 'ergopti';
/** The layouts of the comparison table; the others are measured for their own page. */
const COMPARED = metrics.layouts.filter(({ compared }) => compared).map(({ id }) => id);
/** The layouts whose name is made of English words; the others keep their own name everywhere. */
const DESCRIBED_LAYOUTS = Object.freeze(['qwerty_fr_us_dead']);

/**
 * Find an entry by its id.
 * @template {{id: string}} T
 * @param {T[]} list The entries.
 * @param {string} id The wanted id.
 * @returns {T} The entry.
 * @throws {Error} When the list has no such entry.
 */
function byId(list, id) {
	const found = list.find((entry) => entry.id === id);
	if (!found) throw new Error(`site data: no entry ${id}`);
	return found;
}

/**
 * The value of a data key, as the Learn content names them.
 * @param {string} key A dotted key of data_keys.json.
 * @returns {string|number|undefined} The value, undefined while no generator emits it.
 */
export function dataValue(key) {
	return dataKeys.keys[key]?.value;
}

/** A measure of a layout on a text, as its data key names it. */
const MEASURE_KEY = /^analysis\.[^.]+\.([^.]+)\.[^.]+$/;
/** Where the other families of measures name theirs, after the family. */
const MEASURE_PART = Object.freeze({ alphabet: 1, code: 2, first: 1 });
/** The key families that hold shares, with the decimals each is printed with. */
const SHARE_DIGITS = Object.freeze({
	capitals: 1,
	chance: 1,
	chance_rank: 0,
	code_symbols: 1,
	common_words: 0,
	exchange: 2,
	key_use: 2,
	letter_pairs: 1,
	letters: 0,
	one_hand: 2,
	pinky: 0,
	rolls: 1,
	same_finger: 2,
	word_length: 1
});

/**
 * How many decimals a data key is printed with, so that a column of figures lines up.
 * @param {string} key A dotted key of data_keys.json.
 * @returns {number|undefined} The decimals, undefined for a value printed as it is.
 */
export function dataDigits(key) {
	const [family, ...rest] = key.split('.');
	const [, measure] =
		MEASURE_KEY.exec(key) ?? (family in MEASURE_PART ? [key, rest[MEASURE_PART[family]]] : []);
	return metrics.metrics.find((metric) => metric.id === measure)?.digits ?? SHARE_DIGITS[family];
}

/**
 * Whether the value of a data key is a share, printed with its sign.
 * @param {string} key A dotted key of data_keys.json.
 * @returns {boolean} False too while no generator emits it.
 */
export function isPercentage(key) {
	return dataKeys.keys[key]?.unit === '%';
}

/**
 * The value of a data key a page cannot do without.
 * @param {string} key A dotted key of data_keys.json.
 * @returns {string|number} The value.
 * @throws {Error} When the key is absent.
 */
export function requiredValue(key) {
	const value = dataValue(key);
	if (value === undefined) throw new Error(`site data: no data key ${key}`);
	return value;
}

/**
 * A layout's name in the language of a page.
 * @param {string} id The layout.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @returns {string} Its name.
 */
function layoutName(id, lang) {
	if (DESCRIBED_LAYOUTS.includes(id)) return translator(lang).t(`compare.layouts.names.${id}`);
	return byId(metrics.layouts, id).name;
}

/**
 * Layouts ranked by their score on one corpus.
 * @param {string} corpusId The corpus.
 * @param {string[]} ids The layouts to rank.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @returns {{id: string, name: string, score: number, share: number, ours: boolean}[]}
 *   Best first; `share` is the bar's length in % of the best score.
 */
export function ranking(corpusId, ids, lang) {
	const { results } = byId(metrics.corpora, corpusId);
	const rows = ids.map((id) => {
		const result = results.find((r) => r.layout === id);
		if (!result) throw new Error(`site data: ${id} is not measured on ${corpusId}`);
		return { id, name: layoutName(id, lang), score: result.mark, ours: id === LAYOUT };
	});
	rows.sort((a, b) => b.score - a.score);
	return rows.map((row) => ({ ...row, share: (row.score / rows[0].score) * 100 }));
}

/**
 * How many measures the score weighs.
 * @returns {number} The weights other than zero.
 */
function scoredMetrics() {
	const prefix = 'analysis.weights.';
	return Object.entries(dataKeys.keys).filter(
		([key, { value }]) => key.startsWith(prefix) && value !== 0
	).length;
}

/**
 * The layout that beats ours on a metric, null when none does.
 * @param {string} corpusId The corpus.
 * @param {string} metric The metric's id.
 * @param {string[]} ids The layouts to compare with.
 * @returns {{other: string, theirs: number, ours: number, metrics: number}|null} The comparison.
 */
export function betterOn(corpusId, metric, ids) {
	const { better } = byId(metrics.metrics, metric);
	const { results } = byId(metrics.corpora, corpusId);
	const value = (id) => results.find((r) => r.layout === id).metrics[metric];
	const sign = better === 'lower' ? 1 : -1;
	const best = [...ids].sort((a, b) => sign * (value(a) - value(b)))[0];
	// A level layout does not beat ours, even when it is listed first.
	if (value(best) === value(LAYOUT)) return null;
	return {
		other: byId(metrics.layouts, best).name,
		theirs: value(best),
		ours: value(LAYOUT),
		metrics: scoredMetrics()
	};
}

/**
 * The measures of every layout on one corpus, best score first.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @param {string} corpusId The corpus.
 * @param {string[]} metricIds The measures to show after the score.
 * @param {string[]} [ids] The layouts to compare, those of the comparison table without it.
 * @returns {object} The corpus, its metrics and a row per layout, best values marked.
 */
export function metricTable(lang, corpusId, metricIds, ids = COMPARED) {
	const corpus = byId(metrics.corpora, corpusId);
	const shown = metricIds.map((id) => byId(metrics.metrics, id));
	const complete = corpus.results.filter(
		(result) => !result.incomplete && ids.includes(result.layout)
	);
	const best = (read, better) => Math[better === 'lower' ? 'min' : 'max'](...complete.map(read));
	const columns = [
		{ read: (r) => r.mark, better: 'higher', digits: 1 },
		...shown.map(({ id, better, digits }) => ({ read: (r) => r.metrics[id], better, digits }))
	].map((column) => ({ ...column, best: best(column.read, column.better) }));
	return {
		id: corpusId,
		licence: corpus.licence,
		language: corpus.language,
		metrics: shown.map(({ id, name, unit }) => ({
			id,
			name: appText(name, lang),
			unit
		})),
		rows: [...complete]
			.sort((a, b) => b.mark - a.mark)
			.map((result) => ({
				id: result.layout,
				name: layoutName(result.layout, lang),
				ours: result.layout === LAYOUT,
				values: columns.map(({ read, best: top, better, digits }) => ({
					value: read(result),
					best: better !== 'none' && read(result) === top,
					digits
				}))
			}))
	};
}

/**
 * One measure of two layouts, as the pages print it.
 * @param {string} corpusId The corpus.
 * @param {string} metric The metric's id.
 * @param {string} other The layout to put beside ours.
 * @returns {{ours: number, theirs: number, unit: string, digits: number}} The values.
 */
export function versus(corpusId, metric, other) {
	const { results } = byId(metrics.corpora, corpusId);
	const { unit, digits } = byId(metrics.metrics, metric);
	const value = (id) => results.find((r) => r.layout === id).metrics[metric];
	return { ours: value(LAYOUT), theirs: value(other), unit, digits };
}

/**
 * What each finger types on several layouts, hand by hand.
 * @param {string} corpusId The corpus.
 * @param {string[]} ids The layouts, in the order shown.
 * @returns {{most: number, hands: {hand: string, fingers: {finger: string, shares: number[]}[]}[]}}
 *   Shares of the presses in percent, thumbs left out, from the pinky to the
 *   index, and the largest of them.
 */
export function fingerShares(corpusId, ids) {
	const { results } = byId(metrics.corpora, corpusId);
	const loads = ids.map((id) => results.find((r) => r.layout === id).finger_shares);
	return {
		most: Math.max(...loads.flatMap((load) => Object.values(load))),
		hands: ['left', 'right'].map((hand) => ({
			hand,
			fingers: ['pinky', 'ring', 'middle', 'index'].map((finger) => ({
				finger,
				shares: loads.map((load) => load[hand[0] + finger[0]])
			}))
		}))
	};
}

/**
 * One measure of ours beside the best of the other layouts, which must beat it.
 * @param {string} corpusId The corpus.
 * @param {string} metric The metric's id.
 * @param {string[]} ids The layouts to compare with.
 * @returns {{other: string, ours: number, theirs: number, unit: string, digits: number}} The values.
 * @throws {Error} When none beats ours any more: the page must stop saying so.
 */
export function best(corpusId, metric, ids) {
	const ahead = betterOn(corpusId, metric, ids);
	if (ahead === null) throw new Error(`site data: no layout beats ours on ${metric} any more`);
	const { unit, digits } = byId(metrics.metrics, metric);
	return { other: ahead.other, ours: ahead.ours, theirs: ahead.theirs, unit, digits };
}

/**
 * What a shipped hotstring writes.
 * @param {string} trigger The trigger as the catalogue spells it.
 * @returns {{keys: string[], output: string}} The keys to press and the text.
 * @throws {Error} When the catalogue no longer has it.
 */
export function hotstring(trigger) {
	const entries = hotstringFamilies().flatMap(({ sections }) =>
		sections.flatMap((section) => section.entries)
	);
	const found = entries.find(([typed]) => typed === trigger);
	if (!found) throw new Error(`site data: no shipped hotstring ${trigger}`);
	return { keys: [...trigger], output: found[1] };
}

const model = parseKeylayout(keylayout, { convention: 'iso' });

/**
 * The layout the pages draw, as keyviz reads it.
 * @returns {object} The keyviz model.
 */
export const layoutModel = () => model;

/** The version of the layout the pages draw. */
export const layoutVersion = byId(content.layouts, LAYOUT).version;

/**
 * The letters under the resting fingers, read from the layout's file.
 * @returns {string[]} Eight characters, left pinky to right pinky.
 */
export function homeRow() {
	return HOME_KEYS.map((code) => model.keys[code].base.text);
}

/**
 * A layout our analyzer measures.
 * @param {string} id Its id in the analyzer's library.
 * @returns {{name: string, language: string, keys: Object<string, string|{dead: string}>}} Its name,
 *   the language it is made for and what each key types alone.
 * @throws {Error} On a layout the site does not measure.
 */
export function measuredLayout(id) {
	return byId(metrics.layouts, id);
}

/**
 * The letters under the resting fingers on a usual layout.
 * @param {string} id The layout, as the layout editor names it.
 * @returns {string[]} Eight characters, left pinky to right pinky.
 * @throws {Error} When a resting key of that layout types no character.
 */
export function referenceHomeRow(id) {
	const { keys } = referenceLayout(id);
	return HOME_KEYS.map((code) => {
		const { base } = keys[code];
		if (base?.kind !== 'text') throw new Error(`site data: ${id} types nothing on ${code}`);
		return base.text;
	});
}

/**
 * Characters as the keys that type them on one layer.
 * @param {string} layer A layer of the layout's file.
 * @param {string} characters The characters.
 * @returns {string[]} One entry per character.
 * @throws {Error} When the layer does not type one of them.
 */
export function keysTyping(layer, characters) {
	const typed = new Set(Object.values(model.keys).map((key) => key[layer]?.text));
	const missing = [...characters].find((character) => !typed.has(character));
	if (missing) throw new Error(`site data: the ${layer} layer does not type ${missing}`);
	return [...characters];
}

/**
 * The layout as a picture: a static SVG with no focus stop and no name of its
 * own, for a figure that describes it.
 * @param {object} layers What it shows, as keyviz's view model takes it: one layer
 *   alone, the four corners' layers, or what a dead key gives.
 * @param {string} [id] Its own name, for a page with several drawings of the layout.
 * @returns {string} SVG.
 */
export function board(layers, id = 'board') {
	return stillBoard(model, layers, id);
}

/**
 * What each key types alone, with Shift and with AltGr.
 * @returns {Object<string, {base?: string, shift?: string, option?: string}>} The texts by key
 *   code; a dead key has none.
 */
export function keyTexts() {
	return Object.fromEntries(
		Object.entries(model.keys).map(([code, { base, shift, option }]) => [
			code,
			{ base: base?.text, shift: shift?.text, option: option?.text }
		])
	);
}

// The state of a dead key in the file: « s1_circumflex » is the circumflex.
const DEAD_STATE = /^s\d+_(\w+)$/;
/** The short name of a dead key of the layout. */
const deadName = (state) => DEAD_STATE.exec(state)[1].toLowerCase();

/**
 * Every layer the layout's file holds, in the order a list shows them: the key
 * alone, each modifier, each dead key, then all on one drawing.
 * @returns {{id: string, dead: string|null, state: object}[]} `id` names the drawing's
 *   file, `dead` what a dead key makes, by the name the layout's file gives it.
 */
export function boardLayers() {
	const choices = layerStateChoices(model, mergeLabels(), {}, (terminator) => terminator).map(
		({ state }) => ({
			id: stateId(state, deadName),
			dead: state.deadKey === null ? null : deadName(state.deadKey),
			state
		})
	);
	const [all, ...others] = choices;
	// The file numbers its dead keys: that is their order.
	const dead = others
		.filter((choice) => choice.dead)
		.sort((a, b) => a.state.deadKey.localeCompare(b.state.deadKey, 'en'));
	return [...others.filter((choice) => !choice.dead), ...dead, all];
}

/** Every state a page draws, by the name of its file: the list's layers, then those the keys lead to. */
const drawnStates = () =>
	(statesRead ??= new Map(
		[...boardLayers().map(({ state }) => state), ...reachedStates({ model })].map((state) => [
			stateId(state, deadName),
			state
		])
	));
let statesRead;

/**
 * The ids of every drawing layerBoard gives.
 * @returns {string[]} The layers of the list, then what the drawn keys lead to besides.
 */
export const drawnLayers = () => [...drawnStates().keys()];

/**
 * The drawing of one of the layout's layers, whose keys say where a press leads.
 * @param {string} id An id of drawnLayers.
 * @param {string} [name] The drawing's own name, when its page may hold the layer twice.
 * @returns {string|undefined} SVG, or nothing when the layout has no such layer.
 */
export function layerBoard(id, name = `board-${id}`) {
	const state = drawnStates().get(id);
	return state && stateDrawing({ model, deadName }, state, name);
}

/**
 * The dead keys of the layout, by their name in its file.
 * @returns {Object<string, string>} The short name of each, as boardLayers gives it.
 */
export const deadKeyNames = () =>
	Object.fromEntries(Object.keys(model.deadKeys).map((state) => [state, deadName(state)]));

/**
 * One layer, the keys alone without a name, with marks of the page on some of them.
 * @param {string} id The drawing's own name.
 * @param {Object<string, object>} keys Keyviz's customization by key code.
 * @param {string} [shown] The layer, an id of boardLayers.
 * @returns {string} SVG.
 */
export function markedBoard(id, keys, shown = 'base') {
	const { state } = boardLayers().find((layer) => layer.id === shown);
	return board({ ...layerStateOptions(state), keys }, `board-${id}`);
}
