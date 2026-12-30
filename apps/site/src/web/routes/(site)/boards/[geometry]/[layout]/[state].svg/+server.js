// apps/site/src/web/routes/(site)/boards/[geometry]/[layout]/[state].svg/+server.js

import { error } from '@sveltejs/kit';
import { pressedDrawing, pressedDrawings } from '#lib/server/pressed-boards.server.js';

export const prerender = true;

/** Every drawing a pressed key leads to, for the prerenderer. */
export function entries() {
	return pressedDrawings();
}

/** The drawing js/board.js puts in the page when a key is pressed. */
export function GET({ params }) {
	const svg = pressedDrawing(params);
	if (svg === undefined) error(404);
	return new Response(svg, { headers: { 'content-type': 'image/svg+xml' } });
}
