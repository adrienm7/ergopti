// apps/site/src/web/routes/robots.txt/+server.js

/** Every page may be indexed; the sitemap names them. */
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { canonicalUrl, originFromCname } from '#lib/js/seo.js';

export const prerender = true;

const repoPaths = createRequire(resolve(process.cwd(), 'package.json'))('#paths');

export function GET() {
	const origin = originFromCname(readFileSync(repoPaths.abs('site.cname'), 'utf8'));
	const body = `User-agent: *\nAllow: /\n\nSitemap: ${canonicalUrl(origin, '/sitemap.xml')}\n`;
	return new Response(body, { headers: { 'content-type': 'text/plain; charset=utf-8' } });
}
