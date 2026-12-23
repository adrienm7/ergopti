// apps/site/src/web/routes/(site)/ergopti/layers/[layer].svg/+server.js

import { error } from '@sveltejs/kit';
import { drawing, drawingIds } from '#lib/server/board-layers.server.js';

export const prerender = true;

/** Every drawing of the list, for the prerenderer. */
export function entries() {
	return drawingIds().map((layer) => ({ layer }));
}

/** The drawing js/board.js puts in the page when the layer is chosen. */
export function GET({ params }) {
	const svg = drawing(params.layer);
	if (svg === undefined) error(404);
	return new Response(svg, { headers: { 'content-type': 'image/svg+xml' } });
}
