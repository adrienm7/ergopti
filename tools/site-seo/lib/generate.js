// tools/site-seo/lib/generate.js

/**
 * ==============================================================================
 * MODULE: Post-Build SEO Generation
 * DESCRIPTION:
 * The one step the site build runs after prerendering: it reads the output and
 * writes the share images, sitemap.xml, sitemap-images.xml, robots.txt,
 * llms.txt, a llms-full.txt per language, the IndexNow key file, the release feeds when a
 * releases snapshot is given, and optionally the meta CSP of every page.
 *
 * FEATURES & RATIONALE:
 * 1. Share images and the CSP are written first, because they change the files
 *    the other generators read.
 * 2. Every file is derived from the output, so running it twice is a no-op and
 *    the gate can rebuild the same text to prove the files are in sync.
 * ==============================================================================
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { injectCsp } from './csp.js';
import { buildAtom, buildRss } from './feed.js';
import { buildLlmsFullTxt, buildLlmsTxt, llmsFullFile, llmsFullLocales } from './llms.js';
import { missingShareCards, renderShareCard } from './share-image.js';
import { readSite } from './site-pages.js';
import { buildImageSitemap, buildRobots, buildSitemap } from './sitemap.js';

/**
 * Generates every SEO file of a build output.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string} root The output folder.
 * @param {{base?: string, releases?: Array<object> | null, csp?: boolean,
 *   log?: (message: string) => void}} [options] The base path, a GitHub
 *   releases snapshot for the feeds, whether to inject the CSP, a logger.
 * @returns {Promise<string[]>} The files written, relative to root.
 */
export async function generate(
	config,
	root,
	{ base = '', releases = null, csp = false, log = () => {} } = {}
) {
	const written = [];
	const write = (relative, content) => {
		const full = path.join(root, relative);
		fs.mkdirSync(path.dirname(full), { recursive: true });
		fs.writeFileSync(full, content);
		written.push(relative);
	};
	let site = readSite(config, root, { base });
	if (csp) {
		// Every page is checked before any is written, so a refused page never
		// leaves the build half protected. The app web views below an excluded
		// prefix are app resources with their own policy, not site pages.
		const protectedPages = site.pages
			.filter((page) => !page.excluded)
			.map((page) => {
				try {
					return { file: page.file, html: injectCsp(config, page.source) };
				} catch (error) {
					throw new Error(`${page.file}: ${error.message}`);
				}
			});
		for (const page of protectedPages) write(page.file, page.html);
		log(`site-seo: CSP added to ${protectedPages.length} pages`);
	}
	const cards = missingShareCards(config, site.pages, site.files);
	// Several at once: one after the other they took most of the step's time.
	const queue = [...cards];
	const draw = async () => {
		for (let card = queue.shift(); card; card = queue.shift())
			write(card.file, await renderShareCard(config, card));
	};
	await Promise.all(Array.from({ length: os.availableParallelism() }, draw));
	if (cards.length) log(`site-seo: ${cards.length} share images rendered`);
	if (csp || cards.length) site = readSite(config, root, { base });
	write('sitemap.xml', buildSitemap(site.pages));
	write('sitemap-images.xml', buildImageSitemap(config, site.pages));
	write('robots.txt', buildRobots(config));
	write('llms.txt', buildLlmsTxt(config, site.pages));
	for (const locale of llmsFullLocales(config, site.pages))
		write(llmsFullFile(locale), buildLlmsFullTxt(config, site.pages, locale));
	write(`${config.indexnow.key}.txt`, `${config.indexnow.key}\n`);
	if (releases !== null) {
		write('changelog.xml', buildRss(config, releases));
		write('changelog.atom', buildAtom(config, releases));
	}
	log(
		`site-seo: ${site.pages.filter((page) => page.indexable).length} indexable of ${site.pages.length} pages; ${written.length} files written`
	);
	return written;
}
