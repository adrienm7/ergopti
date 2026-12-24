// tools/test/svelte-site/components/site-svelte7-components.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Shared Page Components Mutation Tests
 * DESCRIPTION:
 * Renders the figure cards, the finger loads, the row of ideas and the reading
 * settings with a translator that writes its keys, so every key, value and
 * condition of their markup is read back.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import {
	componentStub,
	elements,
	openSite,
	run
} from '../../../mutation/modules/svelte-site/index.mjs';
import siteNames from '../support/site-names.cjs';

const { FORMER_FOLDER } = siteNames;

const SITE_DIR = 'lib/components/site';

/** A translator that writes what it is asked, in a given language. */
const translatorFor = (language) => () => ({
	language,
	t: (key, values) => (values ? `${key} ${JSON.stringify(values)}` : key),
	number: (value, options) => `${value}:${JSON.stringify(options)}`,
	link: (route) => ({ href: `/to${route}`, hreflang: 'en' })
});

/** A site whose pages are written by that translator. */
const siteIn = (language, page, stubs = {}) =>
	openSite({
		page,
		stubs: { 'lib/i18n/page.js': { pageTranslator: translatorFor(language) }, ...stubs }
	});

/** The text of each element of a name. */
const texts = (html, name) => elements(html, name).map((element) => element.text);

/** Figure cards: one per item, the note only where there is one. */
async function figures() {
	const { html } = await openSite().render(`${SITE_DIR}/Figures.svelte`, {
		items: [
			{ value: '12', text: 'models', note: 'measured' },
			{ value: '3', text: 'makers' },
			{ value: '4', text: 'sizes', note: '' }
		]
	});
	assert.equal(elements(html, 'ul')[0].attributes.class, 'figures');
	assert.deepEqual(texts(html, 'li'), ['12 models measured', '3 makers', '4 sizes']);
	assert.deepEqual(texts(html, 'strong'), ['12', '3', '4']);
	assert.deepEqual(texts(html, 'small'), ['measured']);
}

/** Finger loads: hands, fingers, one bar per layout scaled to the largest share. */
async function fingerLoads() {
	const site = siteIn('en', undefined, { [`${SITE_DIR}/Bar.svelte`]: componentStub('bar') });
	const { html } = await site.render(`${SITE_DIR}/FingerLoads.svelte`, {
		names: ['Ergopti', 'AZERTY'],
		most: 20,
		hands: [
			{
				hand: 'left',
				fingers: [
					{ finger: 'index', shares: [10, 20] },
					{ finger: 'middle', shares: [5, 0] }
				]
			},
			{ hand: 'right', fingers: [{ finger: 'ring', shares: [15, 8] }] }
		]
	});
	const percent = (ratio) =>
		`${ratio}:{"style":"percent","minimumFractionDigits":1,"maximumFractionDigits":1}`;
	const bars = elements(html, 'site-stub').map((bar) => JSON.parse(bar.attributes['data-props']));
	assert.deepEqual(bars, [
		{ name: 'Ergopti', share: 50, value: percent(0.1) },
		{ name: 'AZERTY', share: 100, value: percent(0.2) },
		{ name: 'Ergopti', share: 25, value: percent(0.05) },
		{ name: 'AZERTY', share: 0, value: percent(0) },
		{ name: 'Ergopti', share: 75, value: percent(0.15) },
		{ name: 'AZERTY', share: 40, value: percent(0.08) }
	]);
	assert.deepEqual(
		elements(html, 'p').map((p) => p.attributes.class),
		['ours', undefined, 'ours', undefined, 'ours', undefined, 'note']
	);
	assert.deepEqual(texts(html, 'h3'), ['layout.load.title']);
	assert.deepEqual(texts(html, 'h4'), ['layout.load.left', 'layout.load.right']);
	assert.deepEqual(texts(html, 'strong'), [
		'layout.load.index',
		'layout.load.middle',
		'layout.load.ring'
	]);
	assert.equal(texts(html, 'p').at(-1), 'layout.load.note');
}

/** Ideas: the classes asked for, a title and a text per id, the slots around them. */
async function ideas() {
	const site = siteIn('en');
	const component = `${SITE_DIR}/Ideas.svelte`;
	const cases = [
		[{}, 'features', [undefined, undefined]],
		[{ cards: true }, 'features cards', ['card', 'card']],
		[{ pairs: true }, 'features pairs', [undefined, undefined]],
		[{ cards: true, pairs: true }, 'features cards pairs', ['card', 'card']]
	];
	for (const [props, list, items] of cases) {
		const { html } = await site.render(component, { path: 'a.b', ids: ['x', 'y'], ...props });
		assert.equal(elements(html, 'ul')[0].attributes.class, list);
		assert.deepEqual(
			elements(html, 'li').map((li) => li.attributes.class),
			items
		);
		assert.deepEqual(texts(html, 'h3'), ['a.b.x.title', 'a.b.y.title']);
		assert.deepEqual(texts(html, 'p'), ['a.b.x.text', 'a.b.y.text']);
	}

	const { html } = await site.render({
		source:
			`<script>import Ideas from "#lib/components/site/Ideas.svelte";</script>` +
			`<Ideas path="p" ids={['x', 'y']} values={{ ms: 5 }}>` +
			`{#snippet before(id)}<i>before {id}</i>{/snippet}` +
			`{#snippet after(id)}<b>after {id}</b>{/snippet}</Ideas>`
	});
	assert.deepEqual(
		elements(html, 'li').map((li) => elements(li.inner, 'h3')[0].text),
		['p.x.title', 'p.y.title']
	);
	// The slot before an idea comes first and the one after it last.
	const order = /^<i>.*<h3>.*<p>.*<b>[^<]*<\/b>$/s;
	for (const { inner } of elements(html, 'li'))
		assert.match(inner.replace(/<!--[\s\S]*?-->/g, '').trim(), order);
	assert.deepEqual(texts(html, 'i'), ['before x', 'before y']);
	assert.deepEqual(texts(html, 'b'), ['after x', 'after y']);
	assert.deepEqual(texts(html, 'p'), ['p.x.text {"ms":5}', 'p.y.text {"ms":5}']);
}

/** The reading settings: every field, and the old anchors only on the English home. */
async function readingSettings() {
	const HOME = '/(site)/[[lang=language]]';
	const component = `${SITE_DIR}/ReadingSettings.svelte`;
	const cases = [
		['en', HOME, '/ergopti/presentation'],
		['fr', HOME, undefined],
		['en', `${HOME}/ergopti`, undefined],
		['fr', `${HOME}/ergopti`, undefined]
	];
	for (const [language, id, former] of cases) {
		const { html } = await siteIn(language, { route: { id } }).render(component);
		assert.equal(
			elements(html, 'dialog')[0].attributes['data-former'],
			former,
			`${language} ${id}`
		);
	}

	const { html } = await siteIn('en', { route: { id: HOME } }).render(component);
	const { class: kind, ...dialog } = elements(html, 'dialog')[0].attributes;
	assert.equal(kind, 'settings');
	assert.deepEqual(dialog, {
		'aria-labelledby': 'settings-title',
		closedby: 'any',
		'data-owner': `/${FORMER_FOLDER}/_shared/ui/a11y_prefs.js`,
		'data-prefix': 'data-a11y-',
		'data-refused': 'reading.refused',
		'data-missing': 'reading.missing',
		'data-former': '/ergopti/presentation'
	});
	assert.deepEqual(
		elements(html, 'select').map((select) => [
			select.attributes.name,
			elements(select.inner, 'option').map((o) => [o.attributes.value, o.text])
		]),
		[
			['font', ['default', 'hyperlegible', 'dyslexic'].map((v) => [v, `reading.font.${v}`])],
			['text', ['100', '125', '150', '200'].map((v) => [v, `reading.text.${v}`])]
		]
	);
	assert.deepEqual(
		elements(html, 'input').map(({ attributes }) => [attributes.name, attributes.value]),
		[
			['spacing', 'wide'],
			['measure', 'short'],
			['align', 'start'],
			['contrast', 'high'],
			['colors', 'cvd'],
			['motion', 'reduce']
		]
	);
	assert.deepEqual(texts(html, 'label').slice(2), [
		'reading.spacing',
		'reading.measure',
		'reading.align',
		'reading.contrast',
		'reading.colors',
		'reading.motion'
	]);
	for (const [i, key] of ['reading.font.label', 'reading.text.label'].entries())
		assert.ok(texts(html, 'label')[i].startsWith(key), key);
	assert.deepEqual(texts(html, 'h2'), ['reading.title']);
	assert.deepEqual(texts(html, 'p'), ['reading.lead', '']);
	assert.deepEqual(texts(html, 'button'), ['reading.close', 'reading.reset']);
	const [link] = elements(html, 'a');
	assert.deepEqual(link.attributes, { href: '/to/accessibility', hreflang: 'en' });
	assert.equal(link.text, 'nav.accessibility');
}

await run('site svelte7 shared components', async () => {
	await figures();
	await fingerLoads();
	await ideas();
	await readingSettings();
});
