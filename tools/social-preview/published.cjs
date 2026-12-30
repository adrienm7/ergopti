// tools/social-preview/published.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Publication
 * DESCRIPTION:
 * Where the social preview picture goes, and what the pages that show them say:
 * the README's top, and the share image the website names for its home pages
 * and its former pages.
 *
 * FEATURES & RATIONALE:
 * 1. The alternative texts are made of the picture's own words, so a page
 *    never describes an older picture.
 * 2. render.cjs writes these pages with the picture; test-social-preview.cjs
 *    refuses one that says something else.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const paths = require('#paths');
const products = require('#products');
const { BRAND } = require('./content.cjs');
const { DEFAULT_LANGUAGE, LANGUAGES, contentIn } = require('./languages.cjs');
const { escape } = require('./markup.cjs');
const { SIZE } = require('./page.cjs');
const { publicUrl } = require(paths.abs('tools.build', 'build-site-static.cjs'));

/**
 * The one picture, once per language: GitHub, the README and the English site show the
 * first file, the site's other languages their own. GitHub accepts one megabyte, and some
 * messengers drop a picture of more than 600 kB.
 */
const picture = (language) => {
	const file = path.join(
		__dirname,
		`picture/social-preview${language === DEFAULT_LANGUAGE ? '' : `.${language}`}.png`
	);
	const source = path.relative(paths.REPO_ROOT, file).split(path.sep).join('/');
	return { language, file, source, size: SIZE, maxBytes: 600_000 };
};
const PICTURES = LANGUAGES.map(picture);
const [PICTURE] = PICTURES;
const SOURCE = PICTURE.source;

const README = path.join(paths.REPO_ROOT, 'README.md');
const SITE_IMAGE = paths.abs('site', 'lib', 'share-image.json');
const BEGIN = '<!-- social-preview:begin (npm run render:social-preview) -->';
const END = '<!-- social-preview:end -->';

const title = ({ start, magic, end }) => `${BRAND}. ${start}${magic}${end}`;

/** What a reader who does not see the picture is told: every word, card by card. */
function altText(language) {
	const { TITLE, CARDS, FOOTER } = contentIn(language);
	const cards = CARDS.map(({ name, promise, groups }) => {
		const lists = groups.map(
			({ title: heading, features }) =>
				`${heading}: ${features.map(([, words]) => words).join(', ')}.`
		);
		return `${name}. ${promise}. ${lists.join(' ')}`;
	});
	const { promise, systems, address } = FOOTER;
	return [title(TITLE), ...cards, `${promise}. ${systems.join(', ')}. ${address}`].join(' ');
}

/** The same in a few words, for the networks that cut a long text (X, at 420 characters). */
function shortAltText(language) {
	const { TITLE, CARDS } = contentIn(language);
	return [title(TITLE), ...CARDS.map(({ name, promise }) => `${name}: ${promise}.`)].join(' ');
}

/**
 * The README with its picture up to date.
 * @param {string} readme - Its text, the two markers included.
 * @returns {string}
 */
function withPicture(readme) {
	const [begin, end] = [BEGIN, END].map((marker) => {
		const at = readme.indexOf(marker);
		if (at < 0 || readme.indexOf(marker, at + 1) >= 0)
			throw new Error(`README.md needs the marker « ${marker} » once`);
		return at;
	});
	const image = `<img src="${SOURCE}" alt="${escape(altText())}" width="100%" />`;
	return `${readme.slice(0, begin)}${BEGIN}\n\n${image}\n\n${readme.slice(end)}`;
}

/** The share image of each language as the website's head tags name it. */
function siteImage() {
	// The site names the application by its placeholder (manifest/products.json).
	const app = products.name('app', 'display');
	const images = PICTURES.map(({ language, source, size }) => [
		language,
		{
			path: `/${publicUrl(source)}`,
			...size,
			type: 'image/png',
			alt: shortAltText(language).replaceAll(app, '{@app}')
		}
	]);
	return `${JSON.stringify(Object.fromEntries(images), null, '\t')}\n`;
}

/** The files that show or name the picture, each with the text it must hold. */
function pages() {
	return [
		{ file: README, text: withPicture(fs.readFileSync(README, 'utf8')) },
		{ file: SITE_IMAGE, text: siteImage() }
	];
}

/** Writes the picture's words in every page that shows it. */
function writePages() {
	for (const { file, text } of pages()) fs.writeFileSync(file, text);
}

module.exports = { PICTURE, PICTURES, SOURCE, altText, pages, withPicture, writePages };
