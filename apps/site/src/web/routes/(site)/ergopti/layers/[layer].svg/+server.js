// apps/site/src/web/routes/(site)/ergopti/layers/[layer].svg/+server.js

import { error } from '@sveltejs/kit';
import { boardLayers, FREQUENCY, layerBoard } from '#lib/server/data.server.js';

export const prerender = true;

/** Every layer of the layout, for the prerenderer. */
export function entries() {
	return [...boardLayers().map(({ id }) => id), FREQUENCY].map((layer) => ({ layer }));
}

/** The drawing js/board.js puts in the page when the layer is chosen. */
export function GET({ params }) {
	const svg = layerBoard(params.layer);
	if (svg === undefined) error(404);
	return new Response(svg, { headers: { 'content-type': 'image/svg+xml' } });
}
