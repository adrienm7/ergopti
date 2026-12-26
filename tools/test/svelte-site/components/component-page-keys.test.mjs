// tools/test/svelte-site/components/component-page-keys.test.mjs

/**
 * ==============================================================================
 * MODULE: Keys Page Test
 * DESCRIPTION:
 * What each key does when tapped, tapped twice or held, the navigation layer
 * and the gestures of each system.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	APP_ROUTE,
	assert,
	byAttribute,
	elements,
	given,
	only,
	renderPage,
	texts
} from '../support/component-page.mjs';

const STUBS = ['AppPages', 'Board', 'PageTitle', 'Section'];

const DATA = {
	head: '<meta data-keys content="x">',
	tapHolds: [
		{
			id: 'pc',
			rows: [{ key: 'tab', tap: 'enter', twice: 'copy', hold: 'ctrl' }]
		}
	],
	layer: {
		layout: 'ergopti',
		svg: '<svg data-layer></svg>',
		rows: [
			{ key: 'AltRight', action: 'Layer' },
			{ key: 'j', action: 'Left' }
		]
	},
	gestures: [{ id: 'g', name: 'Swipe', windows: 'W', macos: null, linux: 'L' }]
};

const PLATFORMS = ['windows', 'macos', 'linux'];

/** The three sections and the pieces above them. */
function frame(out, t, layout) {
	assert.deepEqual(given(out, 'PageTitle'), [
		{ kicker: t('products.app'), title: t('keys.heading'), lead: t('keys.lead') }
	]);
	assert.equal(given(out, 'AppPages').length, 1);
	const section = (key, extra) => ({
		...extra,
		kicker: t(`keys.${key}.kicker`),
		title: t(`keys.${key}.title`),
		lead: t(`keys.${key}.lead`)
	});
	assert.deepEqual(given(out, 'Section'), [
		section('roles', { id: 'tap-holds' }),
		section('layer', { id: 'navigation', tone: 'alt' }),
		section('gestures', { id: 'gestures' })
	]);
	assert.deepEqual(given(out, 'Board'), [
		{
			svg: DATA.layer.svg,
			label: t('keys.layer.board', { layout }),
			caption: t('keys.layer.caption', { layout }),
			tappable: true
		}
	]);
}

/** The table of the tap-holds: a press per column. */
function roles(table, out, t) {
	assert.equal(only(table.inner, 'caption').text, t('keys.roles.pc'));
	assert.deepEqual(texts(table.inner, 'th'), [
		t('keys.roles.key'),
		t('keys.roles.tap'),
		t('keys.roles.twice'),
		t('keys.roles.hold'),
		t('keys.names.tab')
	]);
	assert.deepEqual(texts(table.inner, 'td'), [
		t('keys.taps.enter'),
		t('keys.taps.copy'),
		t('keys.holds.ctrl')
	]);
}

/** The layer's keys as a list, the AltGr key by its name. */
function layer(table, out, t, layout) {
	assert.equal(only(out, 'summary').text, t('keys.layer.list'));
	assert.equal(only(table.inner, 'caption').text, t('keys.layer.board', { layout }));
	assert.deepEqual(texts(only(table.inner, 'thead').inner, 'th'), [
		t('keys.layer.key', { layout }),
		t('actions.columns.action')
	]);
	assert.deepEqual(texts(table.inner, 'kbd'), [t('keys.names.alt_gr'), 'j']);
	assert.deepEqual(texts(table.inner, 'td'), ['Layer', 'Left']);
}

/** Each gesture on each system, and the system's own where the app adds none. */
function gestures(table, out, t) {
	assert.equal(only(table.inner, 'caption').text, t('keys.gestures.caption'));
	assert.deepEqual(texts(table.inner, 'th'), [
		t('keys.gestures.gesture'),
		...PLATFORMS.map((id) => t(`platforms.${id}`)),
		'Swipe'
	]);
	assert.deepEqual(texts(table.inner, 'td'), ['W', t('keys.gestures.system'), 'L']);
}

await run('keys page', async () => {
	const { out, head, t, navigation } = await renderPage(`${APP_ROUTE}/keys`, {
		language: 'fr',
		data: DATA,
		stubbed: STUBS
	});
	const layout = 'ERGOPTI';
	assert.equal(elements(head, 'meta')[0].attributes['data-keys'], '');
	frame(out, t, layout);
	const tables = elements(out, 'table');
	assert.equal(tables.length, 3);
	roles(tables[0], out, t);
	layer(tables[1], out, t, layout);
	gestures(tables[2], out, t);
	const scrollers = elements(out, 'section').map((s) => s.attributes['aria-label']);
	assert.deepEqual(scrollers.filter(Boolean), [t('keys.roles.pc'), t('keys.gestures.caption')]);
	const notes = elements(out, 'p').map((p) => p.text);
	assert.ok(notes.includes(t('keys.layer.systems')));
	assert.ok(notes.includes(t('keys.gestures.note')));
	const link = byAttribute(out, 'a', 'class', 'more');
	assert.deepEqual(
		[link.attributes.href, link.text],
		[`/fr${navigation.ROUTES.actions}`, t('app.features.gestures.link')]
	);
});
