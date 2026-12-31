// tools/test/svelte-site/support/site-data-world.mjs

/**
 * ==============================================================================
 * MODULE: Site Data World
 * DESCRIPTION:
 * A small set of generated data and a small layout, and
 * lib/server/data.server.js loaded over them.
 * ==============================================================================
 */

import { loadServerModule } from './mutation-site-server-loader.mjs';
import { up } from './site-specifiers.mjs';

const result = (layout, mark, sfb, roll, fingers = {}) => ({
	layout,
	mark,
	metrics: { sfb, roll, home: 1 },
	finger_shares: fingers
});
const hands = (base) =>
	Object.fromEntries(
		['lp', 'lr', 'lm', 'li', 'rp', 'rr', 'rm', 'ri'].map((key, i) => [key, base + i])
	);

/** The generated files, fresh so that a test can change them. */
export const data = () => ({
	content: { layouts: [{ id: 'other' }, { id: 'ergopti', version: '9.1' }] },
	keys: {
		'analysis.weights.a': { value: 2 },
		'analysis.weights.b': { value: 0 },
		'analysis.weights.c': { value: 1 },
		'other.weights.d': { value: 3 },
		'share.key': { value: 12, unit: '%' },
		'plain.key': { value: 'text', unit: 'ms' },
		'zero.key': { value: 0 }
	},
	metrics: {
		metrics: [
			{ id: 'sfb', better: 'lower', digits: 7, unit: '%', name: 'n-sfb' },
			{ id: 'roll', better: 'higher', digits: 8, unit: null, name: 'n-roll' },
			{ id: 'home', better: 'none', digits: 9, unit: '%', name: 'n-home' }
		],
		layouts: [
			{ id: 'ergopti', name: 'Ours', compared: true },
			{ id: 'fast', name: 'Fast', compared: true },
			{ id: 'qwerty_fr_us_dead', name: 'Raw name', compared: true },
			{ id: 'aside', name: 'Aside', compared: false }
		],
		corpora: [
			{
				id: 'c',
				licence: 'L',
				language: 'fr',
				results: [
					result('qwerty_fr_us_dead', 100, 5, 1, hands(30)),
					result('ergopti', 150, 3, 9, hands(10)),
					result('fast', 200, 2, 5, hands(20)),
					result('aside', 300, 1, 20),
					{ ...result('broken', 400, 0, 99), incomplete: true }
				]
			}
		]
	}
});

/** The keys of the layout the pages draw. */
export const layout = () => {
	const key = (base, shift, option) => ({
		...(base && { base: { kind: 'text', text: base } }),
		...(shift && { shift: { text: shift } }),
		...(option && { option: { text: option } })
	});
	return {
		keys: {
			KeyA: key('a', 'A', 'à'),
			KeyS: key('s', 'S'),
			KeyD: key(undefined, 'D', '$')
		}
	};
};

/**
 * lib/server/data.server.js over a world.
 * @param {object} [given]
 * @param {ReturnType<typeof data>} [given.files] The generated data.
 * @param {object} [given.model] The layout.
 * @param {object[]} [given.layers] The states of the layout's layers, as keyviz lists them.
 * @param {object[]} [given.reached] The states its keys lead to.
 * @param {object} [given.reference] The keys of the usual layout.
 * @returns {Promise<{module: object, seen: object[]}>} The module and what was drawn or read.
 */
export async function loadData({
	files = data(),
	model = layout(),
	layers = [],
	reached = [],
	reference = {}
} = {}) {
	const seen = [];
	const note = (kind, value) => (seen.push({ kind, ...value }), `${kind} svg`);
	const json = `${up(2)}content/data/_generated`;
	const module = await loadServerModule('data.server.js', {
		'@ergopti/keyviz': {
			parseKeylayout: (text, options) => {
				seen.push({ kind: 'parsed', text, options });
				return model;
			},
			mergeLabels: () => 'labels',
			layerStateChoices: (...args) => {
				seen.push({ kind: 'choices', args });
				return layers;
			},
			layerStateOptions: (state) => ({ options: state.layer })
		},
		'./board-states.server.js': {
			stateId: ({ layer, deadKey }, deadName) =>
				[deadKey && `dead ${deadName(deadKey)}`, layer].filter(Boolean).join(' '),
			reachedStates: (board) => (seen.push({ kind: 'reached', board }), reached),
			stateDrawing: (drawn, state, id) => note('state', { drawn, state, id })
		},
		'#layouts-registry/ergopti/ergopti.keylayout?raw': { default: 'the layout' },
		[`${json}/site_content.json`]: { default: files.content },
		[`${json}/data_keys.json`]: { default: { keys: files.keys } },
		[`${json}/layout_metrics.json`]: { default: files.metrics },
		'./driver-files.server.js': { appText: (name, language) => `${language}:${name}` },
		'./hotstring-catalogue.server.js': {
			hotstringFamilies: () => [
				{ sections: [{ entries: [['ab', 'first']] }] },
				{ sections: [{ entries: [] }, { entries: [['c★', 'second']] }] }
			]
		},
		'./layout-keys.server.js': {
			HOME_KEYS: ['KeyA', 'KeyS'],
			referenceLayout: (id) => ({ keys: reference[id] }),
			stillBoard: (drawn, options, id) => note('board', { drawn, options, id })
		},
		'../i18n/index.js': {
			translator: (language) => ({ t: (key) => `${language}:${key}` })
		}
	});
	return { module, seen };
}
