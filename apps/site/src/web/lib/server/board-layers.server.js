// apps/site/src/web/lib/server/board-layers.server.js

/**
 * ==============================================================================
 * MODULE: Board Layers
 * DESCRIPTION:
 * What a keyboard drawing with several characters per key gives its page: the
 * whole drawing for a wide screen, the key alone for a narrow one, and the
 * list of every layer the layout's file holds, each with its caption.
 * ==============================================================================
 */

import { translator } from '#lib/i18n/index.js';
import { boardLayers, busiestKeys, FREQUENCY, layerBoard } from './data.server.js';

/** The layer each width starts on. */
const DEFAULTS = { wide: 'all', narrow: 'base' };

/** The words of one layer: its name in the list and its caption. */
function described({ id, dead }, t) {
	const name = dead === null ? t(`board.layers.${id}.name`) : t(`board.dead.${dead}`);
	const caption =
		dead === null ? t(`board.layers.${id}.caption`) : t('board.dead_caption', { name });
	return { id, name, caption };
}

/** The words of the drawing coloured by use, which name its busiest keys: colour alone says nothing. */
function usage({ t, number }) {
	const [first, second, third] = busiestKeys(3).map(
		({ key, share }) => `${key}\u00a0(${number(share, { style: 'percent' })})`
	);
	return {
		id: FREQUENCY,
		name: t(`board.layers.${FREQUENCY}.name`),
		caption: t(`board.layers.${FREQUENCY}.caption`, { first, second, third })
	};
}

/**
 * The drawings and the list of the layout's layers.
 * @param {string} [language] The language of their words.
 * @returns {{shown: {width: string, id: string, svg: string, caption: string}[],
 *   groups: {id: string, layers: {id: string, name: string, caption: string}[]}[]}}
 */
export function layeredBoard(language) {
	const words = translator(language);
	const { t } = words;
	const layers = boardLayers();
	const all = layers.map((layer) => described(layer, t));
	const [keys, dead, last] = [[], [], []];
	for (const [i, { dead: made }] of layers.entries())
		(made === null ? (all[i].id === DEFAULTS.wide ? last : keys) : dead).push(all[i]);
	return {
		shown: Object.entries(DEFAULTS).map(([width, id]) => ({
			width,
			...all.find((layer) => layer.id === id),
			svg: layerBoard(id)
		})),
		groups: [
			{ id: 'keys', layers: keys },
			{ id: 'dead', layers: dead },
			{ id: 'whole', layers: last },
			{ id: 'use', layers: [usage(words)] }
		]
	};
}
