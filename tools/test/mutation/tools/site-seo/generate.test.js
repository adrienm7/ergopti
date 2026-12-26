// tools/test/mutation/tools/site-seo/generate.test.js

/**
 * ==============================================================================
 * MODULE: Post-Build SEO Generation Mutation Suite
 * DESCRIPTION:
 * Pins the files the generate step writes, their order, its log, the CSP pass
 * (all pages or none), the rendered share images and the base path.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { generate } from '../../../../site-seo/lib/generate.js';
import { listFiles } from '../../../../site-seo/lib/site-pages.js';
import { config, folder } from './lib/fixtures.js';

const C = config();
const read = (root, file) => fs.readFileSync(path.join(root, file), 'utf8');
const page = (p, more = '') =>
	`<html lang="en"><head><meta charset="utf-8"><title>T ${p}</title>${more}</head><body><p>x</p></body></html>`;
const RELEASES = [{ tag_name: 'v1', html_url: 'https://f.test/1', published_at: '2026-01-01' }];
const BASE_FILES = [
	'sitemap.xml',
	'sitemap-images.xml',
	'robots.txt',
	'llms.txt',
	'llms-full.txt',
	'abcdefgh12345678.txt'
];

test('generate writes exactly its files and says so', async (t) => {
	const root = folder(t, {
		'index.html': page('/'),
		'fr/index.html': page('/fr/'),
		'404.html': page('x')
	});
	const lines = [];
	const written = await generate(C, root, { log: (line) => lines.push(line) });
	const files = [...BASE_FILES];
	files.splice(5, 0, 'fr/llms-full.txt');
	assert.deepEqual(written, files);
	assert.deepEqual(lines, ['site-seo: 2 indexable of 3 pages; 7 files written']);
	assert.equal(read(root, 'abcdefgh12345678.txt'), 'abcdefgh12345678\n');
	assert.match(read(root, 'sitemap.xml'), /<loc>https:\/\/seo\.test\/fr\/<\/loc>/);
	assert.match(read(root, 'sitemap-images.xml'), /<urlset/);
	assert.match(read(root, 'robots.txt'), /^# robots\.txt/);
	assert.match(read(root, 'llms.txt'), /^# Acme/);
	assert.equal(read(root, 'index.html'), page('/'));
	// Defaults: no options at all
	assert.equal((await generate(C, root)).length, 7);
});

test('releases add the two feeds', async (t) => {
	const root = folder(t, { 'index.html': page('/') });
	const written = await generate(C, root, { releases: RELEASES });
	assert.deepEqual(written, [...BASE_FILES, 'changelog.xml', 'changelog.atom']);
	assert.match(read(root, 'changelog.xml'), /<rss /);
	assert.match(read(root, 'changelog.atom'), /<feed /);
});

test('share images are rendered first and then seen by the other files', async (t) => {
	const made = config((c) => {
		c.share_image.width = 60;
		c.share_image.height = 30;
	});
	const image = '<meta property="og:image" content="https://seo.test/og/home.png">';
	const root = folder(t, { 'index.html': page('/', image) });
	const lines = [];
	const written = await generate(made, root, { log: (line) => lines.push(line) });
	assert.equal(written[0], 'og/home.png');
	assert.equal(fs.readFileSync(path.join(root, 'og/home.png')).subarray(1, 4).toString(), 'PNG');
	assert.equal(lines[0], 'site-seo: 1 share images rendered');
	assert.equal(lines.length, 2);
});

test('csp protects every site page, or none', async (t) => {
	const view = '<p onclick="x()">app view</p>';
	const root = folder(t, { 'index.html': page('/'), 'views/a.html': view });
	const lines = [];
	const written = await generate(C, root, { csp: true, log: (line) => lines.push(line) });
	assert.equal(written[0], 'index.html');
	assert.equal(lines[0], 'site-seo: CSP added to 1 pages');
	assert.match(read(root, 'index.html'), /Content-Security-Policy/);
	assert.equal(read(root, 'views/a.html'), view);
	const refused = folder(t, { 'a.html': page('/a'), 'b.html': view });
	await assert.rejects(generate(C, refused, { csp: true }), {
		message: 'b.html: site-seo CSP: <p> has an inline event handler, which the policy would block'
	});
	assert.equal(read(refused, 'a.html'), page('/a'));
	assert.deepEqual(listFiles(refused), ['a.html', 'b.html']);
});

test('the base path reaches the page reader', async (t) => {
	const root = folder(t, { 'index.html': page('/', '') });
	fs.writeFileSync(
		path.join(root, 'index.html'),
		'<head><title>t</title></head><body><img src="/dev/i.png"></body>'
	);
	await generate(C, root, { base: '/dev' });
	assert.match(read(root, 'sitemap-images.xml'), /<image:loc>https:\/\/seo\.test\/dev\/i\.png</);
});

test('a base path decides which images belong to the build, also after the share images', async (t) => {
	const made = config((c) => {
		c.share_image.width = 60;
		c.share_image.height = 30;
	});
	const share = '<meta property="og:image" content="https://seo.test/og/home.png">';
	const images = '<p><img src="in.png" alt="i"><img src="/out.png" alt="o"></p>';
	const files = { 'index.html': page('/', share).replace('<p>x</p>', images) };
	const listed = async (options) => {
		const root = folder(t, files);
		await generate(made, root, options);
		const text = read(root, 'sitemap-images.xml');
		return [...text.matchAll(/<image:loc>([^<]*)<\/image:loc>/g)].map((match) => match[1]);
	};
	const inside = ['https://seo.test/og/home.png', 'https://seo.test/in.png'];
	assert.deepEqual(await listed(), [...inside, 'https://seo.test/out.png']);
	assert.deepEqual(await listed({ base: '/dev' }), [
		'https://seo.test/og/home.png',
		'https://seo.test/dev/in.png'
	]);
});

test('the base path reaches the image list of a build that needs no share image', async (t) => {
	const root = folder(t, {
		'index.html': page('/').replace('<p>x</p>', '<p><img src="in.png" alt="i"></p>')
	});
	const written = await generate(C, root, { base: '/dev' });
	assert.deepEqual(written, BASE_FILES);
	assert.match(read(root, 'sitemap-images.xml'), /<image:loc>https:\/\/seo\.test\/dev\/in\.png</);
});
