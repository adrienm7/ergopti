// apps/site/src/web/lib/server/pressed-boards.server.js

/**
 * ==============================================================================
 * MODULE: Pressed Boards
 * DESCRIPTION:
 * The drawings of every layout a page shows whose whole file is here: its keys
 * can be pressed as those of our layout are (board-states.server.js). Of the
 * others only the letters typed alone are known, and they stay pictures.
 * ==============================================================================
 */

import { existsSync } from 'node:fs';
import catalogue from '../../content/compare/pairs.json';
import { translator } from '../i18n/index.js';
import { referenceFile } from '../keyboard/referenceLayouts.js';
import { SITE_GEOMETRY } from '../keyboard/siteGeometry.js';
import {
	boardWords,
	reachedStates,
	startButtons,
	stateDrawing,
	stateId
} from './board-states.server.js';
import { content } from './data.server.js';
import { repoPaths } from './driver-files.server.js';
import { referenceLayout, registryLayout } from './layout-keys.server.js';

/** Where the drawings are served from. */
const FOLDER = '/boards';
/** The keyboards these layouts are drawn on: the site's own, and the one sold in France. */
const GEOMETRIES = [SITE_GEOMETRY, 'iso'];

/** How each layout is read from its file, by the id our analyzer measures it under. */
const files = new Map();
for (const { registry, metrics } of Object.values(catalogue.layouts)) {
	const declared = content.layouts.find(({ id }) => id === registry);
	if (declared) files.set(metrics, () => registryLayout(registry, declared.keycode_convention));
	else if (existsSync(repoPaths.abs('layouts.reference', referenceFile(metrics))))
		files.set(metrics, () => referenceLayout(metrics));
}

/** Each layout read once, with the states its keys lead to. */
const read = new Map();
function layoutFile(id) {
	if (!read.has(id) && files.has(id)) {
		const model = files.get(id)();
		const states = new Map(reachedStates({ model }).map((state) => [stateId(state), state]));
		read.set(id, { model, states });
	}
	return read.get(id);
}

/**
 * A layout drawn with the keys to press, when its file is here.
 * @param {string} id The layout, as our analyzer names it.
 * @param {string} geometry The keyboard it is drawn on.
 * @param {string|undefined} language The language of the page.
 * @param {{name: string, keys?: object}} page The drawing's own name on its page, and the marks
 *   of the page on some of its keys.
 * @returns {{svg: string, pressed: {source: string, words: object, buttons: object[]}}|null}
 */
export function pressedBoard(id, geometry, language, { name, keys }) {
	const file = layoutFile(id);
	if (!file) return null;
	if (!GEOMETRIES.includes(geometry)) throw new Error(`pressed boards: no drawing on ${geometry}`);
	const { model, states } = file;
	const words = boardWords(translator(language).t);
	return {
		svg: stateDrawing({ model, geometry, keys }, states.get('base'), name),
		pressed: {
			source: `${FOLDER}/${geometry}/${id}`,
			words,
			buttons: startButtons(model, words, geometry)
		}
	};
}

/**
 * Every drawing the keys lead to, for the prerenderer.
 * @returns {{geometry: string, layout: string, state: string}[]} What its address holds.
 */
export const pressedDrawings = () =>
	GEOMETRIES.flatMap((geometry) =>
		[...files.keys()].flatMap((layout) =>
			[...layoutFile(layout).states.keys()].map((state) => ({ geometry, layout, state }))
		)
	);

/**
 * One of these drawings.
 * @param {{geometry: string, layout: string, state: string}} asked What its address holds.
 * @returns {string|undefined} SVG, or nothing when no key leads there.
 */
export function pressedDrawing({ geometry, layout, state }) {
	const file = layoutFile(layout);
	const shown = file?.states.get(state);
	if (!shown || !GEOMETRIES.includes(geometry)) return undefined;
	return stateDrawing({ model: file.model, geometry }, shown, `chosen-${layout}-${state}`);
}
