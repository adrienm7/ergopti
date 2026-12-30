// tools/build/site/build-site-seo.cjs

/**
 * ==============================================================================
 * MODULE: Site Search Files
 * DESCRIPTION:
 * The last step of the site build: gives the built site its sitemaps, robots.txt,
 * llms files and one share image per page, through the site-seo tool.
 *
 * FEATURES & RATIONALE:
 * 1. Only the site itself gets them. A copy under a base path, such as the
 *    development site, stays out of search engines: no such file, and every page
 *    says noindex. A copy's sitemap would list addresses that are not the site's.
 * 2. --check judges a built site without writing to it: the site itself by the
 *    whole site-seo gate, which misses any of these files or a page's share image,
 *    a copy by the rule above.
 *
 * USAGE:
 *   node {tools.build}/site/build-site-seo.cjs                 after the build, in build/
 *   node {tools.build}/site/build-site-seo.cjs --check <site>  BASE_PATH says which one it is
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { siteSeo: lib } = require('../../lib/site/site-seo.cjs');

/** Findings shown before the rest is only counted. */
const SHOWN = 20;

/**
 * What a copy of the site has that would put it in a search engine.
 * @param {Readonly<object>} config The site-seo configuration.
 * @param {{files: Set<string>, pages: Array<object>}} site The copy, as readSite reads it.
 * @returns {string[]} One line per file or page.
 */
function copyProblems(config, site) {
	const images = `${config.share_image.directory}/`;
	const search = /^(?:.*\/)?(?:sitemap[^/]*\.xml|robots\.txt|llms(?:-full)?\.txt)$/;
	return [
		...[...site.files]
			.filter((file) => search.test(file) || file.startsWith(images))
			.map((file) => `${file} is for the site itself, not for a copy`),
		...site.pages
			.filter((page) => page.indexable)
			.map((page) => `${page.path} does not say noindex`)
	];
}

/**
 * Judges a built site.
 * @param {string} root Its folder.
 * @param {string} base Its base path, empty for the site itself.
 * @returns {Promise<string[]>} One line per problem.
 */
async function check(root, base) {
	const { loadConfig } = await lib('config.js');
	const { readSite } = await lib('site-pages.js');
	const { runGate } = await lib('gate.js');
	const config = loadConfig();
	const site = readSite(config, root, { base });
	if (base !== '') return copyProblems(config, site);
	return runGate(config, site, root).map(
		({ page, rule, message }) => `${page} [${rule}] ${message}`
	);
}

async function main() {
	const [option, folder, ...rest] = process.argv.slice(2);
	const base = process.env.BASE_PATH ?? '';
	if (option === '--check' && folder && rest.length === 0) {
		const problems = await check(path.resolve(folder), base);
		for (const problem of problems.slice(0, SHOWN)) console.error(`  ${problem}`);
		if (problems.length > 0) throw new Error(`${problems.length} problem(s) for search engines`);
		console.log(`Search files of ${base || 'the site'}: OK.`);
		return;
	}
	if (option !== undefined) throw new Error('usage: build-site-seo.cjs [--check <site>]');
	if (base !== '') {
		console.log(`Search files: none for a copy of the site (${base}).`);
		return;
	}
	const { loadConfig } = await lib('config.js');
	const { generate } = await lib('generate.js');
	await generate(loadConfig(), path.join(repoPaths.REPO_ROOT, 'build'), { log: console.log });
}

if (require.main === module)
	main().catch((error) => {
		console.error(`build-site-seo: ${error.message}`);
		process.exitCode = 1;
	});

module.exports = Object.freeze({ check, copyProblems });
