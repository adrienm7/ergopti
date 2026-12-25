// tools/test/svelte-site/components/component-page-writing.test.mjs

/**
 * ==============================================================================
 * MODULE: Writing Reference Page Tests
 * DESCRIPTION:
 * What a visitor can write: the movements of the extended layout, the variables
 * of a text expansion, and the keyboard files the analyzers read.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	given,
	MARKED_PATHS,
	only,
	renderPage,
	stubsOf,
	texts
} from '../support/component-page.mjs';
import paths from '../../../../manifest/paths.json' with { type: 'json' };

/** The stubs of these pages; the lists they fill stay real. */
const STUBS = [
	'AppPages',
	'Board',
	'Community',
	'Dashboards',
	'EntryFinder',
	'Figures',
	'Ideas',
	'Opening',
	'PageTitle',
	'Section',
	'ToolFamily'
];

/** A page with the head every one of them carries. */
async function open(path, data, language = 'en', options = {}) {
	const page = await renderPage(path, {
		language,
		data: { head: '<meta data-page content="x">', ...data },
		stubbed: STUBS,
		options: { stubs: { ...stubsOf(STUBS), ...options } }
	});
	assert.equal(elements(page.head, 'meta')[0].attributes['data-page'], '');
	return page;
}

/** A section's kicker and title, and its lead where it has one. */
const section = (t, id, extra = {}, lead = null, values = {}) => ({
	...extra,
	kicker: t(`${id}.kicker`),
	title: t(`${id}.title`, values),
	...(lead && { lead: t(`${id}.${lead}`, values) })
});

const plusGroup = (id, lang) => ({
	id,
	lang,
	drawn: { typed: 'ab', written: 'W', svg: `<svg data-${id}></svg>` },
	examples: [{ before: 'x', typed: 'yz', after: 'w', word: `word-${id}` }],
	entries: [[`k-${id}`, `v-${id}`]]
});

/** The extended layout: each movement drawn, its examples and its whole list. */
async function plus() {
	const ids = ['rolls', 'code', 'comma'];
	const data = { groups: ids.map((id) => plusGroup(id, id === 'code' ? 'en' : 'fr')) };
	const { out, t, navigation } = await open('ergopti/plus', data, 'fr');
	assert.deepEqual(given(out, 'Opening'), [
		{
			title: t('plus.heading'),
			lead: t('plus.lead'),
			parent: { route: navigation.ROUTES.layout, label: t('products.layout') }
		}
	]);
	assert.deepEqual(given(out, 'Section'), [
		section(t, 'plus.groups.rolls', { id: 'rolls', tone: 'alt' }, 'lead'),
		section(t, 'plus.groups.code', { id: 'code', tone: '' }, 'lead'),
		section(t, 'plus.groups.comma', { id: 'comma', tone: 'alt' }, 'lead'),
		section(t, 'plus.lists', { id: 'lists' }, 'lead')
	]);
	const movement = { keys: ['a', 'b'].join(t('plus.then')), written: 'W' };
	assert.deepEqual(
		given(out, 'Board'),
		ids.map((id) => ({
			svg: `<svg data-${id}></svg>`,
			label: t('plus.board', movement),
			caption: t(id === 'code' ? 'plus.caption_option' : 'plus.caption', movement)
		}))
	);
	plusTables(out, t);
	assert.deepEqual(given(out, 'EntryFinder'), [{ words: 'plus.find' }]);
}

/** The examples with their movement marked, then the folded lists. */
function plusTables(out, t) {
	const examples = elements(out, 'table').filter((table) => classes(table).includes('examples'));
	assert.equal(examples.length, 3);
	assert.equal(only(examples[0].inner, 'caption').text, t('plus.examples'));
	const head = [t('expansion.family.typed'), t('expansion.family.written')];
	assert.deepEqual(texts(examples[0].inner, 'th'), head);
	assert.equal(only(examples[0].inner, 'tbody').attributes.lang, 'fr');
	assert.equal(only(examples[0].inner, 'mark').text, 'yz');
	assert.deepEqual(texts(examples[0].inner, 'td'), ['xyzw', 'word-rolls']);
	assert.deepEqual(texts(out, 'a'), [t('plus.lists.link')]);
	assert.equal(only(out, 'a').attributes.href, '/fr/ergoptia/text-expansion');
	assert.equal(byAttribute(out, 'h2', 'id', 'list-code').text, t('plus.groups.code.kicker'));
	assert.deepEqual(texts(out, 'small'), ['1', '1', '1']);
	assert.deepEqual(texts(out, 'code'), ['k-rolls', 'k-code', 'k-comma']);
	const lists = elements(out, 'details');
	assert.deepEqual(texts(lists[1].inner, 'th'), head);
	assert.deepEqual(texts(lists[1].inner, 'td'), ['k-code', 'v-code']);
}

const entry = (syntax, supports, result = null) => ({
	syntax,
	text: `does ${syntax}`,
	example: `ex ${syntax}`,
	result,
	systems: ['windows', 'macos', 'linux'].map((id, i) => ({ id, support: supports[i] }))
});

const VARIABLES = {
	count: 4,
	refusals: { a: 'no' },
	names: ['date'],
	scripts: ['s.js'],
	families: [
		{
			id: 'fam',
			name: 'Family',
			entries: [
				entry('every', ['yes', 'yes', 'yes'], 'out'),
				entry('nowhere', ['no', 'no', 'no'], ''),
				entry('partly', ['yes', 'partial', 'yes']),
				entry('two', ['yes', 'no', 'yes'])
			]
		}
	]
};

/** Every variable, the systems it works on in words, and a field to try them. */
async function variables() {
	const page = await open('ergoptia/text-expansion/variables', VARIABLES, 'en', MARKED_PATHS);
	const { out, head, t, navigation } = page;
	assert.equal(elements(head, 'script')[0].attributes.src, '/asset[js/variables.js]');
	assert.deepEqual(given(out, 'Opening'), [
		{
			title: t('variables.heading'),
			lead: t('variables.lead', { count: 4 }),
			parent: { route: navigation.ROUTES.expansion, label: t('expansion.name') }
		}
	]);
	assert.deepEqual(given(out, 'Section'), [
		section(t, 'variables.own', { tone: 'alt live' }, 'lead'),
		section(t, 'variables.list', {}, 'lead')
	]);
	await tryField(page);
	variableTable(out, t);
}

/** What the script reads from the field a visitor writes in. */
async function tryField({ out, t, site }) {
	const { publicRoot } = await site.import('lib/publicRoot.js');
	const field = byAttribute(out, 'section', 'class', 'template');
	assert.equal(field.attributes['data-owner'], `/asset[${publicRoot(paths, 'lab.ui')}]`);
	assert.deepEqual(JSON.parse(field.attributes['data-refusals']), VARIABLES.refusals);
	assert.deepEqual(JSON.parse(field.attributes['data-names']), VARIABLES.names);
	assert.deepEqual(JSON.parse(field.attributes['data-scripts']), VARIABLES.scripts);
	assert.equal(field.attributes['data-failed'], t('variables.own.failed'));
	assert.deepEqual(texts(field.inner, 'strong'), [
		t('variables.own.label'),
		t('variables.own.result')
	]);
	const area = only(out, 'textarea');
	assert.equal(area.attributes.spellcheck, 'false');
	assert.equal(area.inner, t('variables.own.start'));
}

/** The table of one family. */
function variableTable(out, t) {
	assert.equal(byAttribute(out, 'p', 'class', 'note').text, t('variables.note'));
	assert.equal(byAttribute(out, 'h3', 'id', 'fam').text, 'Family');
	const scroll = elements(out, 'section').find((s) => classes(s).includes('scroll'));
	assert.equal(scroll.attributes['aria-label'], 'Family');
	assert.deepEqual(
		texts(only(out, 'thead').inner, 'th'),
		['write', 'gives', 'example', 'systems'].map((id) => t(`variables.table.${id}`))
	);
	const rows = elements(only(out, 'tbody').inner, 'tr');
	const cells = rows.map((row) => texts(row.inner, 'td'));
	assert.deepEqual(
		cells.map((row) => row[2]),
		[
			t('variables.table.all'),
			t('variables.table.none'),
			[
				t('platforms.windows'),
				t('variables.table.partly', { system: t('platforms.macos') }),
				t('platforms.linux')
			].join(', '),
			`${t('platforms.windows')}, ${t('platforms.linux')}`
		]
	);
	assert.deepEqual(
		rows.map((row) => texts(row.inner, 'samp')),
		[['out'], [''], [], []]
	);
	assert.equal(cells[0][0], 'does every');
	assert.equal(cells[2][1], 'ex partly');
	assert.equal(only(rows[0].inner, 'th').text, 'every');
}

/** The analyzers: the family, then the keyboards' files to download. */
async function analyzers() {
	const data = {
		features: ['layers'],
		tools: [{ id: 't' }],
		more: [],
		files: [{ id: 'iso', path: 'files/iso.json' }]
	};
	const { out, t } = await open('compare/analyzers', data, 'fr');
	assert.deepEqual(given(out, 'ToolFamily'), [
		{ id: 'analyzers', features: ['layers'], tools: [{ id: 't' }], more: [] }
	]);
	assert.deepEqual(given(out, 'Section'), [
		{
			id: 'files',
			tone: 'alt',
			title: t('compare.analyzers.files.title'),
			lead: t('compare.analyzers.files.lead')
		}
	]);
	const file = only(out, 'a');
	assert.equal(file.attributes.href, '/files/iso.json');
	assert.equal(file.attributes.download, '');
	assert.equal(file.text, t('compare.analyzers.files.iso'));
}

await run('writing reference pages', async () => {
	await plus();
	await variables();
	await analyzers();
});
