// apps/site/src/web/lib/server/layouts.server.js

/**
 * ==============================================================================
 * MODULE: Layout Pages
 * DESCRIPTION:
 * What a layout's page shows beside its text: the layout drawn on a keyboard, and
 * our analyzer's measures on the languages it was made for, next to the usual
 * layout of each.
 * ==============================================================================
 */

import { buildViewModel, getGeometry, renderActionLegend, renderSvg } from '@ergopti/keyviz';
import { measuredLayout, metricTable } from './data.server.js';
import { pictureOf } from './layout-keys.server.js';

/** The text each language is measured on, and the layout most people type it with. */
const MEASURED_ON = {
	fr: { corpus: 'fr_wikipedia_1m', usual: 'azerty' },
	en: { corpus: 'en_wikipedia_1m', usual: 'qwerty' }
};
const METRICS = ['sfb', 'sfs', 'lsb', 'scissors', 'redirect', 'alternation', 'home_row'];

/**
 * The layout our analyzer measures, by a name that says which version it is.
 * @param {string} name Its name in the analyzer's library.
 * @param {string} [version] Its version, when the page tells of a later one.
 * @returns {string} Such as « Engram 2021 ».
 */
const versioned = (name, version) => (version ? `${name} ${version}` : name);

/** The rows of letters, left to right, for a reader who cannot see the drawing. */
const LETTER_ROWS = ['QWERTYUIOP', 'ASDFGHJKL;', 'ZXCVBNM,./'].map((row) =>
	[...row].map(
		(key) => ({ ';': 'Semicolon', ',': 'Comma', '.': 'Period', '/': 'Slash' })[key] ?? `Key${key}`
	)
);

/** A measured layout and the keyboard sold where its language is typed, as keyviz takes them. */
function measuredBoard(id) {
	const { name, language, keys } = measuredLayout(id);
	const legend = (typed) =>
		typeof typed === 'string'
			? { kind: 'text', text: typed }
			: { kind: 'dead', state: 'dead', terminator: typed.dead };
	const model = {
		name,
		convention: 'iso',
		layers: ['base'],
		combinations: {},
		deadKeys: {},
		unmappedCodes: [],
		keys: Object.fromEntries(
			Object.entries(keys).map(([code, typed]) => [code, { base: legend(typed) }])
		)
	};
	return { name, keys, model, geometry: language === 'fr' ? 'iso' : 'ansi' };
}

/** What a key of a measured layout types, a dead key as its own sign. */
const signOf = (typed) => typed?.dead ?? typed;

/**
 * A layout drawn on the keyboard sold where its language is typed.
 * @param {{measured?: string, measuredVersion?: string}} page What the page's front matter says.
 * @returns {{svg: string, name: string, geometry: string, rows: string}|undefined} The drawing, the
 *   version drawn, its keyboard and its letters row by row; none for a layout not measured.
 */
export function layoutBoard({ measured, measuredVersion }) {
	if (!measured) return undefined;
	const { name, keys, model, geometry } = measuredBoard(measured);
	const view = buildViewModel(model, getGeometry(geometry), { single: 'base' });
	const signs = (row) => row.map((code) => signOf(keys[code])).filter(Boolean);
	return {
		svg: pictureOf(renderSvg(view, { keyRole: 'img', id: 'layout' })),
		name: versioned(name, measuredVersion),
		geometry,
		rows: LETTER_ROWS.map((row) => signs(row).join(' ')).join(' ; ')
	};
}

/**
 * The usual layout of a language, whose keys run actions while a layer key is held; a key
 * without an action keeps its letter.
 * @param {string} language The language of the page.
 * @param {string} id The drawing's own name.
 * @param {Object<string, {sign: string, words: string, name: string}>} actions What each key
 *   runs, by its code.
 * @returns {{svg: string, layout: string, letters: Object<string, string>}} The drawing, the
 *   layout, and what each of these keys types when nothing is held; the keyboard's other keys
 *   have none.
 */
export function actionBoard(language, id, actions) {
	const { usual } = MEASURED_ON[language];
	const { keys, model, geometry } = measuredBoard(usual);
	const board = getGeometry(geometry);
	const letters = Object.fromEntries(
		board.keys
			.filter(({ code }) => actions[code])
			.map(({ code }) => [code, (signOf(keys[code]) ?? '').toUpperCase()])
	);
	const view = buildViewModel(model, board, {
		single: 'base',
		keys: Object.fromEntries(
			Object.entries(letters).map(([code, corner]) => [
				code,
				{ action: corner ? { ...actions[code], corner } : actions[code] }
			])
		)
	});
	const svg = renderSvg(view, { keyRole: 'img', id, actionLegend: renderActionLegend });
	return { svg: pictureOf(svg), layout: usual, letters };
}

/**
 * A layout measured beside the usual one.
 * @param {string|undefined} lang The language of the page's address.
 * @param {{measured?: string, measuredVersion?: string, madeFor: string[]}} page What the page's front matter says.
 * @returns {object[]} One table per language the layout was made for, with its columns in the
 *   order shown: the layout, then the usual one; none for a layout our analyzer's keyboard cannot type.
 * @throws {Error} When the layout cannot type one of these languages whole.
 */
export function layoutMeasures(lang, { measured, measuredVersion, madeFor }) {
	if (!measured) return [];
	return madeFor.map((language) => {
		const { corpus, usual } = MEASURED_ON[language];
		const { rows, metrics } = metricTable(lang, corpus, METRICS, [measured, usual]);
		const layouts = [measured, usual].map((id) => {
			const row = rows.find((candidate) => candidate.id === id);
			if (!row) throw new Error(`layout page: ${id} is not measured whole on ${corpus}`);
			return row;
		});
		const cells = (index) => layouts.map(({ values }) => values[index]);
		return {
			language,
			layouts: layouts.map(({ id, name }) => versioned(name, id === measured && measuredVersion)),
			score: cells(0),
			measures: metrics.map((metric, index) => ({ ...metric, cells: cells(index + 1) }))
		};
	});
}
