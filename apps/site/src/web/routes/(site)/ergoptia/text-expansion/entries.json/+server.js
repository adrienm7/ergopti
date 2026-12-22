// apps/site/src/web/routes/(site)/ergoptia/text-expansion/entries.json/+server.js

import { hotstringFamilies } from '#lib/server/hotstring-catalogue.server.js';

export const prerender = true;

/** Every abbreviation of every family, [typed, written], for js/find.js. */
export function GET() {
	return Response.json(
		hotstringFamilies().flatMap(({ sections }) => sections.flatMap(({ entries }) => entries))
	);
}
