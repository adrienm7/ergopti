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
import { useBoards, useGroups } from './board-use.server.js';
import { boardLayers, layerBoard } from './data.server.js';

/** The layer each width starts on. */
const DEFAULTS = { wide: 'all', narrow: 'base' };

/** The words of one layer: its name in the list and its caption. */
function described({ id, dead }, t) {
	const name = dead === null ? t(`board.layers.${id}.name`) : t(`board.dead.${dead}`);
	const caption =
		dead === null ? t(`board.layers.${id}.caption`) : t('board.dead_caption', { name });
	return { id, name, caption };
}

/**
 * The ids of every drawing the list offers.
 * @returns {string[]} The layers of the layout's file, then the layout at work.
 */
export const drawingIds = () => [...boardLayers().map(({ id }) => id), ...useBoards().keys()];

/**
 * One drawing of the list. Its name is not that of the same layer drawn with the page: the
 * browser would cut its hatched keys with the outlines of that one, which is hidden then.
 * @param {string} id An id of drawingIds.
 * @returns {string|undefined} SVG, or nothing when there is no such drawing.
 */
export const drawing = (id) => layerBoard(id, `chosen-${id}`) ?? useBoards().get(id)?.();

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
			...useGroups(words)
		]
	};
}
