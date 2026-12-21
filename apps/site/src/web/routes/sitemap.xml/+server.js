// apps/site/src/web/routes/sitemap.xml/+server.js

/** The XML sitemap of every prerendered page, from the route census. */
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { originFromCname, sitemapXml } from '#lib/js/seo.js';
import { pagePaths } from '#lib/server/pages.server.js';

export const prerender = true;

const repoPaths = createRequire(resolve(process.cwd(), 'package.json'))('#paths');

export function GET() {
	const origin = originFromCname(readFileSync(repoPaths.abs('site.cname'), 'utf8'));
	return new Response(sitemapXml(origin, pagePaths()), {
		headers: { 'content-type': 'application/xml; charset=utf-8' }
	});
}
