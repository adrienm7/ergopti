// apps/site/src/web/lib/js/seo.js

/**
 * ==============================================================================
 * MODULE: Site SEO — Page Metadata and Structured Data
 * DESCRIPTION:
 * Builds what search engines and link previews read from each prerendered
 * page: the canonical URL, the Open Graph and Twitter fields, and the
 * schema.org JSON-LD graph (the website, the organisation behind it, the
 * page's breadcrumbs and, for a product page, the software it presents).
 *
 * FEATURES & RATIONALE:
 * 1. One origin: the site's address comes from the CNAME file the deployment
 *    serves, passed in by the caller, so the canonical URLs follow a domain
 *    change.
 * 2. Pure functions: a page's head is computed from its data, so the sitemap,
 *    the tests and the pages agree on every URL.
 * 3. Escaped JSON-LD: `<` is written `\u003c`, so no text of the data can
 *    close the script element that carries it.
 * ==============================================================================
 */

/**
 * The absolute URL of a site path.
 * @param {string} origin The site's origin, such as `https://ergopti.fr`.
 * @param {string} path A path starting with `/`.
 * @returns {string} The canonical URL: no trailing slash but on the root,
 *   since the static adapter writes `page.html` and the host serves it at
 *   `/page` (SvelteKit's default `trailingSlash: 'never'`).
 * @throws {Error} When the path is not absolute.
 */
export function canonicalUrl(origin, path) {
	if (!path.startsWith('/')) throw new Error(`seo: path ${path} is not absolute`);
	const clean = path.length > 1 ? path.replace(/\/+$/, '') : path;
	return `${origin.replace(/\/$/, '')}${clean}`;
}

/**
 * The origin the site is served from, read from its CNAME file's text.
 * @param {string} cname The CNAME file's content.
 * @returns {string} An `https://` origin.
 * @throws {Error} When the file holds no host name.
 */
export function originFromCname(cname) {
	const host = cname.trim();
	if (!/^[a-z0-9.-]+\.[a-z]{2,}$/i.test(host))
		throw new Error(`seo: CNAME holds no host (${host})`);
	return `https://${host}`;
}

/**
 * Serialize a JSON-LD object for a script element.
 * @param {object} data The structured data.
 * @returns {string} JSON safe inside `<script type="application/ld+json">`.
 */
export function jsonLd(data) {
	return JSON.stringify(data).replaceAll('<', '\\u003c');
}

/**
 * The structured-data graph of one page.
 * @param {{origin: string, path: string, title: string, description: string, siteName: string, language: string, crumbs?: {name: string, path: string}[], software?: {name: string, description: string, os: string[], category: string, version?: string, license?: string}}} page
 * @returns {object} A schema.org `@graph`.
 */
export function structuredData(page) {
	const url = canonicalUrl(page.origin, page.path);
	const site = `${canonicalUrl(page.origin, '/')}#website`;
	const graph = [
		{
			'@type': 'WebSite',
			'@id': site,
			url: canonicalUrl(page.origin, '/'),
			name: page.siteName,
			inLanguage: page.language
		},
		{
			'@type': 'WebPage',
			'@id': `${url}#page`,
			url,
			name: page.title,
			description: page.description,
			isPartOf: { '@id': site },
			inLanguage: page.language
		}
	];
	if (page.crumbs?.length)
		graph.push({
			'@type': 'BreadcrumbList',
			itemListElement: page.crumbs.map((crumb, i) => ({
				'@type': 'ListItem',
				position: i + 1,
				name: crumb.name,
				item: canonicalUrl(page.origin, crumb.path)
			}))
		});
	if (page.software)
		graph.push({
			'@type': 'SoftwareApplication',
			name: page.software.name,
			description: page.software.description,
			operatingSystem: page.software.os.join(', '),
			applicationCategory: page.software.category,
			...(page.software.version ? { softwareVersion: page.software.version } : {}),
			...(page.software.license ? { license: page.software.license } : {}),
			offers: { '@type': 'Offer', price: '0', priceCurrency: 'EUR' },
			url
		});
	return { '@context': 'https://schema.org', '@graph': graph };
}

/**
 * The XML sitemap of a set of pages.
 * @param {string} origin The site's origin.
 * @param {string[]} paths The prerendered page paths.
 * @returns {string} The sitemap document.
 */
export function sitemapXml(origin, paths) {
	const urls = [...new Set(paths)]
		.sort()
		.map((path) => `\t<url><loc>${canonicalUrl(origin, path)}</loc></url>`)
		.join('\n');
	return `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls}\n</urlset>\n`;
}
