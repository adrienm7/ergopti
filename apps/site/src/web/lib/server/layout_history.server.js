// apps/site/src/web/lib/server/layout_history.server.js

/**
 * ==============================================================================
 * MODULE: Layout History
 * DESCRIPTION:
 * The road from Optimot and Optim7 to today's Ergopti, one step per version:
 * its keyboard with the changed keys marked, what moved, and what our analyzer
 * measures on it.
 *
 * FEATURES & RATIONALE:
 * 1. Every character comes from the version's own file: the drafts' .keylayout
 *    and drafts.json, the KLAnext files of the test versions, the released
 *    .keylayout files. What changed is computed from two of them.
 * 2. A step is compared with the one before it on the same keyboard only: an
 *    ErgoDox and an ISO keyboard do not have the same keys.
 * 3. A .keylayout says nothing of Tab or Shift, so these keys are compared only
 *    where both files name them.
 * ==============================================================================
 */

import { readdirSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import {
	buildViewModel,
	deadKeyText,
	getGeometry,
	LEGENDS,
	parseKeylayout,
	renderSvg
} from '@ergopti/keyviz';
import { translator } from '../i18n/index.js';
import notes from '../../content/data/catalog/layout_history_notes.json';
import { analyzer } from './analyzer.server.js';
import { repoPaths } from './driver-files.server.js';
import { keyboardWords } from './keyboard-words.server.js';
import { pictureOf } from './layout-keys.server.js';

const load = createRequire(repoPaths.abs('tools.lib', 'package.json'));
const drafts = load('./layouts/layout_drafts.cjs');
const { Composer, TABLE } = load('./layouts/layout-composer.cjs').loadComposer();
const { engine, tables } = analyzer;
/** The text every version is measured on: a million sentences of the French Wikipedia. */
const ngrams = engine.prepareNgrams(tables.fr_wikipedia_1m);

/** The analyzer's measures a step shows. */
const MEASURES = ['sfb', 'roll_in'];
const LAYERS = ['base', 'shift', 'option', 'shift_option'];
const CONVENTION = 'iso';

const ROWS = ['digits', 'top', 'home', 'bottom', 'last'];
const THUMBS = 'thumb';

/**
 * Where each key of a board is, in the order KLAnext numbers them: row after row
 * from the left, then each thumb's upper keys and its columns. Read from keyviz's
 * own drawing, so no key is written here.
 * @param {string} geometry The board, by keyviz's id.
 * @param {string} kla The same board, by KLAnext's name.
 * @param {boolean} split Whether each half counts its own keys.
 * @returns {{id: string, row: string, half: string|undefined, rank: number}[]} One place per key.
 * @throws {Error} When KLAnext puts a letter elsewhere.
 */
function placesOn(geometry, kla, split) {
	const lines = new Map();
	const { keys } = getGeometry(geometry);
	const top = Math.min(...keys.filter(({ finger }) => finger === THUMBS).map(({ y }) => y));
	for (const key of keys) {
		const thumb = split && key.finger === THUMBS;
		const row = thumb ? THUMBS : ROWS[Math.round(key.y)];
		const half = split ? key.hand : undefined;
		const name = `${row}-${half}`;
		if (!lines.has(name)) lines.set(name, { row, half, keys: [] });
		lines.get(name).keys.push({ id: key.id, x: key.x, y: key.y, lower: thumb && key.y > top });
	}
	const line = ({ row, half }) =>
		(row === THUMBS ? ROWS.length : ROWS.indexOf(row)) * 2 + (half === 'right');
	const places = [...lines.values()]
		.sort((a, b) => line(a) - line(b))
		.flatMap(({ row, half, keys: members }) =>
			members
				.sort((a, b) => a.lower - b.lower || a.x - b.x || a.y - b.y)
				.map(({ id }, i) => ({ id, row, half, rank: i + 1 }))
		);
	const letters = Object.entries(drafts.formats.KLA_KEYS[kla]).filter(([, code]) =>
		/^Key[A-Z]$/.test(code)
	);
	for (const [number, code] of letters)
		if (places[number]?.id !== code)
			throw new Error(
				`layout history: key ${number} of ${kla} is ${code}, not ${places[number]?.id}`
			);
	return places;
}

const BOARDS = {
	ergodox: placesOn('ergodox', 'ergodox', true),
	iso: placesOn('iso', 'european', false)
};

/** The signs KLAnext draws for keys that type nothing, by keyviz's legend. */
const SIGNS = new Map(
	['arrow_left', 'arrow_right', 'arrow_up', 'arrow_down', 'page_up', 'page_down', 'home', 'end']
		.concat('command', 'delete')
		.map((id) => [LEGENDS[id].symbol, id])
);
const SPACE = LEGENDS.space.symbol;
const UNKNOWN = 'unknown';

/** What a key shows for a text: a dead key as its accent, one space of any kind as its sign. */
const shown = (text) => (/^\s$/u.test(text) ? SPACE : deadKeyText(text.trim()));

/** A cell of a KLAnext file: a text, a function, nothing, or a sign nobody could read. */
function sourceCell(value) {
	if (value === null) return { unknown: true };
	if (value === undefined || value === drafts.NOTHING) return null;
	const action = drafts.ACTIONS[value];
	if (action) return { action: action.replace(/_right$/, '') };
	const text = String.fromCodePoint(value);
	return SIGNS.has(text) ? { action: SIGNS.get(text) } : { text: shown(text) };
}

/** The keys of a released .keylayout; one it says nothing of is undefined. */
function releasedKeys(model) {
	return BOARDS.iso.map(({ id }) => {
		const key = model.keys[id];
		if (!key || Object.values(key).some(({ kind }) => kind === 'control')) return undefined;
		return LAYERS.map((layer) => {
			const cell = key[layer];
			return cell ? { text: shown(cell.text ?? cell.terminator) } : null;
		});
	});
}

/** One cell as a word to compare. */
const said = (cell) => (cell ? (cell.unknown ? UNKNOWN : (cell.text ?? `<${cell.action}>`)) : '');

/** What our analyzer measures on a layout it can type whole. */
function measuresOf(layout) {
	const { incomplete, metrics } = engine.analyse(engine.layoutFromRows(layout), ngrams, {});
	if (incomplete) return undefined;
	return MEASURES.map((id) => ({
		id,
		value: Number(metrics[id].toFixed(engine.metricDigits(id))) / 100,
		digits: engine.metricDigits(id)
	}));
}
/** A .keylayout as the analyzer takes it. */
const analyzed = (text, id) =>
	drafts.formats.fromKeylayout(text, id, CONVENTION, {
		composer: Composer,
		table: TABLE,
		analysis: engine
	}).layout;

/** The drafts, in the order of drafts.json. */
async function draftSteps() {
	const reader = await drafts.loadReader();
	const data = drafts.loadData();
	return data.drafts.map((draft) => {
		const { cells } = drafts.readDraft(draft, data, reader);
		const text = () => readFileSync(drafts.fileOf(draft.id), 'utf8');
		return {
			id: draft.id,
			series: draft.transcribed ? 'optimot' : `optim7_${draft.board}`,
			board: draft.board,
			version: draft.version,
			warned: Boolean(draft.warning),
			keys: cells.map((row) => row.map(sourceCell)),
			measures: draft.board === 'iso' ? measuresOf(analyzed(text(), draft.id)) : undefined
		};
	});
}

const TEST_VERSION = /^ergopti\.v(1\.0\.(\d+))\.fr\.iso\.json$/;

/** The test versions, before the first public one: KLAnext files the site also serves. */
function testSteps() {
	const folder = repoPaths.abs('layouts.web', 'kla_iso');
	return readdirSync(folder)
		.map((file) => TEST_VERSION.exec(file))
		.filter(Boolean)
		.sort((a, b) => a[2] - b[2])
		.map(([file, version]) => {
			const source = JSON.parse(readFileSync(join(folder, file), 'utf8'));
			return {
				id: `ergopti_v${version}`,
				series: 'tests',
				board: 'iso',
				version,
				keys: drafts.facts(source).cells.map((row) => row.map(sourceCell)),
				measures: measuresOf(drafts.formats.fromKla(source).layout)
			};
		});
}

const RELEASED = /^Ergopti_v([\d.]+)\.(keylayout|bundle)$/;
/** The month of the versions the changelog dates (learn/blog/what-changed-in-each-ergopti-version). */
const DATES = Object.freeze({ '2.2.0': '2025-10', '2.2.1': '2026-01' });

/** The released versions, from their own .keylayout files. */
function releasedSteps() {
	const inside = (folder, version) =>
		join(folder, 'Contents', 'Resources', `Ergopti_v${version.replaceAll('.', '_')}.keylayout`);
	return ['layouts.macos_archive', 'layouts.macos_bundles']
		.flatMap((place) => {
			const folder = repoPaths.abs(place);
			return readdirSync(folder)
				.map((file) => RELEASED.exec(file))
				.filter(Boolean)
				.map(([file, version, kind]) => ({
					version,
					file: kind === 'bundle' ? inside(join(folder, file), version) : join(folder, file)
				}));
		})
		.sort((a, b) => a.version.localeCompare(b.version, 'en', { numeric: true }))
		.map(({ version, file }) => {
			const text = readFileSync(file, 'utf8');
			const id = `ergopti_v${version}`;
			return {
				id,
				series: 'released',
				board: 'iso',
				version,
				date: DATES[version],
				keys: releasedKeys(parseKeylayout(text, { convention: CONVENTION })),
				measures: measuresOf(analyzed(text, id.replaceAll('.', '_')))
			};
		});
}

/** The keys two versions of one board differ on. */
function changedKeys(before, after) {
	return after.keys.flatMap((row, number) => {
		const former = before.keys[number];
		if (!row || !former) return [];
		const layers = LAYERS.filter((_, layer) => said(row[layer]) !== said(former[layer]));
		return layers.length > 0 ? [{ number, former, row, base: layers[0] === LAYERS[0] }] : [];
	});
}

/** Where each character typed alone is. */
const placesOf = ({ keys }) =>
	new Map(keys.flatMap((row, number) => (row?.[0]?.text ? [[row[0].text, number]] : [])));

/** The characters typed alone that moved, came and went, each in the order of its keyboard. */
function movements(before, after) {
	const [from, to] = [placesOf(before), placesOf(after)];
	return {
		moved: [...to.keys()].filter((text) => from.has(text) && from.get(text) !== to.get(text)),
		added: [...to.keys()].filter((text) => !from.has(text)),
		removed: [...from.keys()].filter((text) => !to.has(text))
	};
}

/** A letter a French note names alone, « le Q » ; in English, « A » is also a word. */
const NAMED_LETTER = /(?<!\p{L})\p{Lu}(?!\p{L})/gu;

/** The letters a file's name says moved, and that the files show in the same place. */
function unmovedLetters(id, moves) {
	const changed = new Set(Object.values(moves ?? {}).flat());
	const named = (notes[id]?.fr.match(NAMED_LETTER) ?? []).map((letter) => letter.toLowerCase());
	return moves ? [...new Set(named)].filter((letter) => !changed.has(letter)) : [];
}

/** A geometry whose keys show only what the version's file says. */
const bare = (geometry) => ({
	...geometry,
	keys: geometry.keys.map(({ legend: _legend, code: _code, ...key }) => key)
});
const GEOMETRIES = { ergodox: bare(getGeometry('ergodox')), iso: getGeometry('iso') };
/** The halves of a split keyboard, drawn apart: side by side, or one above the other on a phone. */
const HALVES = { ergodox: [['left'], ['right']], iso: [undefined] };

/** The keyboard of a step, its changed keys marked by an edge and a dot, not by a color alone. */
function drawingsOf({ id, board, keys }, changes) {
	const changed = new Map(changes.map(({ number, base }) => [number, base]));
	const model = {
		name: id,
		convention: CONVENTION,
		layers: ['base'],
		combinations: {},
		deadKeys: {},
		unmappedCodes: [],
		keys: {}
	};
	const [remap, custom] = [{}, {}];
	for (const [number, { id: key }] of BOARDS[board].entries()) {
		const cell = keys[number]?.[0];
		if (keys[number]) remap[key] = key;
		if (cell?.text) model.keys[key] = { base: { kind: 'text', text: cell.text } };
		const mark =
			changed.has(number) &&
			(changed.get(number) ? { classes: ['changed'], badge: '•' } : { classes: ['changed-layer'] });
		if (cell?.action || mark)
			custom[key] = { ...(cell?.action && { legend: cell.action }), ...mark };
	}
	return HALVES[board].map((hands, half) => {
		const view = buildViewModel(model, GEOMETRIES[board], {
			single: 'base',
			remap,
			keys: custom,
			hands
		});
		return pictureOf(lighter(renderSvg(view, { keyRole: 'img', id: `${id}-${half}` })));
	});
}

/** What a letter's drawing repeats on every key, said once on the drawing instead. */
const COMMON = 'font-size="26.4" text-anchor="middle" dominant-baseline="central"';
/** A straight key of keyviz: its classes, its place, its outline and its legend of one character. */
const STRAIGHT =
	/^<g class="([^"]*)"[^>]* transform="translate\(([-\d.]+) ([-\d.]+)\)"><rect class="keyviz-cap" width="([\d.]+)" height="([\d.]+)" rx="([\d.]+)"\/>(?:<text class="keyviz-legend" x="([\d.]+)" y="([\d.]+)">(.|&[a-z]+;)<\/text>)?<\/g>$/u;
const END = '</svg>';
const place = (value) => String(Number(value.toFixed(2)));

/** The outline of a key as a piece of a path. */
function outline(x, y, width, height, radius) {
	const corner = (dx, dy) => `a${radius} ${radius} 0 0 1 ${dx} ${dy}`;
	const [across, down] = [place(width - 2 * radius), place(height - 2 * radius)];
	return (
		`M${place(x + radius)} ${place(y)}h${across}${corner(radius, radius)}v${down}` +
		`${corner(-radius, radius)}h-${across}${corner(-radius, -radius)}v-${down}${corner(radius, -radius)}z`
	);
}

/** One key of keyviz without its shadow, its rim and what COMMON says for it. */
const lighterKey = (key) =>
	key
		.replace(/<(?:rect|path) class="keyviz-(?:shadow|top)"[^>]*\/>/g, '')
		.replace(
			/<g class="keyviz-button"[^>]*>(.*?)<\/g><g class="keyviz-legends"[^>]*>(.*?)<\/g>/,
			'$1$2'
		)
		.replace(/ keyviz-(?:slot|kind|size|fn)-[a-z_]+/g, '')
		// The disc of a badge is the dot itself: at this size its sign only blurs.
		.replace(
			/<g class="keyviz-badge"[^>]*>(<circle )(.*?\/>)<text.*?<\/text><\/g>/,
			'$1class="keyviz-badge" $2'
		)
		.replace(` ${COMMON}`, '')
		.replace(/ text-anchor="middle" dominant-baseline="central"/g, '');

/**
 * A drawing whose unmarked keys of one finger share an outline and a text, each character
 * at its own place: ninety keyboards of three elements a key weigh on a slow computer.
 * @param {string} svg The drawing, from renderSvg.
 * @returns {string} SVG that looks the same.
 */
function lighter(svg) {
	const [open, ...keys] = svg.replace(END, '').split(/(?=<g class="keyviz-key )/);
	const shared = new Map();
	const apart = [];
	for (const key of keys.map(lighterKey)) {
		const [, classes, ...rest] = STRAIGHT.exec(key) ?? [];
		if (classes === undefined || classes.split(' ').some((name) => name.startsWith('changed'))) {
			apart.push(key);
			continue;
		}
		const [x, y, width, height, radius, textX, textY] = rest.slice(0, 7).map(Number);
		if (!shared.has(classes)) shared.set(classes, { path: '', xs: [], ys: [], text: '' });
		const group = shared.get(classes);
		group.path += outline(x, y, width, height, radius);
		if (rest[7] === undefined) continue;
		group.xs.push(place(x + textX));
		group.ys.push(place(y + textY));
		group.text += rest[7];
	}
	const groups = [...shared].map(
		([classes, { path, xs, ys, text }]) =>
			`<g class="${classes}"><path class="keyviz-cap" d="${path}"/>` +
			(text &&
				`<text class="keyviz-legend" x="${xs.join(' ')}" y="${ys.join(' ')}">${text}</text>`) +
			'</g>'
	);
	return open.replace('<svg ', `<svg ${COMMON} `) + groups.join('') + apart.join('') + END;
}

/** Every step, once for both languages. */
const steps = (async () => {
	const all = [...(await draftSteps()), ...testSteps(), ...releasedSteps()];
	const ids = new Set(all.map(({ id }) => id));
	for (const id of Object.keys(notes))
		if (!ids.has(id)) throw new Error(`layout history: a note names no version, ${id}`);
	return all.map((step, index) => {
		const compared = previousOf(all, index);
		const changes = compared ? changedKeys(compared, step) : [];
		return { ...step, changes, compared, moves: compared && movements(compared, step) };
	});
})();

/**
 * The nearest earlier step on the same keyboard. A file without a version has no
 * place in the order: it is compared with nothing, and nothing with it.
 */
function previousOf(all, index) {
	const { board, version } = all[index];
	if (version === null) return undefined;
	return all.slice(0, index).findLast((step) => step.board === board && step.version !== null);
}

/**
 * The history, series by series.
 * @param {string} language The language of the page.
 * @returns {Promise<{series: {id: string, steps: object[]}[], count: number}>} Each step with its
 *   drawings, its note, what moved and its changed keys.
 */
export async function layoutHistory(language) {
	const all = await steps;
	const { t } = translator(language);
	const legends = keyboardWords(language)?.legends ?? {};
	const word = (cell) => {
		if (cell.unknown) return t('history.unreadable');
		return cell.text ?? legends[cell.action] ?? LEGENDS[cell.action].name;
	};
	const written = (row) => row.filter(Boolean).map(word).join(' ');
	const series = Map.groupBy(all, (step) => step.series);
	return {
		count: all.length,
		series: [...series].map(([id, members]) => ({
			id,
			steps: members.map((step) => ({
				id: step.id,
				version: step.version,
				date: step.date,
				board: step.board,
				warned: step.warned,
				note: notes[step.id]?.[language],
				compared: step.compared && { series: step.compared.series, version: step.compared.version },
				moves: step.moves,
				unmoved: unmovedLetters(step.id, step.moves),
				measures: step.measures,
				drawings: drawingsOf(step, step.changes),
				changes: step.changes.map(({ number, former, row }) => {
					const { row: line, half, rank } = BOARDS[step.board][number];
					return { line, half, rank, before: written(former), after: written(row) };
				})
			}))
		}))
	};
}
