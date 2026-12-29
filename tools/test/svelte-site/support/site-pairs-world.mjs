// tools/test/svelte-site/support/site-pairs-world.mjs

/**
 * ==============================================================================
 * MODULE: Compared Pair World
 * DESCRIPTION:
 * Two layouts, their measures and the words of their page, written here, and
 * lib/server/pairs.server.js loaded over them.
 * ==============================================================================
 */

import { globOf, loadServerModule } from './mutation-site-server-loader.mjs';
import { up } from './site-specifiers.mjs';

export const MEASURES = [
	'sfb',
	'sfs',
	'lsb',
	'scissors',
	'pinky_ring',
	'redirect',
	'roll_in',
	'roll_out',
	'alternation',
	'home_row',
	'pinky_load',
	'distance'
];

/** Where each model puts its letters. */
const LETTERS = {
	mine: { e: 'R1', t: 'L1', a: 'L2' },
	'Measured Other': { e: 'R1', t: 'R2', a: 'L3' },
	'Old board': { e: 'X1', t: 'X2', a: 'X3', z: 'X4' }
};
/** How each model types digits and symbols. */
const ways = () => ({
	mine: {
		e: { code: 'R1', layer: 'base' },
		t: { code: 'L1', layer: 'base' },
		1: { code: 'D1', layer: 'base' },
		2: { code: 'D2', layer: 'base' },
		'(': { code: 'L1', layer: 'base' },
		')': { code: 'D3', layer: 'base' },
		'{': { code: 'L2', layer: 'option' }
	},
	'Measured Other': {
		e: { code: 'R1', layer: 'base' },
		1: { code: 'D1', layer: 'option' },
		2: { code: 'D2', layer: 'option' },
		'(': { code: 'L1', layer: 'option' },
		')': { code: 'L2', layer: 'option' },
		'{': null
	}
});

const corpus = (id, language, mine, other, extra = {}) => {
	const result = (layout, [mark, sfb]) => ({
		layout,
		mark,
		finger_shares: [mark / 10, sfb],
		metrics: Object.fromEntries(MEASURES.map((measure) => [measure, sfb]))
	});
	return {
		id,
		language,
		results: [result('m_mine', mine), result('m_other', other), result('qwerty', [1234.5, 9])],
		...extra
	};
};

/** The pages' world, fresh so that a test can change it. */
export const world = () => ({
	ways: ways(),
	metrics: {
		metrics: MEASURES.map((id) => ({
			id,
			name: `name-${id}`,
			better: 'lower',
			digits: id === 'distance' ? 0 : 2,
			unit: id === 'distance' ? 'mm' : id === 'sfs' ? null : '%'
		})),
		layouts: [
			{ id: 'm_other', name: 'Measured Other', keys: { k: 1 } },
			{ id: 'qwerty', name: 'Old board', keys: { k: 2 } }
		],
		corpora: [
			corpus('fr_wikipedia_1m', 'fr', [110, 1], [100, 3], { licence: 'L1', url: 'u1' }),
			corpus('en_wikipedia_1m', 'en', [101, 2], [100, 2], { licence: 'L2', url: 'u2' }),
			corpus('js', 'code', [90, 4], [120, 2], { licence: 'L3', url: 'u3' })
		]
	},
	content: {
		layouts: [{ id: 'mine', name: 'Mine-Board', version: '1', licence: 'MIT', about: 'file' }]
	},
	catalogue: {
		layouts: {
			ours: { registry: 'mine', metrics: 'm_mine', catalogue: null, facts: { version: '2' } },
			other: {
				metrics: 'm_other',
				catalogue: 'listed',
				facts: {
					name: 'Other-Layout',
					licence: 'CC-BY-SA-4.0',
					author: 'Bo',
					homepage: 'https://o.test',
					about: { en: 'About', fr: 'À propos' }
				}
			}
		},
		pairs: [
			{
				layouts: ['ours', 'other'],
				reviewed: '2026-01-02',
				claims: { 'fr.sfb': 'ours' },
				half: { 'fr.sfb': 'ours' },
				averages: { fr: ['m_mine', 'm_other'] },
				level_averages: ['en'],
				files: {
					right_hand: { ours: ['e'] },
					digits: { ours: 'base', other: 'option' },
					symbols_on_letter_rows: ['other']
				},
				kept_from: ['qwerty'],
				quoted: { n: 1234, day: '2026-03-05', month: '2026-03', text: 'as is', half: '2026-03-0' },
				facts: {
					score: { average: 'fr' },
					bigrams: { measure: 'fr.sfb', lack: true },
					own: { ahead: 'other' }
				},
				sources: [
					{ title: 'Une source :', language: 'fr', url: 's1' },
					{ title: 'A source :', language: 'en', url: 's2' },
					{ title: { en: 'Both :', fr: 'Les deux :' }, url: 's3' }
				]
			}
		]
	},
	words: {
		en: { title: 'Title of {@layout}', facts: { own: { ours: 'yes', other: 'no' } } },
		fr: { title: 'Titre : {@layout}', facts: { own: { ours: 'oui', other: 'non' } } }
	}
});

const FOLDER = `${up(2)}content/compare`;
const printed = (locale) => (value, options) =>
	new Intl.NumberFormat(locale, options).format(value);

/**
 * lib/server/pairs.server.js over a world.
 * @param {ReturnType<typeof world>} given The world.
 * @returns {Promise<object>} The module.
 */
export function loadPairs(given = world()) {
	const words = Object.fromEntries(
		Object.entries(given.words).map(([language, value]) => [
			`${FOLDER}/ours-vs-other/${language}.json`,
			{ raw: '', value }
		])
	);
	const shared = (a, b) => [...a.keys()].filter((letter) => a.get(letter) === b.get(letter));
	return loadServerModule(
		'pairs.server.js',
		{
			'#manifest/products.json': {
				default: {
					text_placeholders: { layout: 'layout.display' },
					products: { layout: { current: { display: 'Prod' } } }
				}
			},
			[`${FOLDER}/pairs.json`]: { default: given.catalogue },
			[`${up(2)}content/data/_generated/layout_metrics.json`]: { default: given.metrics },
			'../i18n/index.js': {
				translator: (language) => ({
					locale: language === 'fr' ? 'fr-FR' : 'en-GB',
					number: printed(language === 'fr' ? 'fr-FR' : 'en-GB'),
					t: (key) => `${language}:${key}`
				})
			},
			'../navigation.js': { ROUTES: { compare: '/compare', labCompare: '/lab/c' } },
			'./data.server.js': {
				content: given.content,
				fingerShares: (id, layouts) => ({ id, layouts })
			},
			'./driver-files.server.js': { appText: (name, language) => `${language}:${name}` },
			'./layout-keys.server.js': {
				CODE_SYMBOLS: ['(', ')', '{'],
				DIGITS: ['1', '2'],
				LAYERS: ['base', 'option'],
				handOf: (code) => (code.startsWith('R') ? 'right' : 'left'),
				isOnLetterRows: (code) => !code.startsWith('D'),
				letterKeys: (model) => new Map(Object.entries(LETTERS[model.name])),
				modelOfKeys: (name, keys) => ({ name, keys }),
				registryLayout: (id, convention) => ({ name: id, convention }),
				sharedLetters: shared,
				stillBoard: (model, options, id) => ({ model: model.name, options, id }),
				wayToType: (model, character) => given.ways[model.name][character] ?? null
			},
			'./pressed-boards.server.js': {
				pressedBoard: (id, geometry, language, page) =>
					given.pressed?.includes(id) ? { svg: { id, geometry, ...page }, pressed: language } : null
			}
		},
		globOf({ [`${FOLDER}/*/*.json`]: words })
	);
}
