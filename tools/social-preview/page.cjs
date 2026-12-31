// tools/social-preview/page.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Page
 * DESCRIPTION:
 * Builds the page the social preview picture is taken of, from content.cjs,
 * board.cjs and preview.css. misfits.js measures whether everything on it fits.
 *
 * FEATURES & RATIONALE:
 * 1. One self-contained document: the style, the logo and the fonts are inside,
 *    so the render reads no network and no font of the machine it runs on.
 * 2. Its text is its version: render.cjs writes sourceDigest() into the
 *    picture, and the gate sees a picture older than its source without a
 *    browser.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const paths = require('#paths');
const content = require('./content.cjs');
const { PICTURE: SIZE, boardMarkup, keyLabels } = require('./board.cjs');
const icons = require('./icons.cjs');
const { DEFAULT_LANGUAGE, contentIn } = require('./languages.cjs');
const { escape, rem } = require('./markup.cjs');
const { comparisonMarkup, keyboardMarkup } = require('./small_boards.cjs');

const STYLE = path.join(__dirname, 'preview.css');
const LOGO = paths.abs('site.assets', 'img', 'logo', 'logo_simple.svg');
const FONTS = {
	normal: require.resolve('inter-ui/variable/InterVariable.woff2'),
	italic: require.resolve('inter-ui/variable/InterVariable-Italic.woff2')
};

const em = (pixels) => rem(pixels).replace('rem', 'em');
const dataUrl = (type, file) => `data:${type};base64,${fs.readFileSync(file).toString('base64')}`;

function icon(name, kind) {
	if (!icons[name]) throw new Error(`social preview: no icon is named « ${name} »`);
	return `<svg${kind ? ` class="${kind}"` : ''} viewBox="0 0 24 24">${icons[name]}</svg>`;
}

/** Words whose « & » wears the hue of their card. */
const hued = (words) => escape(words).replaceAll('&amp;', '<em>&amp;</em>');

const span = (name, words) => `<span class="${name}">${escape(words)}</span>`;

/** Letters typed one by one, some of them wrong; then what closes them. */
const typedKeys = (letters, wrong = [], end = '') =>
	`<span class="typed">${[...letters].map((letter, index) => `<b${wrong.includes(index) ? ' class="wrong"' : ''}>${escape(letter)}</b>`).join('')}${end}</span>`;

/** The three things the app does while one types. */
function typingMarkup({ hotstring, correction, prediction }) {
	const becomes = (words) => `${icon('arrow')}<span>${escape(words)}</span>`;
	const at = correction.typed.indexOf(correction.wrong);
	const wrong = [...correction.wrong].map((_, index) => at + index);
	const lines = [
		`${typedKeys(hotstring.typed, [], '<b class="star">★</b>')}${becomes(hotstring.replaced)}`,
		`${typedKeys(correction.typed, wrong)}${becomes(correction.corrected)}${icon('check', 'right')}`
	];
	const offered = `<span>${escape(prediction.typed)}</span><i class="caret"></i>${span('ghost', prediction.offered)}<span class="by">${icon('sparkle')}<span>${escape(prediction.by)}</span></span>`;
	const accept = `<span class="accept"><kbd>${escape(prediction.key)}</kbd><span>${escape(prediction.does)}</span></span>`;
	return `<div class="demo typing">${lines.map((line) => `<p>${line}</p>`).join('')}<p class="prediction">${offered}${accept}</p></div>`;
}

/** How each kind of card example is drawn. */
const DEMOS = {
	keyboard: (demo, label) => keyboardMarkup(label),
	typing: typingMarkup,
	heatMaps: comparisonMarkup
};

/** A rising curve under its words, with no figure. */
const curve = (words) =>
	`<div class="curve"><span>${escape(words)}</span><svg viewBox="0 0 96 34"><path class="area" d="M0 30C14 29 20 24 32 23S50 19 60 13 80 9 96 3V34H0z"/><path d="M0 30C14 29 20 24 32 23S50 19 60 13 80 9 96 3"/><circle cx="96" cy="3" r="4.5"/></svg></div>`;

/** One titled column of features. */
function group({ title: heading, features }) {
	const lines = features.map(
		([name, words]) => `<li>${icon(name)}<span>${hued(words)}</span></li>`
	);
	return `<section class="group"><h3>${escape(heading)}</h3><ul>${lines.join('')}</ul></section>`;
}

function card(entry, label) {
	return `<section class="card ${entry.look}" style="--hue:${entry.hue};--light:${entry.light}">${entry.curve ? curve(entry.curve) : ''}<h2 class="name">${icon(entry.icon)}<span>${escape(entry.name)}</span></h2><p class="promise">${hued(entry.promise)}</p>${DEMOS[entry.demo.kind](entry.demo, label)}<div class="groups">${entry.groups.map(group).join('')}</div></section>`;
}

/** The title over its glows, which are the same words, blurred, and the dot's own. */
function title({ start, magic, end }) {
	const words = `${escape(start)}<span class="magic">${escape(magic)}</span><span class="dot">${escape(end)}</span>`;
	const glows = ['far', 'near', 'magic', 'dot-far', 'dot-near'].map(
		(name) => `<div class="glow glow-${name}" aria-hidden="true">${words}</div>`
	);
	return `<div class="title">${glows.join('')}<h1>${words}</h1></div>`;
}

const sparkles = (places) =>
	places
		.map(
			([left, top, size, color]) =>
				`<svg class="sparkle" viewBox="0 0 24 24" style="left:${em(left)};top:${em(top)};width:${em(size)};height:${em(size)};color:${color}">${icons.star}</svg>`
		)
		.join('');

function footer({ promise, systems, address }) {
	const parts = [
		`<b>${escape(promise)}</b>`,
		...systems.map(escape),
		`<b class="address">${escape(address)}</b>`
	];
	return `<p class="footer">${parts.map((part) => `<span>${part}</span>`).join('<i></i>')}</p>`;
}

/** The font faces and the variables the style reads. */
function variables() {
	const faces = Object.entries(FONTS).map(
		([style, file]) =>
			`@font-face{font-family:'Inter Variable';font-style:${style};font-weight:100 900;src:url(${dataUrl('font/woff2', file)}) format('woff2')}`
	);
	const colors = Object.entries(content.COLORS).map(([name, value]) => `--${name}:${value}`);
	const gradients = Object.entries(content.GRADIENTS).map(
		([name, stops]) =>
			`--${name}:linear-gradient(90deg,${stops.map(([color, at]) => `${color} ${at}%`).join(',')})`
	);
	return `${faces.join('')}:root{${[...colors, ...gradients].join(';')}}`;
}

/**
 * The whole page.
 * @param {string} [language] The language of its words.
 * @returns {Promise<string>} An HTML document that needs nothing else.
 */
async function pageHtml(language = DEFAULT_LANGUAGE) {
	const { TITLE, SPARKLES, CARDS, FOOTER, style } = contentIn(language);
	const label = await keyLabels();
	const cards = CARDS.map((entry) => card(entry, label)).join('');
	const logo = `<img class="logo" src="${dataUrl('image/svg+xml', LOGO)}" alt="">`;
	return `<!doctype html><html lang="${language}"><head><meta charset="utf-8"><title>${escape(content.BRAND)}</title><style>${variables()}
${fs.readFileSync(STYLE, 'utf8')}${style}</style></head><body><main class="preview"><div class="stage">${boardMarkup(label)}</div><div class="veil"></div><div class="stage"><div class="text">${logo}${title(TITLE)}<div class="cards">${cards}</div></div>${sparkles(SPARKLES)}${footer(FOOTER)}</div></main></body></html>`;
}

/** The version of a page, written in its picture. */
const sourceDigest = (html) => crypto.createHash('sha256').update(html).digest('hex');

module.exports = { SIZE, pageHtml, sourceDigest };
