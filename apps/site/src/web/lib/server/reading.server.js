// apps/site/src/web/lib/server/reading.server.js

/**
 * ==============================================================================
 * MODULE: Reading Pages
 * DESCRIPTION:
 * The data of one Learn page, article, post or term, with its head and its
 * structured data. The three routes differ only by their content folder.
 * ==============================================================================
 */

import { error } from '@sveltejs/kit';
import {
	article,
	breadcrumbList,
	definedTermSet
} from '../../../../../../tools/site-seo/lib/jsonld.js';
import { translator } from '../i18n/index.js';
import { ROUTES } from '../navigation.js';
import { pageHead, seo } from './head.server.js';
import { glossarySet, readPage } from './learn.server.js';

const { t } = translator();
/** The list each folder's pages sit under, below Learn itself. */
const LISTS = {
	articles: null,
	glossary: { route: ROUTES.glossary, label: 'learn.glossary' },
	posts: { route: ROUTES.blog, label: 'learn.blog' }
};

/** The Article node of an article or a post. */
function articleNode(page) {
	return article(seo, {
		type: page.published ? 'BlogPosting' : 'Article',
		path: page.href,
		headline: page.pageTitle,
		description: page.description,
		inLanguage: 'en',
		dateModified: page.reviewed,
		datePublished: page.published,
		sources: page.sources.map((source) => source.url)
	});
}

/**
 * One page to read.
 * @param {'articles'|'glossary'|'posts'} folder The content folder.
 * @param {string} slug The page.
 * @returns {{page: object, head: string}} What the route renders.
 */
export function readingPage(folder, slug) {
	const page = readPage(folder, slug);
	if (!page) error(404);
	const list = LISTS[folder];
	const trail = [
		{ name: t('site.name'), path: ROUTES.home },
		{ name: t('learn.name'), path: ROUTES.learn },
		...(list ? [{ name: t(list.label), path: list.route }] : []),
		{ name: page.title, path: page.href }
	];
	return {
		page,
		head: pageHead({
			path: page.href,
			title: folder === 'glossary' ? t('learn.term_title', { term: page.title }) : page.pageTitle,
			description: page.description,
			modified: page.reviewed,
			jsonld: [breadcrumbList(seo, trail), ...(folder === 'glossary' ? [] : [articleNode(page)])]
		})
	};
}

/**
 * The structured data of the glossary's index.
 * @param {{href: string, title: string, summary: string, aliases: string[]}[]} terms Its terms.
 * @returns {object} A DefinedTermSet node.
 */
export function glossaryJsonld(terms) {
	return definedTermSet(seo, {
		name: glossarySet.name,
		description: glossarySet.description,
		path: ROUTES.glossary,
		terms: terms.map((term) => ({
			id: term.href.split('/').at(-1),
			name: term.title,
			description: term.summary,
			aliases: term.aliases
		}))
	});
}
