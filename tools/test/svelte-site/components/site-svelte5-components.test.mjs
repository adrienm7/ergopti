// tools/test/svelte-site/components/site-svelte5-components.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Small Components Mutation Tests
 * DESCRIPTION:
 * The beta warning, the keycap sequence, the dated legal article and the folded
 * problems, rendered on the server; the section tabs rendered and, in Chromium,
 * scrolled to the current one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { elements, openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const SUBNAV = 'lib/components/SubNav.svelte';

/** A translator that shows the key it was asked for. */
const translator = (locale) => ({
	'lib/i18n/page.js': { pageTranslator: () => ({ t: (key) => `[${key}]`, locale }) }
});

/** The beta warning and the keycap sequence. */
async function warnsAndSpells(plain) {
	for (const [props, words] of [
		[{}, 'Le code suivant est encore'],
		[{ tool: 'Python' }, 'Le code Python suivant est encore']
	]) {
		const { html } = await plain.render('lib/components/BetaWarning.svelte', props);
		assert.ok(elements(html, 'p')[0].text.includes(words), words);
	}

	const keys = await plain.render('lib/components/site/Keys.svelte', { keys: ['a', 'b', 'a'] });
	assert.deepEqual(
		elements(keys.html, 'kbd').map(({ text }) => text),
		['aba', 'a', 'b', 'a']
	);
}

/** The legal article and the folded problems. */
async function datesTheArticle() {
	// 23:30 UTC on 31 March is already 1 April in Paris.
	for (const [locale, updated, day] of [
		['en-GB', '2026-03-31T23:30:00Z', '1 April 2026'],
		['fr-FR', '2026-01-15', '15 janvier 2026'],
		['en-GB', null, null]
	]) {
		const site = openSite({ stubs: translator(locale) });
		const { html } = await site.render('lib/components/site/Legal.svelte', {
			title: 'Title',
			html: '<b>body</b>',
			updated
		});
		assert.equal(elements(html, 'h1')[0].text, 'Title');
		assert.equal(elements(html, 'section')[0].inner.replace(/<!--.*?-->/g, ''), '<b>body</b>');
		if (day === null) {
			assert.equal(elements(html, 'p').length, 0);
			continue;
		}
		assert.equal(elements(html, 'p')[0].text, `[legal.updated] ${day}`);
		assert.equal(elements(html, 'time')[0].attributes.datetime, updated);
	}

	const problems = await openSite({ stubs: translator('en') }).render(
		'lib/components/site/Problems.svelte',
		{ ids: ['one', 'two'], commands: { two: 'run it' } }
	);
	assert.deepEqual(
		elements(problems.html, 'li').map(({ inner }) => ({
			question: elements(inner, 'h3')[0].text,
			answer: elements(inner, 'p')[0].text,
			commands: elements(inner, 'code').map(({ text }) => text)
		})),
		[
			{
				question: '[download.problems.items.one.question]',
				answer: '[download.problems.items.one.answer]',
				commands: []
			},
			{
				question: '[download.problems.items.two.question]',
				answer: '[download.problems.items.two.answer]',
				commands: ['run it']
			}
		]
	);
}

/** The section tabs on the server. */
async function rendersTheTabs(plain) {
	const items = [
		{ href: '/a', label: 'Alpha', current: false },
		{ href: '/b', label: 'Beta', current: true, icon: 'M1 2h3' }
	];
	const nav = await plain.render(SUBNAV, { label: 'Parts', items });
	assert.equal(elements(nav.html, 'nav')[0].attributes['aria-label'], 'Parts');
	assert.equal(elements(nav.html, 'nav')[0].attributes.class, 'subnav');
	assert.deepEqual(
		elements(nav.html, 'a').map(({ attributes, text }) => [
			attributes.href,
			attributes['aria-current'],
			text
		]),
		[
			['/a', undefined, 'Alpha'],
			['/b', 'page', 'Beta']
		]
	);
	assert.deepEqual(
		elements(nav.html, 'path').map(({ attributes }) => attributes.d),
		['M1 2h3']
	);
	const compact = await plain.render(SUBNAV, { label: 'Parts', items, compact: true });
	assert.deepEqual(elements(compact.html, 'nav')[0].attributes.class.split(/\s+/), [
		'subnav',
		'compact'
	]);
}

/** The section tabs in Chromium. */
async function centresTheCurrentTab() {
	// Narrow screen: the tabs scroll sideways and the current one is centred.
	const many = (current) =>
		Array.from({ length: 12 }, (unused, index) => ({
			href: `/${index}`,
			label: `Tab number ${index}`,
			current: index === current
		}));
	const view = await openSite().mount(
		SUBNAV,
		{ label: 'Parts', items: many(5) },
		{ browser: { viewport: { width: 400, height: 600 } } }
	);
	const measure = () =>
		view.page.evaluate(() => {
			const list = document.querySelector('ul');
			const current = list.querySelector('[aria-current="page"]');
			return {
				left: list.scrollLeft,
				expected: current && current.offsetLeft - (list.clientWidth - current.offsetWidth) / 2,
				room: list.scrollWidth - list.clientWidth
			};
		});
	for (const current of [5, 6]) {
		await view.update({ items: many(current) });
		const seen = await measure();
		assert.ok(seen.expected > 20 && seen.expected < seen.room - 20, JSON.stringify(seen));
		assert.ok(Math.abs(seen.left - seen.expected) <= 1, JSON.stringify(seen));
	}
	// No current tab: the scroll stays where it was.
	const before = (await measure()).left;
	await view.update({ items: many(-1) });
	assert.equal((await measure()).left, before);

	// A list that does not overflow is never written to, even with a current tab.
	await view.page.evaluate(() => {
		window.writes = [];
		Object.defineProperty(document.querySelector('ul'), 'scrollLeft', {
			set: (value) => window.writes.push(value),
			get: () => 0
		});
	});
	await view.update({ items: [{ href: '/x', label: 'x', current: true }] });
	assert.deepEqual(
		await view.page.evaluate(() => {
			const list = document.querySelector('ul');
			return [list.scrollWidth - list.clientWidth, window.writes];
		}),
		[0, []]
	);
}

await run('site small components', async () => {
	const plain = openSite();
	await warnsAndSpells(plain);
	await datesTheArticle();
	await rendersTheTabs(plain);
	await centresTheCurrentTab();
});
