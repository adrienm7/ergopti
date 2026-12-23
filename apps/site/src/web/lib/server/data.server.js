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

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import vm from 'node:vm';
import {
	buildViewModel,
	getGeometry,
	layerStateChoices,
	layerStateOptions,
	mergeLabels,
	parseKeylayout,
	renderSvg
} from '@ergopti/keyviz';
import keylayout from '#layouts-registry/ergopti/ergopti.keylayout?raw';
import content from '../../content/data/_generated/site_content.json';
import dataKeys from '../../content/data/_generated/data_keys.json';
import metrics from '../../content/data/_generated/layout_metrics.json';

import { readJson, repoPaths } from './driver-files.server.js';
import { hotstringFamilies } from './hotstring-catalogue.server.js';

export { content };

const LAYOUT = 'ergopti';
/** The physical keys the eight fingers rest on, left to right. */
const HOME_KEYS = ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon'];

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
 * Layouts ranked by their score on one corpus.
 * @param {string} corpusId The corpus.
 * @param {string[]} ids The layouts to rank.
 * @returns {{id: string, name: string, score: number, share: number, ours: boolean}[]}
 *   Best first; `share` is the bar's length in % of the best score.
 */
export function ranking(corpusId, ids) {
	const { results } = byId(metrics.corpora, corpusId);
	const rows = ids.map((id) => {
		const result = results.find((r) => r.layout === id);
		if (!result) throw new Error(`site data: ${id} is not measured on ${corpusId}`);
		return { id, name: byId(metrics.layouts, id).name, score: result.mark, ours: id === LAYOUT };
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
	if (best === LAYOUT) return null;
	return {
		other: byId(metrics.layouts, best).name,
		theirs: value(best),
		ours: value(LAYOUT),
		metrics: scoredMetrics()
	};
}

/**
 * The measures of every layout on one corpus, best score first.
 * @param {string} corpusId The corpus.
 * @param {string[]} metricIds The measures to show after the score.
 * @returns {object} The corpus, its metrics and a row per layout, best values marked.
 */
export function metricTable(corpusId, metricIds) {
	const corpus = byId(metrics.corpora, corpusId);
	const shown = metricIds.map((id) => byId(metrics.metrics, id));
	const complete = corpus.results.filter((result) => !result.incomplete);
	const best = (read, better) => Math[better === 'lower' ? 'min' : 'max'](...complete.map(read));
	const columns = [
		{ read: (r) => r.mark, better: 'higher', digits: 1 },
		...shown.map(({ id, better, digits }) => ({ read: (r) => r.metrics[id], better, digits }))
	].map((column) => ({ ...column, best: best(column.read, column.better) }));
	return {
		id: corpusId,
		title: corpus.title,
		licence: corpus.licence,
		language: corpus.language,
		metrics: shown.map(({ id, name, unit }) => ({ id, name, unit })),
		rows: [...complete]
			.sort((a, b) => b.mark - a.mark)
			.map((result) => ({
				id: result.layout,
				name: byId(metrics.layouts, result.layout).name,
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
 * The letters under the resting fingers on a usual layout.
 * @param {string} id The layout, as the layout editor names it.
 * @returns {string[]} Eight characters, left pinky to right pinky.
 * @throws {Error} When a resting key of that layout types no character.
 */
export function referenceHomeRow(id) {
	// The usual layouts no file of ours holds: a classic script of the layout editor.
	const composer = repoPaths.abs('editor', 'src', 'common', 'layout_composer');
	const script = readFileSync(join(composer, 'reference_layouts.js'), 'utf8');
	const layouts = vm.runInNewContext(`${script}\nLAYOUT_COMPOSER_REFERENCE;`);
	return HOME_KEYS.map((code) => {
		const [base] = layouts[id].rows[code];
		if (typeof base !== 'string') throw new Error(`site data: ${id} types nothing on ${code}`);
		return base;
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
	const view = buildViewModel(model, getGeometry('iso'), layers);
	return (
		renderSvg(view, { keyRole: 'img', id })
			.replace(/<desc[\s\S]*?<\/desc>/g, '')
			.replace(/ (?:tabindex|role|aria-[a-z]+|data-code|data-key-id)="[^"]*"/g, '')
			// Attributes any stylesheet overrides: without one, a key is an outline, not a black block.
			.replace(/class="keyviz-cap"/g, '$& fill="white" stroke="black"')
			.replace(/class="keyviz-(?:shadow|top|dead-hatch)"/g, '$& fill="none"')
			.replace('<svg ', '<svg aria-hidden="true" focusable="false" ')
	);
}

/** The text whose characters colour the keys: French Wikipedia, as the rankings read it. */
const COUNTED = ['french', 'frequency', 'leipzig', 'fr_wikipedia_2021_1M.json'];
/** How much of the accent the busiest key takes: more, and its letter would lose its contrast. */
const DEEPEST_TINT = 40;
/** The id of the drawing coloured by use, which is no layer of the layout's file. */
export const FREQUENCY = 'frequency';

/**
 * How often each key is pressed, its Shift output counted with it.
 * @returns {Object<string, number>} Shares of the characters other than spaces, in %.
 */
function keyShares() {
	const { chars } = readJson(repoPaths.abs('corpus.languages', ...COUNTED));
	const total = Object.entries(chars).reduce(
		(sum, [character, count]) => (character.trim() ? sum + count : sum),
		0
	);
	return Object.fromEntries(
		Object.entries(model.keys).map(([code, { base, shift }]) => {
			const typed = new Set([base?.text, shift?.text].filter((text) => text?.trim()));
			const count = [...typed].reduce((sum, text) => sum + (chars[text] ?? 0), 0);
			return [code, (count / total) * 100];
		})
	);
}

/** The layout coloured by use: the busier a key, the stronger its colour. */
function frequencyBoard() {
	const shares = keyShares();
	const most = Math.max(...Object.values(shares));
	const keys = Object.fromEntries(
		Object.entries(shares).map(([code, share]) => {
			const tint = Math.round((share / most) * DEEPEST_TINT);
			const face = `color-mix(in oklab, var(--accent) ${tint}%, var(--raised))`;
			return [code, { style: { '--face': face, '--glow': 'var(--edge)' } }];
		})
	);
	const { state } = boardLayers().find(({ id }) => id === 'base');
	return board({ ...layerStateOptions(state), keys }, `board-${FREQUENCY}`);
}

/**
 * The keys pressed the most.
 * @param {number} count How many.
 * @returns {{key: string, share: number}[]} The busiest first, with their share between 0 and 1.
 */
export function busiestKeys(count) {
	return Object.entries(keyShares())
		.sort(([, a], [, b]) => b - a)
		.slice(0, count)
		.map(([code, share]) => ({ key: model.keys[code].shift.text, share: share / 100 }));
}

// A shortcut layer types no character of the layout.
const UNDRAWN_LAYERS = ['command'];
// The state of a dead key in the file: « s1_circumflex » is the circumflex.
const DEAD_STATE = /^s\d+_(\w+)$/;

/**
 * Every layer the layout's file holds, in the order a list shows them: the key
 * alone, each modifier, each dead key, then all on one drawing.
 * @returns {{id: string, dead: string|null, state: object}[]} `id` names the drawing's
 *   file, `dead` what a dead key makes, by the name the layout's file gives it.
 */
export function boardLayers() {
	const choices = layerStateChoices(model, mergeLabels(), {}, (terminator) => terminator)
		.filter(({ id }) => !UNDRAWN_LAYERS.includes(id))
		.map(({ id, state }) => {
			const dead = state.deadKey === null ? null : DEAD_STATE.exec(state.deadKey)[1].toLowerCase();
			return { id: dead === null ? id.replaceAll('_', '-') : `dead-${dead}`, dead, state };
		});
	const [all, ...others] = choices;
	// The file numbers its dead keys: that is their order.
	const dead = others
		.filter((choice) => choice.dead)
		.sort((a, b) => a.state.deadKey.localeCompare(b.state.deadKey, 'en'));
	return [...others.filter((choice) => !choice.dead), ...dead, all];
}

/**
 * The drawing of one of the layout's layers.
 * @param {string} id An id of boardLayers.
 * @returns {string|undefined} SVG, or nothing when the layout has no such layer.
 */
export function layerBoard(id) {
	if (id === FREQUENCY) return frequencyBoard();
	const layer = boardLayers().find((candidate) => candidate.id === id);
	return layer && board(layerStateOptions(layer.state), `board-${id}`);
}
