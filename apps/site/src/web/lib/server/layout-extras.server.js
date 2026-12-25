// apps/site/src/web/lib/server/layout-extras.server.js

/**
 * ==============================================================================
 * MODULE: Extended Layout
 * DESCRIPTION:
 * What the app adds on this layout alone, read from the hotstring files the
 * drivers load with it: each group with a drawing of one of its movements, a
 * few words typed with it and every replacement it makes.
 *
 * FEATURES & RATIONALE:
 * 1. A word is written here; what is typed for it comes from the files. A
 *    replacement that changes or goes stops the build.
 * 2. Every section of the files belongs to a group or is left out by name, so a
 *    new one cannot be forgotten.
 * ==============================================================================
 */

import { rollBoard } from './board-use.server.js';
import { keyTexts } from './data.server.js';
import { repoPaths } from './driver-files.server.js';
import { loadCatalogueSections } from './hotstring-catalogue.server.js';

const FOLDER = repoPaths.abs('layouts.registry', 'ergopti', 'hotstrings');
const FILES = ['rolls', 'sfbsreduction', 'distancesreduction', 'suffixes_a'];
/** Exceptions that keep a word as it was typed, which show nothing here. */
const LEFT_OUT = ['english_words'];

/**
 * The groups of the page. `drawn` is the replacement the keyboard shows, on
 * `layer`; `words` are the examples, a replacement and a word it writes. Words of
 * `french` are French whatever the page: English has none of these letters.
 */
const GROUPS = [
	{
		id: 'rolls',
		sections: ['hc', 'sx', 'cx', 'english_negation', 'ez', 'ct'],
		drawn: 'sx',
		words: {
			en: { sx: 'task', cx: 'back', hc: 'what', "p'": 'act', "nt'": 'don’t' },
			fr: { sx: 'basket', cx: 'ticket', hc: 'whisky', "p'": 'acte', eé: 'chez' }
		}
	},
	{
		id: 'comma',
		sections: ['comma', 'comma_j', 'comma_far_letters'],
		drawn: ',e',
		words: {
			en: {
				',o': 'job',
				',u': 'just',
				',t': 'accept',
				',p': 'expect',
				',h': 'phone',
				',y': 'make'
			},
			fr: {
				',e': 'je',
				',a': 'jamais',
				',t': 'compte',
				',p': 'expert',
				',h': 'photo',
				',c': 'français'
			}
		}
	},
	{
		id: 'qu',
		sections: ['qu'],
		drawn: 'qi',
		words: {
			en: { qi: 'quick', qe: 'question', qa: 'quality', qo: 'quote' },
			fr: { qi: 'qui', qe: 'que', qa: 'quand', qo: 'quoi' }
		}
	},
	{
		id: 'suffixes',
		sections: ['suffixes_a'],
		drawn: 'às',
		words: {
			en: { àh: 'night', àg: 'thought', àn: 'nation', càd: 'could', às: 'statement' },
			fr: { às: 'doucement', àn: 'nation', àl: 'nouvelle', àq: 'musique', àm: 'tourisme' }
		}
	},
	{
		id: 'circumflex',
		sections: ['dead_key_e_circumflex', 'e_circumflex_e'],
		drawn: 'êo',
		french: { êo: 'hôtel', êu: 'août', êa: 'âge', êi: 'île', êe: 'cœur' }
	},
	{
		id: 'vowels',
		sections: ['e_circ', 'e_grave', 'bu', 'i_e_acute'],
		drawn: 'éà',
		french: { éà: 'moitié', àé: 'obéir', èy: 'maître', 'à★': 'début' }
	},
	{
		id: 'code',
		layer: 'option',
		sections: [
			'close_chevron_tag',
			'comment_open',
			'comment_close',
			'assign',
			'not_equal',
			'paren_quote',
			'bracket_quote',
			'hashtag_parenthesis',
			'hashtag_open_bracket',
			'hashtag_close_bracket',
			'equal_string',
			'left_arrow',
			'assign_arrow_equal_right',
			'assign_arrow_equal_left',
			'assign_arrow_minus_right',
			'assign_arrow_minus_left'
		],
		drawn: '$=',
		symbols: ['$=', '+?', '!#', '<@', '\\"', '#!']
	}
];

/** Every section of the files that a group shows, by its id. */
function sections() {
	const found = new Map(
		FILES.flatMap((file) => loadCatalogueSections(`${file}.toml`, null, FOLDER))
			.filter(({ id }) => !LEFT_OUT.includes(id))
			.map((section) => [section.id, section.entries])
	);
	const shown = GROUPS.flatMap((group) => group.sections);
	const difference = [...found.keys(), ...shown].filter(
		(id) => !found.has(id) || !shown.includes(id)
	);
	if (difference.length > 0)
		throw new Error(`extended layout: sections the page and the files disagree on: ${difference}`);
	return found;
}

/** A symbol without the spaces the app sets around it, which differ by variant. */
const bare = (text) => text.replaceAll(/\s/g, '');

/** The replacements of one group, each once, without the exceptions that change nothing. */
function replacements({ sections: ids, layer }, found) {
	const entries = ids
		.flatMap((id) => found.get(id))
		.map(([typed, written]) => (layer ? [bare(typed), bare(written)] : [typed, written]))
		.filter(([typed, written]) => typed !== written);
	return [...new Map(entries)];
}

/** One word as it is typed, cut around the keys that are replaced. */
function example(typed, word, written) {
	const at = written === undefined ? -1 : word.indexOf(written);
	if (at === -1) throw new Error(`extended layout: ${typed} no longer writes a part of ${word}`);
	return { before: word.slice(0, at), typed, after: word.slice(at + written.length), word };
}

/** The keys that type a text on one layer. */
function codes(text, layer) {
	const keys = Object.entries(keyTexts());
	return [...text].map((character) => {
		const key = keys.find(([, texts]) => texts[layer] === character);
		if (!key) throw new Error(`extended layout: no key types ${character} on ${layer}`);
		return key[0];
	});
}

/**
 * The groups of what the app adds on this layout.
 * @param {string} language The language of the page.
 * @returns {{id: string, drawn: {typed: string, written: string, svg: string},
 *   lang: string|undefined, examples: object[], entries: [string, string][]}[]} In the page's order.
 */
export function plusGroups(language) {
	const found = sections();
	return GROUPS.map((group) => {
		const { id, layer = 'base', drawn, words, french, symbols } = group;
		const entries = replacements(group, found);
		const written = new Map(entries);
		const examples = symbols
			? symbols.map((typed) => [typed, written.get(typed)])
			: Object.entries(french ?? words[language]);
		return {
			id,
			drawn: {
				typed: drawn,
				written: written.get(drawn),
				svg: rollBoard({ id: `plus-${id}`, codes: codes(drawn, layer) }, layer)
			},
			lang: french && 'fr',
			examples: examples.map(([typed, word]) => example(typed, word, written.get(typed))),
			entries
		};
	});
}
