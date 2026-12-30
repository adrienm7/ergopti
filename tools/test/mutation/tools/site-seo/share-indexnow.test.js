// tools/test/mutation/tools/site-seo/share-indexnow.test.js

/**
 * ==============================================================================
 * MODULE: Share Images and IndexNow Mutation Suite
 * DESCRIPTION:
 * Pins the text wrapping on both sides of each limit, the card SVG, which cards
 * a build misses, the URLs a deploy submits and the request made (with a fake
 * fetch: nothing leaves the machine).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import sharp from 'sharp';

import { changedUrls, indexNowPayload, submitIndexNow } from '../../../../site-seo/lib/indexnow.js';
import {
	missingShareCards,
	renderShareCard,
	shareCardSvg,
	wrapText
} from '../../../../site-seo/lib/share-image.js';
import { config, rawConfig } from './lib/fixtures.js';

const C = rawConfig();

test('wrapText fills lines up to the limit, inclusive', () => {
	assert.deepEqual(wrapText('  ab  \n cd ', 5, 3), ['ab cd']);
	assert.deepEqual(wrapText('ab cd', 4, 3), ['ab', 'cd']);
	assert.deepEqual(wrapText('ab cd ef gh', 5, 2), ['ab cd', 'ef gh']);
	assert.deepEqual(wrapText('', 5, 3), []);
	assert.deepEqual(wrapText(' ab ', 5, 3), ['ab']);
});

test('wrapText cuts a long word and marks what it left out', () => {
	assert.deepEqual(wrapText('abcdef', 5, 3), ['abcd…']);
	assert.deepEqual(wrapText('abcde', 5, 3), ['abcde']);
	assert.deepEqual(wrapText('abcdef gh', 5, 3), ['abcd…', 'gh']);
	assert.deepEqual(wrapText('aa bb cc', 2, 2), ['aa', 'b…']);
	assert.deepEqual(wrapText('a b cc', 1, 2), ['a', '…']);
	assert.deepEqual(wrapText('aaaa bb cc dddd', 5, 2), ['aaaa', 'bb c…']);
	assert.deepEqual(wrapText('aaaa bbbb cc', 5, 2), ['aaaa', 'bbbb…']);
	assert.deepEqual(wrapText('aaaa bbbbb cc', 5, 2), ['aaaa', 'bbbb…']);
	assert.deepEqual(wrapText('aa bbbbbbbb cc', 5, 2), ['aa', 'bbbb…']);
});

test('the card SVG is exactly this', () => {
	const font = "'Noto Sans', 'DejaVu Sans', 'Liberation Sans', Arial, sans-serif";
	const svg = shareCardSvg(
		config((c) => (c.site_name = 'A&')),
		{
			title: 'First title words that run over thirty characters <here>',
			description: `${'d'.repeat(60)} ${'e'.repeat(60)} <`,
			label: 'seo.test&'
		}
	);
	const text = (y, attributes, content) =>
		`<text x="80" y="${y}" font-family="${font}" ${attributes}>${content}</text>`;
	const title = 'font-size="56" font-weight="800" fill="#000003"';
	const description = 'font-size="30" fill="#000003" fill-opacity="0.78"';
	assert.equal(
		svg,
		[
			'<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="630" viewBox="0 0 1200 630">',
			'<rect width="1200" height="630" fill="#000001"/>',
			'<rect x="0" y="0" width="16" height="630" fill="#000002"/>',
			text(110, 'font-size="34" font-weight="700" fill="#000002"', 'A&amp;'),
			text(200, title, 'First title words that run'),
			text(276, title, 'over thirty characters'),
			text(352, title, '&lt;here&gt;'),
			text(458, description, 'd'.repeat(60)),
			text(500, description, `${'e'.repeat(60)} &lt;`),
			text(570, 'font-size="28" fill="#000003" fill-opacity="0.6"', 'seo.test&amp;'),
			'</svg>'
		].join('\n')
	);
});

test('the card wraps at 26 and 62 characters, three lines of title at most', () => {
	const lines = (title, description) =>
		shareCardSvg(C, { title, description, label: 'l' })
			.split('\n')
			.slice(4, -2)
			.map((line) => />(.*)</.exec(line)[1]);
	const t26 = `${'a'.repeat(24)} b`;
	const d62 = `${'c'.repeat(60)} d`;
	assert.deepEqual(lines(t26, d62), [t26, d62]);
	assert.deepEqual(lines(`${t26}b`, `${d62}d`), ['a'.repeat(24), 'bb', 'c'.repeat(60), 'dd']);
	const long = (size, count) => Array.from({ length: count }, () => 'w'.repeat(size)).join(' ');
	const full = lines(long(26, 4), long(62, 4)).map(({ length }) => length);
	assert.deepEqual(full, [26, 26, 26, 62, 62], 'three lines of title leave two');
	assert.equal(lines(long(26, 2), long(62, 4)).length, 5);
	assert.equal(lines(long(26, 1), long(62, 4)).length, 4, 'a description has three at most');
});

test('the picture has sixteen flat colors', async () => {
	const card = { title: 'Title', description: 'Text', label: 'seo.test' };
	const bright = config((c) =>
		Object.assign(c.share_image, {
			background: '#123456',
			accent: '#ff8800',
			foreground: '#ffffff'
		})
	);
	const svg = Buffer.from(shareCardSvg(bright, card));
	const flat = await sharp(svg).png({ colours: 16, dither: 0, compressionLevel: 9 }).toBuffer();
	assert.deepEqual(await renderShareCard(bright, card), flat);
	const dithered = await sharp(svg).png({ colours: 16, compressionLevel: 9 }).toBuffer();
	assert.notDeepEqual(flat, dithered, 'the picture would show it');
});

/** A page with a share image. */
const page = (path, image, more = {}) => ({
	path,
	title: null,
	description: null,
	og: { image, title: null, description: null, ...more.og },
	...more.page
});
const og = (name) => `https://seo.test/og/${name}`;

test('missing cards: one per absent image under the share directory', () => {
	const pages = [
		page('/', og('home.png'), { og: { title: 'Home | Acme', description: 'od' } }),
		page('/a', og('a-1.png'), { og: { title: 'A — Acme' }, page: { description: 'meta' } }),
		page('/b', og('a-1.png'), { og: { title: 'B' } }),
		page('/c', og('have.png')),
		page('/d', 'https://cdn.test/og/d.png'),
		page('/e', null),
		page('/f', 'https://seo.test/img/f.png'),
		page('/g', og('g.png'), { page: { title: 'G – Acme' } }),
		page('/h', og('h.png'), { og: { title: 'H - Acme' } }),
		page('/i', og('i.png'), { og: { title: 'Acme - I' } })
	];
	assert.deepEqual(missingShareCards(C, pages, new Set(['og/have.png'])), [
		{ file: 'og/home.png', title: 'Home', description: 'od', label: 'seo.test' },
		{ file: 'og/a-1.png', title: 'A', description: 'meta', label: 'seo.test/a' },
		{ file: 'og/g.png', title: 'G', description: '', label: 'seo.test/g' },
		{ file: 'og/h.png', title: 'H', description: '', label: 'seo.test/h' },
		{ file: 'og/i.png', title: 'Acme - I', description: '', label: 'seo.test/i' }
	]);
	assert.equal(
		missingShareCards(C, [page('/', og('x.png'), { og: { title: 'X|Acme' } })], new Set())[0].title,
		'X'
	);
});

test('missing cards: a bad name or no title is refused', () => {
	for (const name of ['A.png', 'a/b.png', 'a.jpg', 'a.png?x', '.png'])
		assert.throws(
			() => missingShareCards(C, [page('/p', og(name), { og: { title: 't' } })], new Set()),
			{ message: `site-seo share image: invalid name ${og(name)}` },
			name
		);
	for (const more of [{}, { og: { title: ' | Acme' } }])
		assert.throws(() => missingShareCards(C, [page('/p', og('a.png'), more)], new Set()), {
			message: 'site-seo share image: /p has no title for its card'
		});
});

test('renderShareCard makes a PNG of the configured size', async () => {
	const small = config((c) => {
		c.share_image.width = 120;
		c.share_image.height = 70;
	});
	const png = await renderShareCard(small, { title: 't', description: 'd', label: 'l' });
	assert.equal(png.subarray(1, 4).toString(), 'PNG');
	assert.equal(png.readUInt32BE(16), 120);
	assert.equal(png.readUInt32BE(20), 70);
});

/** A sitemap of [loc, lastmod] entries. */
const sitemap = (...entries) =>
	entries
		.map(([loc, date]) => `<url><loc>${loc}</loc>${date ? `<lastmod>${date}</lastmod>` : ''}</url>`)
		.join('');

test('changed URLs are the new ones and the redated ones, sorted', () => {
	const before = sitemap(['same', '1'], ['redated', '1'], ['bare'], ['gone', '1'], ['lost', '1']);
	const after = sitemap(['same', '1'], ['redated', '2'], ['bare'], ['z-new'], ['lost'], ['a-new']);
	assert.deepEqual(changedUrls(before, after), ['a-new', 'lost', 'redated', 'z-new']);
	assert.deepEqual(changedUrls(null, sitemap(['b'], ['a'])), ['a', 'b']);
});

const URLS = ['https://seo.test/a', 'https://seo.test/b', 'https://seo.test/c'];
const BODY = {
	host: 'seo.test',
	key: 'abcdefgh12345678',
	keyLocation: 'https://seo.test/abcdefgh12345678.txt',
	urlList: URLS
};

test('the payload, its host check and its limit', () => {
	assert.deepEqual(indexNowPayload(C, URLS), BODY);
	assert.throws(() => indexNowPayload(C, ['https://seo.test/a', 'https://o.test/b']), {
		message: 'site-seo IndexNow: https://o.test/b is not on seo.test'
	});
	assert.throws(() => indexNowPayload(C, [...URLS, URLS[0]]), {
		message: 'site-seo IndexNow: 4 URLs is over indexnow.max_urls (3)'
	});
});

test('submission posts the payload and accepts only 200 and 202', async () => {
	const calls = [];
	const answering = (status) => ({
		fetchImpl: async (...args) => {
			calls.push(args);
			return { status };
		}
	});
	assert.equal(await submitIndexNow(C, [], answering(500)), 200);
	assert.equal(calls.length, 0);
	assert.equal(await submitIndexNow(C, URLS, answering(202)), 202);
	assert.equal(await submitIndexNow(C, URLS, answering(200)), 200);
	assert.deepEqual(calls[0], [
		'https://index.test/now',
		{
			method: 'POST',
			headers: { 'content-type': 'application/json; charset=utf-8' },
			body: JSON.stringify(BODY)
		}
	]);
	for (const status of [201, 204, 403])
		await assert.rejects(submitIndexNow(C, URLS, answering(status)), {
			message: `site-seo IndexNow: https://index.test/now answered ${status}`
		});
});

test('without options the global fetch is used', async (t) => {
	const fake = t.mock.method(globalThis, 'fetch', async () => ({ status: 200 }));
	assert.equal(await submitIndexNow(C, URLS), 200);
	assert.equal(fake.mock.callCount(), 1);
});

test('a share card is written at the strongest PNG compression', async () => {
	const { default: sharp } = await import('sharp');
	const card = { title: 't', description: 'd', label: 'l' };
	const svg = Buffer.from(shareCardSvg(C, card));
	const smallest = await sharp(svg)
		.png({ palette: true, colours: 16, dither: 0, compressionLevel: 9 })
		.toBuffer();
	assert.ok((await renderShareCard(C, card)).equals(smallest));
});
