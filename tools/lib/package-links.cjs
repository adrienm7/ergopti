// tools/lib/package-links.cjs

/**
 * ==============================================================================
 * MODULE: Published Package Links
 * DESCRIPTION:
 * Finds the dead links of a package's README and package.json before npm shows
 * them, because a published page changes only with a new version.
 *
 * FEATURES & RATIONALE:
 * 1. Offline: a link to the site must have its page file in the site's routes,
 *    a link to the repository (its pages or its raw files, on main) must be a
 *    file or folder of this checkout, and a relative link must exist, since
 *    npm resolves it from the package's folder on GitHub.
 * 2. Every other address is another project's: a network check, not a gate,
 *    can tell whether it still answers, so it is left out here.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('./repo-paths.cjs');

// The repository's page on GitHub, read from the one URL that spells it.
const REPOSITORY_PAGE = repoPaths.manifest.release_download.split('/releases/')[0];
const SLUG = new URL(REPOSITORY_PAGE).pathname;
const SITE = `https://${fs.readFileSync(path.join(repoPaths.REPO_ROOT, 'CNAME'), 'utf8').trim()}`;

// Pages of the repository that are no file: its home and its issues.
const REPOSITORY_SECTIONS = new Set(['', '/', '/issues']);

// Where the site keeps the pages an address without a language opens. Former
// addresses only redirect: they live outside these folders, so none is a page.
const PAGE_FOLDERS = [['(site)', '[[lang=language]]'], ['(site)']];

/**
 * Tells whether the site serves a page at an address, in its default language.
 * @param {string} address A path such as « /learn ».
 * @returns {boolean} Whether its page file exists.
 */
function isSitePage(address) {
	return PAGE_FOLDERS.some((folders) =>
		fs.existsSync(path.join(repoPaths.abs('site'), 'routes', ...folders, address, '+page.svelte'))
	);
}

/**
 * Lists the link targets of a Markdown text, outside code blocks.
 * @param {string} markdown The text.
 * @returns {string[]} The targets, anchors included.
 */
function linksOf(markdown) {
	const prose = markdown.replace(/^```[\s\S]*?^```$/gm, '').replace(/`[^`\n]*`/g, '');
	return [...prose.matchAll(/\]\(([^)\s]+)\)/g)].map((match) => match[1]);
}

/**
 * Tells why one link is dead.
 * @param {string} link A link target.
 * @param {string} dir The package's folder.
 * @param {{isPage: (address: string) => boolean, root: string}} context The site's pages and
 *   the checkout.
 * @returns {string|null} The reason, or null for a live or foreign link.
 */
function deadReason(link, dir, { isPage, root }) {
	const [target] = link.split('#');
	if (target === '') return null;
	const exists = (base, rel) => fs.existsSync(path.join(base, decodeURIComponent(rel)));
	if (!/^[a-z]+:/i.test(target)) return exists(dir, target) ? null : 'no such file';
	const { origin, pathname } = new URL(target);
	if (origin === SITE) {
		const page = pathname.replace(/(?<=.)\/$/, '');
		return isPage(page) ? null : 'no such page of the site';
	}
	const onGitHub = origin === new URL(REPOSITORY_PAGE).origin;
	const isRaw = origin === 'https://raw.githubusercontent.com';
	if (!(onGitHub || isRaw) || !`${pathname}/`.startsWith(`${SLUG}/`)) return null;
	const rest = pathname.slice(SLUG.length);
	if (onGitHub && REPOSITORY_SECTIONS.has(rest)) return null;
	const file = (onGitHub ? /^\/(?:tree|blob)\/main\/(.+)$/ : /^\/main\/(.+)$/).exec(rest);
	return file && exists(root, file[1]) ? null : 'no such file of the repository on main';
}

/**
 * Lists the dead links of a package.
 * @param {string} dir The package's folder.
 * @param {{isPage?: (address: string) => boolean, root?: string}} [context] The site's
 *   pages, and the checkout the repository links are looked up in.
 * @returns {string[]} One line per dead link, empty when all are live.
 */
function deadLinks(dir, { isPage = isSitePage, root = repoPaths.REPO_ROOT } = {}) {
	const pkg = JSON.parse(fs.readFileSync(path.join(dir, 'package.json'), 'utf8'));
	const links = linksOf(fs.readFileSync(path.join(dir, 'README.md'), 'utf8'));
	if (pkg.homepage) links.push(pkg.homepage);
	if (pkg.bugs) links.push(pkg.bugs);
	return links.flatMap((link) => {
		const reason = deadReason(link, dir, { isPage, root });
		return reason ? [`${link}: ${reason}`] : [];
	});
}

module.exports = Object.freeze({ REPOSITORY_PAGE, SITE, isSitePage, deadLinks });
