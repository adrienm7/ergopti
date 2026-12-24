// apps/site/src/web/lib/server/reading.server.js

/**
 * ==============================================================================
 * MODULE: Reading Pages
 * DESCRIPTION:
 * The data of one Learn page, article, post, term or layout, with its head and
 * its structured data. The four routes differ only by their content folder.
 * ==============================================================================
 */

import { error } from '@sveltejs/kit';
import { article, breadcrumbList, definedTermSet } from '#site-seo/lib/jsonld.js';
import { translator } from '../i18n/index.js';
import { DEFAULT_LANGUAGE, LANGUAGES, inLanguage } from '../i18n/languages.js';
import { ROUTES } from '../navigation.js';
import { pageHead, seo } from './head.server.js';
import { glossarySet, readPage, slugs } from './learn.server.js';

/** The list each folder's pages sit under, below Learn itself. */
const LISTS = {
	articles: null,
	glossary: { route: ROUTES.glossary, label: 'learn.glossary' },
	posts: { route: ROUTES.blog, label: 'learn.blog' },
	layouts: { route: ROUTES.layouts, label: 'learn.layouts.name' }
};

/**
 * Every page of a folder in every language, for the prerenderer.
 * @param {'articles'|'glossary'|'posts'|'layouts'} folder The content folder.
 * @returns {{slug: string, lang?: string}[]} The parameters of the route.
 */
export function readingEntries(folder) {
	return LANGUAGES.flatMap((language) =>
		slugs(language, folder).map((slug) => ({
			slug,
			lang: language === DEFAULT_LANGUAGE ? undefined : language
		}))
	);
}

/** The Article node of an article or a post. */
function articleNode(language, page) {
	return article(seo, {
		type: page.published ? 'BlogPosting' : 'Article',
		path: inLanguage(language, page.href).path,
		headline: page.pageTitle,
		description: page.description,
		inLanguage: language,
		dateModified: page.reviewed,
		datePublished: page.published,
		sources: page.sources.map((source) => source.url)
	});
}

/**
 * One page to read.
 * @param {string|undefined} lang The language of its address, none for the default one.
 * @param {'articles'|'glossary'|'posts'|'layouts'} folder The content folder.
 * @param {string} slug The page.
 * @returns {{page: object, head: string}} What the route renders.
 */
export function readingPage(lang, folder, slug) {
	const language = lang ?? DEFAULT_LANGUAGE;
	const { t } = translator(language);
	const page = readPage(language, folder, slug);
	if (!page) error(404);
	const list = LISTS[folder];
	const trail = [
		{ name: t('site.name'), path: ROUTES.home },
		{ name: t('learn.name'), path: ROUTES.learn },
		...(list ? [{ name: t(list.label), path: list.route }] : []),
		{ name: page.title, path: page.href }
	].map(({ name, path }) => ({ name, path: inLanguage(language, path).path }));
	return {
		page,
		head: pageHead({
			language,
			path: page.href,
			title: folder === 'glossary' ? t('learn.term_title', { term: page.title }) : page.pageTitle,
			description: page.description,
			modified: page.reviewed,
			jsonld: [
				breadcrumbList(seo, trail),
				...(folder === 'glossary' ? [] : [articleNode(language, page)])
			]
		})
	};
}

/**
 * The structured data of the glossary's index.
 * @param {string} language Its language.
 * @param {{href: string, title: string, summary: string, aliases: string[]}[]} terms Its terms.
 * @returns {object} A DefinedTermSet node.
 */
export function glossaryJsonld(language, terms) {
	const { name, description } = glossarySet(language);
	return definedTermSet(seo, {
		name,
		description,
		path: inLanguage(language, ROUTES.glossary).path,
		terms: terms.map((term) => ({
			id: term.href.split('/').at(-1),
			name: term.title,
			description: term.summary,
			aliases: term.aliases
		}))
	});
}
