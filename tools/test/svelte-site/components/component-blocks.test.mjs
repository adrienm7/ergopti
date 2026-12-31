// tools/test/svelte-site/components/component-blocks.test.mjs

/**
 * ==============================================================================
 * MODULE: Page Block Component Tests
 * DESCRIPTION:
 * The blocks pages are built from: sections, titles, ideas, figures, drawings,
 * keycaps and the known problems of a system.
 * ==============================================================================
 */

import { run, snippet } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	languagePage,
	only,
	texts
} from '../support/component-page.mjs';

const SITE = 'lib/components/site';

/** The markup of one component. */
async function markup(name, props) {
	const page = await languagePage();
	return { ...page, out: await page.html(`${SITE}/${name}.svelte`, props) };
}

/** A label, a title, a lead where there is one, and what shows it. */
async function section() {
	const props = { kicker: 'K', title: 'T', lead: 'L', tone: 'alt', id: 's' };
	const { out } = await markup('Section', { ...props, children: snippet('<p data-c>C</p>') });
	const band = only(out, 'section');
	assert.deepEqual(classes(band), ['alt', 'band']);
	assert.equal(band.attributes.id, 's');
	assert.equal(byAttribute(out, 'p', 'class', 'kicker').text, 'K');
	assert.equal(only(out, 'h2').text, 'T');
	assert.equal(byAttribute(out, 'p', 'class', 'lead').text, 'L');
	byAttribute(out, 'p', 'data-c', '');
	const bare = await markup('Section', { kicker: 'K', title: 'T' });
	assert.deepEqual(classes(only(bare.out, 'section')), ['band']);
	assert.equal(elements(bare.out, 'p').length, 1);
}

/** The top of a page. */
async function pageTitle() {
	const { out } = await markup('PageTitle', { title: 'T', lead: 'L', kicker: 'K' });
	assert.deepEqual(texts(out, 'p'), ['K', 'L']);
	assert.equal(only(out, 'h1').text, 'T');
	const bare = await markup('PageTitle', { title: 'T' });
	assert.equal(elements(bare.out, 'p').length, 0);
}

/** Features in the words given: one sentence each, or all that is said of them. */
async function featureIdeas() {
	const whole = {
		id: 'one',
		name: 'One',
		summary: 'What it does.',
		details: 'More of it.',
		example: 'Such as this.',
		on: false
	};
	const short = { id: 'two', name: 'Two', summary: 'Little.', details: null, example: null };
	const features = [whole, { ...short, on: null }, { ...short, id: 'three', on: true }];
	const { out, t } = await markup('FeatureIdeas', {
		features,
		full: true,
		after: snippet('<i>A</i>')
	});
	const list = only(out, 'ul');
	assert.deepEqual(classes(list), ['features', 'pairs']);
	const items = elements(out, 'li');
	assert.deepEqual(
		items.map((item) => texts(item.inner, 'p')),
		[
			[
				'What it does. More of it.',
				`${t('features.system.example')} Such as this.`,
				t('features.system.starts_off')
			],
			['Little.'],
			['Little.']
		]
	);
	assert.deepEqual(texts(out, 'h3'), ['One', 'Two', 'Two']);
	assert.deepEqual(texts(out, 'i'), ['A', 'A', 'A']);
	const cards = await markup('FeatureIdeas', { features, cards: true });
	assert.deepEqual(classes(only(cards.out, 'ul')), ['cards', 'features', 'pairs']);
	assert.deepEqual(texts(cards.out, 'p'), ['What it does.', 'Little.', 'Little.']);
}

/** Ideas of the catalogue, with what a page adds before and after each. */
async function ideas() {
	const { out, t } = await markup('Ideas', {
		path: 'playground.try',
		ids: ['expand', 'undo'],
		cards: true,
		before: snippet('<p data-before>B</p>'),
		after: snippet('<p data-after>A</p>')
	});
	assert.deepEqual(classes(only(out, 'ul')), ['cards', 'features']);
	assert.deepEqual(elements(out, 'li').map(classes), [['card'], ['card']]);
	assert.deepEqual(texts(out, 'h3'), [
		t('playground.try.expand.title'),
		t('playground.try.undo.title')
	]);
	assert.ok(texts(out, 'p').includes(t('playground.try.undo.text')));
	assert.equal(elements(out, 'p').filter((p) => 'data-before' in p.attributes).length, 2);
	assert.equal(elements(out, 'p').filter((p) => 'data-after' in p.attributes).length, 2);
	const plain = await markup('Ideas', {
		path: 'playground.try',
		ids: ['expand'],
		pairs: true,
		values: {}
	});
	assert.deepEqual(classes(only(plain.out, 'ul')), ['features', 'pairs']);
	assert.deepEqual(classes(only(plain.out, 'li')), []);
}

/** Large figures, each with what it counts and its conditions. */
async function figures() {
	const items = [
		{ value: '1', text: 'one', note: 'on a PC' },
		{ value: '2', text: 'two' }
	];
	const { out } = await markup('Figures', { items });
	assert.deepEqual(texts(out, 'strong'), ['1', '2']);
	assert.deepEqual(texts(out, 'li'), ['1 one on a PC', '2 two']);
	assert.deepEqual(texts(out, 'small'), ['on a PC']);
}

/** A drawing is one named picture; a board that scrolls takes the focus. */
async function drawings() {
	const { out } = await markup('Drawing', { label: 'Keys', svg: '<svg data-d></svg>' });
	const picture = only(out, 'div');
	assert.equal(picture.attributes.role, 'img');
	assert.equal(picture.attributes['aria-label'], 'Keys');
	assert.deepEqual(classes(picture), ['keyviz-root']);
	only(out, 'svg');
	const empty = await markup('Drawing', { label: 'Keys', width: 'on-wide' });
	assert.deepEqual(classes(only(empty.out, 'div')), ['keyviz-root', 'on-wide']);
	assert.equal(only(empty.out, 'div').inner.replace(/<!--.*?-->/g, ''), '');
	const tap = await markup('Board', {
		svg: '<svg></svg>',
		label: 'L',
		caption: 'C',
		tappable: true,
		stage: true
	});
	assert.equal(only(tap.out, 'div').attributes.tabindex, '0');
	assert.deepEqual(classes(only(tap.out, 'figure')), ['board', 'stage', 'tappable']);
	assert.equal(only(tap.out, 'figcaption').text, 'C');
	const still = await markup('Board', { svg: '', label: 'L', caption: 'C' });
	assert.equal(only(still.out, 'div').attributes.tabindex, undefined);
	assert.deepEqual(classes(only(still.out, 'figure')), ['board']);
}

/** Keys in order, and a box that scrolls and takes the focus. */
async function keysAndScroller() {
	const { out } = await markup('Keys', { keys: ['a', 'a', 'b'] });
	const [sequence, ...keys] = elements(out, 'kbd');
	assert.deepEqual(classes(sequence), ['keys']);
	assert.deepEqual(
		keys.map((key) => key.text),
		['a', 'a', 'b']
	);
	const box = await markup('Scroller', { label: 'Wide', children: snippet('<p>x</p>') });
	const scroller = only(box.out, 'section');
	assert.equal(scroller.attributes['aria-label'], 'Wide');
	assert.equal(scroller.attributes.tabindex, '0');
}

/** Each known problem, its answer, and what to type where that helps. */
async function problems() {
	const { out, t } = await markup('Problems', {
		ids: ['blocked', 'excel'],
		commands: { excel: 'type this' }
	});
	assert.deepEqual(texts(out, 'h3'), [
		t('download.problems.items.blocked.question'),
		t('download.problems.items.excel.question')
	]);
	const [blocked, excel] = elements(out, 'details');
	assert.equal(texts(blocked.inner, 'p')[0], t('download.problems.items.blocked.answer'));
	assert.equal(elements(blocked.inner, 'code').length, 0);
	assert.equal(only(excel.inner, 'code').text, 'type this');
}

await run('page blocks', async () => {
	await section();
	await pageTitle();
	await featureIdeas();
	await ideas();
	await figures();
	await drawings();
	await keysAndScroller();
	await problems();
});
