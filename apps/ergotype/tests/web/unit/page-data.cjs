// apps/ergotype/tests/web/unit/page-data.cjs

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page Data
 * DESCRIPTION:
 * What the unit tests give the typing trainer to train with: a small library,
 * its fingerings and corpora, so each text is known, and the strings. These are
 * the real English keys, each worded as its own key and placeholders
 * (« typing_trainer.next char=a »), so an assertion reads the key and the values
 * and not a wording a translator may change.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { shared } = require('../integration/repo.cjs');

// ============================
// ======= 1/ Strings =========
// ============================

const ENGLISH = JSON.parse(
	fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
);
const PLACEHOLDER = /\{(\w+)\}/g;

/** The strings of a page, each worded as its key and its placeholders. */
const STRINGS = Object.fromEntries(
	Object.entries(ENGLISH)
		.filter(([key]) => /^(typing_trainer|keyviz|layout_analysis)\./.test(key))
		.map(([key, text]) => {
			const names = [...new Set([...text.matchAll(PLACEHOLDER)].map((match) => match[1]))].sort();
			return [key, `«${[key, ...names.map((name) => `${name}={${name}}`)].join(' ')}»`];
		})
);

/**
 * What the page writes for a key.
 * @param {string} key - A locale key; one that starts with a dot is the trainer's.
 * @param {object} [values] - Its placeholders.
 * @returns {string}
 */
function say(key, values) {
	const full = key.startsWith('.') ? `typing_trainer${key}` : key;
	if (!STRINGS[full]) throw new Error(`fixture: no locale key ${full}`);
	return STRINGS[full].replace(PLACEHOLDER, (hole, name) =>
		values && name in values ? String(values[name]) : hole
	);
}

/** The « Next » line of a character. */
const sayNext = (char, finger, level) =>
	say('.next', { char, finger: say(`.finger.${finger}`), level: say(`.level.${level}`) });

// ============================
// ======= 2/ Data ============
// ============================

const FINGERS = ['lp', 'lr', 'lm', 'li', 'lt', 'rt', 'ri', 'rm', 'rr', 'rp'];

/** The corpora: public-domain texts, some the page must leave out, and word lists. */
function corpora() {
	const text = (name) => ({
		path: `texts/${name}.txt`,
		sha256: '0',
		bytes: 1,
		format: 'text',
		restore_dead_key_pairs: false,
		strip_sentence_numbers: false
	});
	const literature = (id, title, extra) => ({
		id,
		title,
		language: 'fr',
		kind: 'literature',
		licence: 'Public domain',
		source: `${title}'s shelf`,
		script: `_generated/corpus_${id}.js`,
		text: text(id),
		...extra
	});
	const words = (id, extra) => ({
		id,
		title: id,
		language: 'fr',
		kind: 'words',
		licence: 'CC BY 3.0',
		script: `_generated/corpus_${id}.js`,
		...extra
	});
	return [
		literature('fr_swann', 'Swann'),
		words('fr_other_words'),
		words('fr_books_words'),
		literature('fr_bovary', 'Bovary'),
		literature('en_alice', 'Alice', { language: 'en' }),
		literature('fr_shared', 'Shared', { licence: 'CC BY-SA 4.0' }),
		literature('fr_news', 'News', { kind: 'news' }),
		literature('fr_counts', 'Counts', { text: undefined })
	];
}

/** The library: whole layouts of each origin, then layouts that are only names. */
function layouts() {
	return [
		{
			id: 'ergopti',
			name: 'Ergopti',
			origin: 'registry',
			fingering: 'standard',
			rows: {
				KeyQ: ['b', 'B', null, null],
				KeyA: ['a', 'A', 'æ', 'Æ'],
				KeyS: ['s', 'S', null, null],
				KeyD: ['e', 'E', '€', null],
				KeyF: ['t', 'T', null, null],
				KeyJ: ['n', 'N', null, null],
				KeyK: [{ dead: 'circ' }, "'", null, null],
				Period: ['.', ':', null, null],
				// A key no finger is given, and one whose AltGr level types.
				IntlRo: ['z', 'Z', null, null],
				Tab: [null, null, 'x', null],
				Space: [' ', ' ', null, null]
			},
			dead: { circ: { ' ': '^', e: 'ê', a: 'â' } }
		},
		{
			id: 'zeta',
			name: 'Zeta',
			origin: 'registry',
			fingering: 'right',
			geometry: 'ansi',
			rows: {
				KeyD: ['a', 'A', null, null],
				KeyJ: ['e', 'E', null, null],
				KeyK: ['s', 'S', null, null]
			}
		},
		{
			id: 'azerty',
			name: 'Azerty',
			origin: 'reference',
			fingering: 'standard',
			geometry: 'iso',
			rows: { KeyQ: ['a', 'A', null, null], KeyD: ['e', 'E', null, null] }
		},
		// Only names, as the site gives most of the library until one is chosen.
		{ id: 'thin', name: 'Thin', origin: 'library' },
		{ id: 'slim', name: 'Slim', origin: 'library' }
	];
}

/** The Lab's data the page reads. */
function sampleData() {
	return {
		schema_version: 1,
		scancodes: { KeyA: 30 },
		model: {
			fingers: FINGERS,
			fingerings: {
				standard: {
					KeyQ: 'lp',
					KeyA: 'lp',
					KeyS: 'lr',
					KeyD: 'lm',
					KeyF: 'li',
					Space: 'lt',
					AltRight: 'rt',
					KeyJ: 'ri',
					KeyK: 'rm',
					Period: 'rr'
				},
				// A fingering without the left index, for the finger drill's default.
				right: { KeyD: 'rp', KeyJ: 'ri', KeyK: 'rm', Space: 'rt' }
			}
		},
		geometry: Object.fromEntries(
			Object.entries({
				KeyQ: 2,
				KeyA: 3,
				KeyS: 3,
				KeyD: 3,
				KeyF: 3,
				KeyJ: 3,
				KeyK: 3,
				Period: 4
			}).map(([code, row]) => [code, { iso: { row } }])
		),
		corpora: corpora(),
		layouts: layouts()
	};
}

/** What the site's layouts script gives the layouts that are only names. */
const WHOLE = [
	{ id: 'thin', fingering: 'standard', rows: { KeyA: ['e', 'E', null, null] } },
	{ id: 'slim', fingering: 'standard', rows: { KeyA: ['s', 'S', null, null] } }
];

/** The words corpus's tables: « ba » is the most frequent, and not the first listed. */
const TABLES = {
	words: { se: 3, ba: 9, sa: 5 },
	bigrams: { se: 2, ba: 8 },
	chars: { s: 1, a: 9, t: 1 }
};

module.exports = { STRINGS, TABLES, WHOLE, sampleData, say, sayNext };
