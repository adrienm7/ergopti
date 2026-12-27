// tools/test/test-site-seo-gate.cjs

/**
 * ==============================================================================
 * MODULE: Site SEO Post-Build Gate
 * DESCRIPTION:
 * Builds a small prerendered site whose heads come from the SEO head builder,
 * runs the generate step (share images, sitemaps, robots.txt, llms files,
 * feeds, IndexNow key) and requires the gate to pass on it. Then breaks the
 * site one way at a time and requires the gate to report each rule, so it
 * cannot pass vacuously: missing title, duplicate title, broken link and
 * anchor, orphan page, invalid JSON-LD, invisible FAQ question, skipped
 * heading level, image without alt or dimensions, non-reciprocal hreflang,
 * sitemap or llms.txt out of sync, missing share image, over budget. A legacy
 * redirect and a noindex page must stay out of the sitemap and llms.txt.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

const lib = (name) => import(repoPaths.abs('tools', 'site-seo', 'lib', name));

async function main() {
	const { loadConfig, validateConfig } = await lib('config.js');
	const { headTags } = await lib('head.js');
	const jsonld = await lib('jsonld.js');
	const { generate } = await lib('generate.js');
	const { readSite } = await lib('site-pages.js');
	const { runGate } = await lib('gate.js');

	const config = loadConfig();
	const nav =
		'<nav><a href="/">Home</a> <a href="/layout">Layout</a> <a href="/fr">Français</a> <a href="/glossary#sfb">SFB</a></nav>';
	const page = ({
		path: sitePath,
		lang = 'en',
		title,
		description,
		body,
		translations,
		extraHead = '',
		nodes
	}) =>
		`<!doctype html><html lang="${lang}"><head><meta charset="utf-8">${headTags(config, {
			path: sitePath,
			title,
			description,
			translations,
			modified: '2026-12-01',
			jsonld: nodes ?? [
				jsonld.webPage(config, { path: sitePath, name: title, description, inLanguage: lang })
			]
		})}${extraHead}<link rel="stylesheet" href="/app.css"></head><body>${nav}<main>${body}</main></body></html>`;

	const files = {
		'app.css': 'body{margin:0}',
		'img/logo.png': 'png',
		'index.html': page({
			path: '/',
			title: 'Ergopti — ergonomic keyboard layout',
			description:
				'Ergopti is a free ergonomic keyboard layout for French and English, with a cross-platform app.',
			translations: ['en', 'fr'],
			body: '<h1>Ergopti</h1><p>Intro with <code>code</code>.</p><img src="/img/logo.png" alt="Logo" width="10" height="10"><h2>Why</h2><ul><li>Fast</li><li>Free</li></ul><table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table>',
			nodes: [jsonld.organization(config), jsonld.website(config)]
		}),
		'fr.html': page({
			path: '/fr',
			lang: 'fr',
			title: 'Ergopti — disposition clavier ergonomique',
			description:
				'Ergopti est une disposition de clavier ergonomique gratuite pour le français et l’anglais.',
			translations: ['en', 'fr'],
			body: '<h1>Ergopti</h1><p>Bonjour.</p>'
		}),
		'layout.html': page({
			path: '/layout',
			title: 'The Ergopti layout — Ergopti',
			description:
				'The Ergopti layout puts the most frequent French and English letters on the home row.',
			body: '<h1>Layout</h1><h2>Is it free?</h2><p>Yes, it is free.</p><a href="/old">Old</a>',
			nodes: [jsonld.faqPage([{ question: 'Is it free?', answer: 'Yes, it is free.' }])]
		}),
		'glossary.html': page({
			path: '/glossary',
			title: 'Keyboard layout glossary — Ergopti',
			description:
				'Definitions of the keyboard layout terms used on this site: SFB, roll, dead key, layer.',
			body: '<h1>Glossary</h1><h2 id="sfb">SFB</h2><p>Same-finger bigram.</p>',
			nodes: [
				jsonld.definedTermSet(config, {
					name: 'Glossary',
					path: '/glossary',
					terms: [{ id: 'sfb', name: 'SFB', description: 'Same-finger bigram.' }]
				})
			]
		}),
		'old.html':
			'<!doctype html><html lang="fr"><head><title>Redirection</title><meta name="description" content="Moved"><meta name="robots" content="noindex"><meta http-equiv="refresh" content="0;url=/layout"></head><body><a href="/layout">Layout</a></body></html>',
		'404.html':
			'<!doctype html><html lang="en"><head><title>Not found</title></head><body><h1>Not found</h1></body></html>'
	};
	const releases = [
		{
			tag_name: 'v2.2.1',
			name: 'v2.2.1',
			html_url: 'https://github.com/adrienm7/ergopti/releases/tag/v2.2.1',
			published_at: '2026-12-01T09:00:00Z',
			body: 'Notes'
		}
	];

	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'site-seo-gate-'));
	const makeSite = async (name, mutate = () => {}, options = {}) => {
		const root = path.join(work, name);
		for (const [file, content] of Object.entries(files)) {
			fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
			fs.writeFileSync(path.join(root, file), content);
		}
		if (!options.skipGenerate) await generate(config, root, { releases });
		mutate(root);
		return root;
	};
	const gate = (root, gateConfig = config) => runGate(gateConfig, readSite(gateConfig, root), root);
	const rules = (findings) => findings.map((finding) => `${finding.page} ${finding.rule}`);

	try {
		const good = await makeSite('good');
		assert.deepEqual(rules(gate(good)), [], 'the generated fixture site passes');
		const read = (file) => fs.readFileSync(path.join(good, file), 'utf8');
		const sitemap = read('sitemap.xml');
		assert.ok(
			sitemap.includes('<loc>https://ergopti.fr/layout</loc>') &&
				sitemap.includes('<lastmod>2026-12-01</lastmod>')
		);
		assert.ok(sitemap.includes('hreflang="x-default" href="https://ergopti.fr/"'));
		assert.ok(
			!sitemap.includes('/old') && !sitemap.includes('/404'),
			'redirects and the 404 stay out of the sitemap'
		);
		assert.ok(
			read('sitemap-images.xml').includes('<image:loc>https://ergopti.fr/img/logo.png</image:loc>')
		);
		assert.ok(
			read('sitemap-images.xml').includes('<image:loc>https://ergopti.fr/og/home.png</image:loc>')
		);
		const llms = read('llms.txt');
		assert.ok(llms.startsWith('# Ergopti\n\n> '));
		assert.match(
			llms,
			/## Layout\n\n- \[The Ergopti layout — Ergopti\]\(https:\/\/ergopti\.fr\/layout\): The Ergopti layout puts/
		);
		assert.match(llms, /## Pages in fr\n/);
		assert.ok(!llms.includes('/old'));
		const full = read('llms-full.txt');
		assert.match(
			full,
			/Source: https:\/\/ergopti\.fr\/\n\nTitle: Ergopti — ergonomic keyboard layout\n\n# Ergopti\n\nIntro with `code`\./
		);
		assert.ok(!full.includes('Source: https://ergopti.fr/fr'), 'the full text is in one language');
		assert.match(full, /- Fast\n- Free/);
		assert.match(full, /\| A \| B \|\n\| --- \| --- \|\n\| 1 \| 2 \|/);
		assert.ok(!full.includes('Français'), 'navigation stays out of the reading text');
		const french = read('fr/llms-full.txt');
		const sources = (text) => text.match(/^Source: \S+$/gm);
		assert.ok(sources(french).length > 0, 'the French pages have their own full text');
		assert.ok(
			sources(french).every((line) => /ergopti\.fr\/fr(\/|$)/.test(line)) &&
				!sources(full).some((line) => /ergopti\.fr\/fr(\/|$)/.test(line)),
			'each full text holds the pages of its language alone'
		);
		for (const file of ['llms-full.txt', 'fr/llms-full.txt'])
			assert.ok(llms.includes(`(https://ergopti.fr/${file})`), `llms.txt leads to ${file}`);
		assert.ok(
			fs.readFileSync(path.join(good, 'og/layout.png')).subarray(1, 4).toString() === 'PNG',
			'share images are PNG files'
		);
		assert.equal(read(`${config.indexnow.key}.txt`), `${config.indexnow.key}\n`);
		assert.match(read('changelog.xml'), /<title>v2\.2\.1<\/title>/);
		assert.match(read('robots.txt'), /User-agent: GPTBot\nAllow: \//);
		const written = await generate(config, good, { releases });
		assert.ok(
			written.every((file) => !file.startsWith('og/')),
			'a second run renders no share image again'
		);
		assert.deepEqual(rules(gate(good)), [], 'generation is idempotent');

		const edit = (file, from, to) => (root) => {
			const full = path.join(root, file);
			const text = fs.readFileSync(full, 'utf8');
			assert.ok(text.includes(from), `fixture ${file} contains ${from}`);
			fs.writeFileSync(full, text.replace(from, to));
		};
		const cases = [
			[
				'no title',
				edit('glossary.html', '<title>Keyboard layout glossary — Ergopti</title>', ''),
				'/glossary title'
			],
			[
				'duplicate title',
				edit(
					'glossary.html',
					'<title>Keyboard layout glossary — Ergopti</title>',
					'<title>The Ergopti layout — Ergopti</title>'
				),
				'/layout duplicate-title'
			],
			['broken link', edit('layout.html', 'href="/old"', 'href="/missing"'), '/layout broken-link'],
			[
				'broken anchor',
				edit('index.html', 'href="/glossary#sfb"', 'href="/glossary#roll"'),
				'/ broken-anchor'
			],
			[
				'orphan',
				(root) =>
					['index.html', 'fr.html', 'layout.html', 'glossary.html'].forEach((file) =>
						edit(file, '<a href="/glossary#sfb">SFB</a>', '')(root)
					),
				'/glossary orphan'
			],
			[
				'invalid JSON-LD',
				edit('layout.html', '"acceptedAnswer"', '"acceptedAnswerX"'),
				'/layout jsonld'
			],
			[
				'JSON-LD that is not JSON',
				edit('glossary.html', '{"@context"', '{@context'),
				'/glossary jsonld'
			],
			[
				'invisible FAQ',
				edit('layout.html', '<h2>Is it free?</h2>', '<h2>Price</h2>'),
				'/layout faq-visible'
			],
			[
				'skipped heading',
				edit('layout.html', '<h2>Is it free?</h2>', '<h3>Is it free?</h3>'),
				'/layout outline'
			],
			[
				'two h1',
				edit('layout.html', '<h2>Is it free?</h2>', '<h1>Is it free?</h1>'),
				'/layout outline'
			],
			['no alt', edit('index.html', ' alt="Logo"', ''), '/ image-alt'],
			['no dimensions', edit('index.html', ' width="10" height="10"', ''), '/ image-dimensions'],
			[
				'no canonical',
				edit('layout.html', '<link rel="canonical" href="https://ergopti.fr/layout" />', ''),
				'/layout canonical'
			],
			[
				'wrong og:url',
				edit(
					'layout.html',
					'property="og:url" content="https://ergopti.fr/layout"',
					'property="og:url" content="https://ergopti.fr"'
				),
				'/layout og-url'
			],
			['no hreflang back', edit('fr.html', 'hreflang="en"', 'hreflang="de"'), '/ hreflang'],
			[
				'missing share image',
				(root) => fs.rmSync(path.join(root, 'og/layout.png')),
				'/layout og-image'
			],
			['missing stylesheet', (root) => fs.rmSync(path.join(root, 'app.css')), '/layout asset'],
			[
				'stale sitemap',
				edit(
					'sitemap.xml',
					'<loc>https://ergopti.fr/glossary</loc>',
					'<loc>https://ergopti.fr/glossaire</loc>'
				),
				'/sitemap.xml generated'
			],
			[
				'stale llms.txt',
				edit('llms.txt', 'Keyboard layout glossary', 'Glossary'),
				'/llms.txt generated'
			],
			[
				'no llms-full.txt',
				(root) => fs.rmSync(path.join(root, 'llms-full.txt')),
				'/llms-full.txt generated'
			],
			[
				'no French llms-full.txt',
				(root) => fs.rmSync(path.join(root, 'fr/llms-full.txt')),
				'/fr/llms-full.txt generated'
			],
			['no lang', edit('glossary.html', '<html lang="en">', '<html>'), '/glossary lang']
		];
		for (const [name, mutate, expected] of cases) {
			const root = await makeSite(name.replace(/\W+/g, '-'), mutate);
			const found = rules(gate(root));
			assert.ok(
				found.includes(expected),
				`${name}: expected "${expected}", got ${JSON.stringify(found)}`
			);
		}

		const handler = await makeSite('csp-handler', () => {}, { skipGenerate: true });
		fs.writeFileSync(
			path.join(handler, 'zz.html'),
			'<html lang="en"><head><meta charset="utf-8"></head><body><button onclick="go()">Go</button></body></html>'
		);
		const before = fs.readFileSync(path.join(handler, 'index.html'), 'utf8');
		await assert.rejects(
			generate(config, handler, { csp: true }),
			/zz\.html: .*inline event handler/
		);
		assert.equal(
			fs.readFileSync(path.join(handler, 'index.html'), 'utf8'),
			before,
			'a refused CSP run writes no page'
		);
		const protectedSite = await makeSite('csp', () => {}, { skipGenerate: true });
		await generate(config, protectedSite, { csp: true, releases });
		assert.match(
			fs.readFileSync(path.join(protectedSite, 'index.html'), 'utf8'),
			/<meta charset="utf-8"><meta http-equiv="Content-Security-Policy"/
		);
		assert.deepEqual(rules(gate(protectedSite)), [], 'a site with its CSP still passes');

		const ungenerated = await makeSite('ungenerated', () => {}, { skipGenerate: true });
		assert.ok(
			rules(gate(ungenerated)).includes('/robots.txt generated'),
			'an ungenerated build fails'
		);

		// Each file a published build must have, taken away one at a time.
		const [card] = fs.readdirSync(path.join(good, 'og'));
		for (const file of ['sitemap.xml', 'robots.txt', 'llms.txt', 'llms-full.txt', `og/${card}`]) {
			const kept = fs.readFileSync(path.join(good, file));
			fs.rmSync(path.join(good, file));
			assert.ok(gate(good).length > 0, `a build without ${file} fails`);
			fs.writeFileSync(path.join(good, file), kept);
		}
		assert.deepEqual(rules(gate(good)), [], 'the build passes again with its files');

		const { copyProblems } = require(repoPaths.abs('tools.build', 'build-site-seo.cjs'));
		const copy = (files, indexable) =>
			copyProblems(config, { files: new Set(files), pages: [{ path: '/a', indexable }] });
		assert.deepEqual(copy(['a.html', 'img/og.png', 'a/robots.html'], false), []);
		for (const file of ['sitemap.xml', 'robots.txt', 'fr/llms-full.txt', `og/${card}`])
			assert.equal(copy([file], false).length, 1, `a copy with ${file} is refused`);
		assert.deepEqual(copy([], true), ['/a does not say noindex']);

		const tight = validateConfig({
			...JSON.parse(JSON.stringify(config)),
			gate: { ...config.gate, budget: { ...config.gate.budget, max_requests: 1 } }
		});
		assert.ok(
			rules(gate(good, tight)).includes('/ budget-requests'),
			'the request budget is enforced'
		);

		const sub = path.join(work, 'sub');
		fs.mkdirSync(sub);
		fs.writeFileSync(
			path.join(sub, 'index.html'),
			'<html lang="en"><head></head><body><a href="/dev/b">b</a><a href="/elsewhere">x</a></body></html>'
		);
		fs.writeFileSync(path.join(sub, 'b.html'), '<html lang="en"><head></head><body></body></html>');
		const subSite = readSite(config, sub, { base: '/dev' });
		const { resolveLink } = await lib('site-pages.js');
		assert.deepEqual(resolveLink(subSite.pages[0], '/dev/b', config), { path: '/b', fragment: '' });
		assert.equal(
			resolveLink(subSite.pages[0], '/elsewhere', config),
			null,
			'a link outside the base is not this build'
		);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
	console.log('site-seo gate: OK');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
