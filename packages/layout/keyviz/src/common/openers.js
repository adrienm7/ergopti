// packages/layout/keyviz/src/common/openers.js

/**
 * ==============================================================================
 * MODULE: Dead Key Openers
 * DESCRIPTION:
 * Which keys of a board start the dead key it shows, for a second press on one
 * of them to close it.
 * ==============================================================================
 */

/**
 * The keys that start the shown dead key, and what each shows for it. Those that start it on
 * a layer the view shows are the ones a reader sees, with their own characters; a dead key no
 * shown layer starts is left by the keys that start it elsewhere, which show it alone.
 * @param {object} model - From parseKeylayout.
 * @param {string|null} deadKey - The dead-key state shown.
 * @param {Array<{slot: string, layer: string}>} slots - The layers the view shows.
 * @returns {Map<string, Object<string, object>>} Per key code, its cells by layer.
 */
export function openers(model, deadKey, slots) {
	const starting = Object.entries(deadKey === null ? {} : model.keys).flatMap(([code, cells]) => {
		const layers = Object.keys(cells).filter((layer) => cells[layer].state === deadKey);
		return layers.length === 0 ? [] : [{ code, cells, layers }];
	});
	const shown = slots.map(({ layer }) => layer);
	const seen = starting.filter(({ layers }) => layers.some((layer) => shown.includes(layer)));
	if (seen.length > 0) return new Map(seen.map(({ code, cells }) => [code, cells]));
	return new Map(
		starting.map(({ code, cells, layers }) => [code, { [shown[0]]: cells[layers[0]] }])
	);
}
