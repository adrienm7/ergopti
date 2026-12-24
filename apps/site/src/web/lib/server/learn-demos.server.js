// apps/site/src/web/lib/server/learn-demos.server.js

/**
 * ==============================================================================
 * MODULE: Learn Demos
 * DESCRIPTION:
 * What a `::demo` line and a term's `demo` show: a drawing or a table made at
 * build time, chosen for the page and its language in demo-drawings.json.
 *
 * FEATURES & RATIONALE:
 * 1. No script and no late picture: the page keeps its weight and never moves.
 * 2. A word's drawing asks the analyzer what each movement is and refuses to
 *    be drawn when the movement its page is about is not one of them.
 * 3. A demo without an entry draws nothing, as before.
 * ==============================================================================
 */

import { LAYOUT_CODES } from '@ergopti/keyviz';
import drawings from '../../content/learn/demo-drawings.json';
import metrics from '../../content/data/_generated/layout_metrics.json';
import { withFrenchSpaces } from '../i18n/core.js';
import { analyzer } from './analyzer.server.js';
import { appText, readLocale } from './driver-files.server.js';
import { learnFigure } from './learn-figures.server.js';
import {
	ARROW,
	BETWEEN,
	DEEPEST_TINT,
	drawKeyboard,
	engine,
	figure,
	keycap,
	layoutOf,
	measureCells,
	table,
	tinted
} from './learn-keyboards.server.js';
import { SEQUENCES } from './learn-sequences.server.js';

/** The keys the eight fingers rest on. */
const HOME_KEYS = ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon'];
/** The cell of a layout's row a layer reads. */
const LAYER_CELLS = Object.freeze({ altgr: 2 });
/** The n-gram table of each length. */
const NGRAM_TABLES = Object.freeze({ 1: 'chars', 2: 'bigrams', 3: 'trigrams' });
const LETTERS = /^\p{L}+$/u;
/** The text the measures of a page are read on. */
const CORPORA = Object.freeze({ en: 'en_wikipedia_1m', fr: 'fr_wikipedia_1m' });

const marked = () => ({ style: tinted(DEEPEST_TINT) });
const plain = () => Object.fromEntries(LAYOUT_CODES.map((code) => [code, { style: tinted(0) }]));

/** The words of the app in the page's language, by key. */
const appWord = (key, language) => readLocale(language)[key];

/**
 * A name of the app inside a sentence: a capitalized word loses its capital, and the
 * acronym the app adds between brackets is left out.
 */
const inSentence = (name) =>
	name
		.replace(/ \(\p{Lu}+\)$/u, '')
		.replace(/^\p{Lu}(?=\p{Ll})/u, (letter) => letter.toLowerCase());

/** A word typed on a layout: its keys numbered, and the movements the page is about. */
function word({ layout, text, events }, { id, language, t }) {
	const { keys, pairs, triples } = engine.traceText(layoutOf(layout), text, {});
	const found = [...pairs, ...triples]
		.map((step) => ({ ...step, events: step.events.filter((event) => events.includes(event)) }))
		.filter((step) => step.events.length > 0);
	const missing = events.some((event) => !found.some((step) => step.events.includes(event)));
	if (missing && events.length === 1)
		throw new Error(`learn: ${text} on ${layout} has no ${events[0]}`);
	const marks = plain();
	keys.forEach(({ code }, i) => {
		const badge = [marks[code].badge, i + 1].filter(Boolean).join('');
		marks[code] = { ...marked(), badge };
	});
	const letter = (i) => keycap(layout, keys[i].code);
	const words = {
		text,
		layout: layoutOf(layout).name,
		fingers: keys
			.map(({ finger }, i) =>
				t('learn.demos.press', {
					key: letter(i),
					finger: appWord(`layout_analysis.finger.${finger}`, language).toLowerCase()
				})
			)
			.join(', '),
		moves: found
			.map((step) =>
				t('learn.demos.move', {
					keys: step.keys.map(letter).join(ARROW),
					name: step.events
						.map((event) => inSentence(appWord(`layout_analysis.metric.${event}`, language)))
						.join(', ')
				})
			)
			.join(BETWEEN)
	};
	return figure(
		drawKeyboard({ id, layout, keys: marks }),
		t('learn.demos.word.label', words),
		t('learn.demos.word.caption', words)
	);
}

/** What the eight resting fingers find under them. */
const restingKeys = (name) => HOME_KEYS.map((code) => keycap(name, code)).join(' ');

/** A layout on a board, each key in the colour of the finger that types it. */
function layout({ layout: name, geometry, fingers = 'usual' }, { id, t }) {
	const words = {
		layout: geometry
			? t(`learn.demos.boards.${geometry}`, { layout: layoutOf(name).name })
			: layoutOf(name).name,
		keys: restingKeys(name)
	};
	return figure(
		drawKeyboard({ id, layout: name, geometry }),
		t('learn.demos.layout.label', words),
		t(`learn.demos.layout.caption_${fingers}`, words)
	);
}

/** The eight keys the fingers rest on. */
function home({ layout: name }, { id, t }) {
	const keys = plain();
	for (const code of HOME_KEYS) keys[code] = marked();
	const words = {
		layout: layoutOf(name).name,
		keys: restingKeys(name)
	};
	return figure(
		drawKeyboard({ id, layout: name, keys }),
		t('learn.demos.home.label', words),
		t('learn.demos.home.caption', words)
	);
}

/** What the keys type with a modifier held. */
function layer({ layout: name, layer: id_ }, { id, t }) {
	const { rows } = layoutOf(name);
	const cell = LAYER_CELLS[id_];
	const legend = (code) => {
		const value = rows[code]?.[cell];
		return typeof value === 'string' ? value : undefined;
	};
	const words = { layout: layoutOf(name).name, layer: t(`learn.demos.layers.${id_}`) };
	return figure(
		drawKeyboard({ id, layout: name, keys: plain(), legend }),
		t('learn.demos.layer.label', words),
		t('learn.demos.layer.caption', words)
	);
}

/** What each key types right after a dead key. */
function dead({ layout: name, dead: sign }, { id, t }) {
	const { rows, dead: tables } = layoutOf(name);
	const composed = tables[sign];
	const opener = Object.keys(rows).find((code) => rows[code][0]?.dead === sign);
	// The space bar gives the accent alone, which the caption does not speak of.
	const legend = (code) => (code === 'Space' ? undefined : composed[rows[code]?.[0]]);
	const keys = { ...plain(), [opener]: marked() };
	const words = {
		layout: layoutOf(name).name,
		key: keycap(name, opener),
		letters: Object.entries(composed)
			.filter(([from]) => /^\p{Ll}$/u.test(from))
			.map(([, to]) => to)
			.join(', ')
	};
	return figure(
		drawKeyboard({
			id,
			layout: name,
			keys,
			legend: (code) => (code === opener ? words.key : legend(code))
		}),
		t('learn.demos.dead.label', words),
		t('learn.demos.dead.caption', words)
	);
}

/** Some measures of several layouts, side by side, the best first by the one it sorts on. */
function measures({ measures: ids, sort = ids[0], layouts }, { language, t, number }) {
	const corpus = CORPORA[language];
	const { results } = metrics.corpora.find((entry) => entry.id === corpus);
	const columns = ids.map((id) => metrics.metrics.find((metric) => metric.id === id));
	const main = columns[ids.indexOf(sort)];
	const measured = layouts
		.map((id) => {
			const result = results.find((entry) => entry.layout === id);
			if (!result) throw new Error(`learn: ${id} is not measured on ${corpus}`);
			return { name: layoutOf(id).name, metrics: result.metrics };
		})
		.sort((a, b) => a.metrics[main.id] - b.metrics[main.id]);
	if (main.better === 'higher') measured.reverse();
	const cells = columns.map(({ id, digits }) =>
		measureCells(
			measured.map((entry) => entry.metrics[id]),
			(value) => number(value, { minimumFractionDigits: digits, maximumFractionDigits: digits }),
			columns.length === 1
		)
	);
	const rows = measured.map(({ name }, i) => [name, ...cells.map((column) => column[i])]);
	return table(
		t('learn.demos.measures.caption', { text: t(`learn.figures.corpora.${corpus}`) }),
		[
			t('learn.demos.measures.layout'),
			...columns.map(({ name, unit }) => `${appText(name, language)} (${unit})`)
		],
		rows
	);
}

/** The most frequent letters, pairs or triples of a text. */
function ngrams({ corpus, size, count }, { t, number }) {
	const counts = new Map();
	let total = 0;
	for (const [text, times] of Object.entries(analyzer.tables[corpus][NGRAM_TABLES[size]])) {
		total += times;
		const lower = text.toLowerCase();
		if (LETTERS.test(lower)) counts.set(lower, (counts.get(lower) ?? 0) + times);
	}
	const first = [...counts].sort((a, b) => b[1] - a[1]).slice(0, count);
	const shares = measureCells(
		first.map(([, times]) => times / total),
		(share) => number(share, { style: 'percent', minimumFractionDigits: 2 })
	);
	const rows = first.map(([text], i) => [text, shares[i]]);
	return table(
		t(`learn.demos.ngrams.caption_${size}`, { text: t(`learn.figures.corpora.${corpus}`) }),
		[t(`learn.demos.ngrams.head_${size}`), t('learn.demos.ngrams.share')],
		rows
	);
}

/** The keys coloured by use, as an article's own figure draws them. */
function heat({ layout: name, corpus }, { id, language, t, number }) {
	return learnFigure(`::figure{name="key-use" layout="${name}" corpus="${corpus}"}`, id, {
		language,
		t,
		number
	});
}

const KINDS = Object.freeze({
	...SEQUENCES,
	word,
	layout,
	home,
	layer,
	dead,
	measures,
	ngrams,
	heat
});

/** The options of a drawing, their words printed as the language prints them. */
function typeset(language, options) {
	if (language !== 'fr') return options;
	return JSON.parse(JSON.stringify(options), (_, value) =>
		typeof value === 'string' ? withFrenchSpaces(value) : value
	);
}

/**
 * What a demo shows on a page.
 * @param {string} demo Its id in demos.json.
 * @param {string} slug The page.
 * @param {{id: string, language: 'en'|'fr', t: Function, number: Function}} page The
 *   drawing's own name on the page, the page's language and its translator.
 * @returns {string} HTML, empty for a demo nothing draws yet.
 * @throws {Error} On an unknown kind of drawing.
 */
export function learnDemo(demo, slug, page) {
	const entry = drawings[demo];
	if (!entry) return '';
	const chosen = entry[slug] ?? entry.default;
	const { kind, ...options } = typeset(page.language, { ...chosen, ...chosen[page.language] });
	if (!Object.hasOwn(KINDS, kind)) throw new Error(`learn: no drawing ${kind} for ${demo}`);
	return KINDS[kind](options, page);
}
