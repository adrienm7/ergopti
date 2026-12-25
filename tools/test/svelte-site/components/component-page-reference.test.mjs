// tools/test/svelte-site/components/component-page-reference.test.mjs

/**
 * ==============================================================================
 * MODULE: Application Reference Page Tests
 * DESCRIPTION:
 * The pages that answer a precise question about the app: what an action does
 * and where, what each key does, which variables a text expansion takes.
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

/** The title above a page about the app, and the tabs under it. */
function appTitle(out, t, id, values) {
	assert.deepEqual(given(out, 'PageTitle'), [
		{ kicker: t('products.app'), title: t(`${id}.heading`), lead: t(`${id}.lead`, values) }
	]);
	assert.equal(given(out, 'AppPages').length, 1);
}

/** A section's kicker and title, and its lead where it has one. */
const section = (t, id, extra = {}, lead = null, values = {}) => ({
	...extra,
	kicker: t(`${id}.kicker`),
	title: t(`${id}.title`, values),
	...(lead && { lead: t(`${id}.${lead}`, values) })
});

const AI = {
	models: 1200,
	makers: [
		{ name: 'M1', families: 'F1', models: 3, range: '1 – 2' },
		{ name: 'M2', families: 'F2', models: 1, range: null }
	],
	range: { min: 7, max: 9000 },
	defaults: { debounceMs: 250, numPredictions: 3, contextLength: 4000 },
	providers: ['P1', 'P2'],
	profiles: ['Pro', 'Casual']
};

/** The AI: what it does, stays private, and the models by maker. */
async function ai() {
	const { out, t, number } = await open('ergoptia/ai', AI, 'fr');
	appTitle(out, t, 'ai');
	assert.deepEqual(given(out, 'Section'), [
		section(t, 'ai.does'),
		section(t, 'ai.privacy', { tone: 'night' }),
		section(t, 'ai.engines', {}, 'lead', { count: 3 }),
		{
			...section(t, 'ai.remote', { tone: 'alt' }),
			lead: t('ai.remote.lead', { characters: 4000 })
		},
		section(t, 'ai.models', {}, 'lead'),
		section(t, 'ai.profiles', { tone: 'alt' }, 'lead')
	]);
	assert.deepEqual(given(out, 'Ideas'), [
		{
			path: 'ai.does.items',
			ids: ['continue', 'correct', 'rewrite'],
			values: { ms: 250, suggestions: 3 }
		},
		{ path: 'ai.privacy.items', ids: ['passwords', 'excluded', 'off'] },
		{ path: 'ai.engines.items', ids: ['ollama', 'mlx', 'server'], cards: true }
	]);
	assert.deepEqual(given(out, 'Figures'), [
		{
			items: [
				{ value: number(1200), text: t('ai.models.count_text') },
				{ value: number(2), text: t('ai.models.makers_text') },
				{ value: '7 – 9000', text: t('ai.models.range_text') }
			]
		}
	]);
	aiLists(out, t);
}

/** The providers, the makers' table and the writing profiles. */
function aiLists(out, t) {
	assert.equal(byAttribute(out, 'p', 'class', 'note').text, t('ai.remote.keys'));
	assert.deepEqual(texts(out, 'summary'), [t('ai.remote.list', { count: 2 }), t('ai.models.list')]);
	assert.deepEqual(texts(out, 'li'), ['P1', 'P2', 'Pro', 'Casual']);
	assert.equal(only(out, 'section').attributes['aria-label'], t('ai.models.caption'));
	assert.equal(only(out, 'caption').text, t('ai.models.caption'));
	assert.deepEqual(
		texts(out, 'th').slice(0, 4),
		['maker', 'families', 'count', 'sizes'].map((id) => t(`ai.models.${id}`))
	);
	assert.deepEqual(texts(out, 'td'), ['F1', '3', '1 – 2', 'F2', '1', '–']);
}

const ACTIONS = {
	count: 3,
	parts: [
		{
			id: 'p1',
			name: 'Part one',
			actions: [
				{ name: 'Everywhere', toSet: false, systems: ['windows', 'macos', 'linux'] },
				{ name: 'Two', toSet: true, systems: ['windows', 'linux'] }
			]
		}
	]
};

/** Each action, where it runs and whether it is to be set. */
async function actions() {
	const { out, t } = await open('ergoptia/actions', ACTIONS);
	appTitle(out, t, 'actions', { count: 3 });
	assert.deepEqual(given(out, 'Section'), [section(t, 'actions.ways')]);
	assert.deepEqual(given(out, 'Ideas'), [
		{ path: 'actions.ways.items', ids: ['keys', 'shortcuts', 'gestures'] }
	]);
	assert.deepEqual(given(out, 'EntryFinder'), [
		{
			words: 'actions.find',
			columns: ['actions.columns.action', 'actions.columns.systems'],
			plain: true
		}
	]);
	assert.equal(byAttribute(out, 'h2', 'id', 'p1').text, 'Part one');
	assert.equal(only(out, 'small').text, '2');
	assert.equal(only(out, 'details').attributes.open, undefined);
	assert.deepEqual(texts(out, 'th'), [t('actions.columns.action'), t('actions.columns.systems')]);
	assert.deepEqual(texts(out, 'td'), [
		'Everywhere',
		t('variables.table.all'),
		`Two (${t('actions.to_set')})`,
		`${t('platforms.windows')}, ${t('platforms.linux')}`
	]);
}

/** Questions with their answers, the first one open, and where to read more. */
async function help() {
	const questions = [
		{ id: 'a', question: 'Q1', answer: 'A1', more: { route: '/ergoptia/keys', label: 'More' } },
		{ id: 'b', question: 'Q2', answer: 'A2', more: null }
	];
	const { out, t } = await open('ergoptia/help', { questions }, 'fr');
	appTitle(out, t, 'help');
	assert.deepEqual(
		elements(out, 'details').map((fold) => fold.attributes.open),
		['', undefined]
	);
	assert.deepEqual(texts(out, 'h2'), ['Q1', 'Q2']);
	assert.equal(byAttribute(out, 'div', 'id', 'b').text, 'A2');
	const more = only(out, 'a');
	assert.deepEqual([more.attributes.href, more.text], ['/fr/ergoptia/keys', 'More']);
	assert.equal(given(out, 'Community').length, 1);
}

const SETTINGS = {
	count: 500,
	systems: ['windows', 'linux'],
	areas: [
		{ id: 'script', windows: 1234, linux: 5 },
		{ id: 'llm', windows: 6, linux: 7 }
	],
	languages: [
		{ code: 'fr', name: 'Français' },
		{ code: 'de', name: 'Deutsch' }
	]
};

/** The settings: a count per area and system, and every language. */
async function settings() {
	const { out, t, number } = await open('ergoptia/settings', SETTINGS);
	appTitle(out, t, 'settings', { count: 500 });
	assert.deepEqual(given(out, 'Section'), [
		section(t, 'settings.daily'),
		{ ...section(t, 'settings.areas', { tone: 'alt' }), lead: t('settings.areas.note') },
		section(t, 'settings.languages', {}, 'lead', { count: 2 })
	]);
	assert.deepEqual(given(out, 'Ideas'), [
		{
			path: 'settings.daily.items',
			ids: ['pause', 'exclude', 'update', 'copy', 'read', 'remove']
		}
	]);
	assert.equal(only(out, 'section').attributes['aria-label'], t('settings.areas.caption'));
	assert.equal(only(out, 'caption').text, t('settings.areas.caption'));
	assert.deepEqual(texts(out, 'th'), [
		t('settings.areas.area'),
		t('platforms.windows'),
		t('platforms.linux'),
		t('settings.areas.names.script'),
		t('settings.areas.names.llm')
	]);
	assert.deepEqual(texts(out, 'td'), [number(1234), '5', '6', '7']);
	const chips = elements(out, 'li');
	assert.deepEqual(
		chips.map((chip) => [chip.attributes.lang, chip.text]),
		[
			['fr', 'Français'],
			['de', 'Deutsch']
		]
	);
}

/** The statistics: the live windows, what is measured and what stays private. */
async function statistics() {
	const { out, t, navigation } = await open('ergoptia/statistics', {});
	appTitle(out, t, 'statistics');
	assert.deepEqual(given(out, 'Section'), [
		section(t, 'statistics.live', { id: 'try' }, 'lead'),
		section(t, 'statistics.measures', { tone: 'alt' }),
		section(t, 'statistics.privacy', { id: 'privacy' })
	]);
	assert.equal(given(out, 'Dashboards').length, 1);
	assert.deepEqual(given(out, 'Ideas'), [
		{
			path: 'statistics.measures.items',
			ids: ['speed', 'errors', 'fingers', 'saved', 'sequences', 'apps'],
			cards: true,
			pairs: true
		},
		{
			path: 'statistics.privacy.items',
			ids: ['off', 'local', 'skipped', 'encrypted'],
			pairs: true
		}
	]);
	assert.equal(byAttribute(out, 'p', 'class', 'note').text, t('statistics.measures.widget'));
	assert.deepEqual(
		elements(out, 'a').map((a) => [a.attributes.href, a.text]),
		navigation.LEGAL_PUBLISHED ? [[navigation.ROUTES.privacy, t('app.privacy.link')]] : []
	);
}

const EXPANSION = {
	count: 900,
	variables: 61,
	families: [{ id: 'magickey', lang: 'fr', count: 15, example: ['typed', 'written'] }]
};

/** The families of expansions, each with an example and a named link. */
async function textExpansion() {
	const page = await open('ergoptia/text-expansion', EXPANSION, 'en', MARKED_PATHS);
	const { out, t, navigation } = page;
	const { ROUTES } = navigation;
	appTitle(out, t, 'expansion', { count: 900 });
	assert.deepEqual(given(out, 'EntryFinder'), [
		{ source: `/at[${ROUTES.expansion}]/entries.json` }
	]);
	assert.equal(only(out, 'h3').text, t('expansion.families.magickey.name'));
	assert.ok(texts(out, 'p').includes(t('expansion.families.magickey.text')));
	const example = byAttribute(out, 'p', 'class', 'example');
	assert.equal(example.attributes.lang, 'fr');
	assert.equal(only(out, 'kbd').text, 'typed');
	assert.equal(only(out, 'samp').text, 'written');
	assert.equal(only(out, 'span').attributes['aria-hidden'], 'true');
	const [see, variables] = elements(out, 'a');
	assert.equal(see.attributes.href, `/at[${ROUTES.expansion}/magickey]`);
	assert.equal(see.text, t('expansion.families.see', { count: 15 }));
	assert.equal(
		see.attributes['aria-label'],
		`${t('expansion.families.see', { count: 15 })}: ${t('expansion.families.magickey.name')}`
	);
	assert.deepEqual(
		[variables.attributes.href, variables.text],
		[`/at[${ROUTES.variables}]`, t('expansion.own.link', { count: 61 })]
	);
	expansionSections(out, t);
}

/** Its four sections, and the ideas each lists. */
function expansionSections(out, t) {
	assert.deepEqual(given(out, 'Section'), [
		section(t, 'expansion.families', { tone: 'alt' }, 'lead', { count: 1 }),
		section(t, 'expansion.how'),
		section(t, 'expansion.own', { tone: 'alt' }, 'lead'),
		section(t, 'expansion.limits')
	]);
	assert.deepEqual(given(out, 'Ideas'), [
		{ path: 'expansion.how.items', ids: ['correction', 'magic', 'preview'] },
		{ path: 'expansion.own.items', ids: ['select', 'files', 'variables'] },
		{ path: 'expansion.limits.items', ids: ['passwords', 'games', 'dictionary'] }
	]);
}

const family = (count) => ({
	id: 'magickey',
	name: 'Family',
	lang: 'fr',
	count: 7,
	sections: ['one', 'two']
		.slice(0, count)
		.map((id) => ({ id, label: `L ${id}`, entries: [[`t-${id}`, `w-${id}`]] }))
});

/** A family's lists: folded, unless there is one only. */
async function expansionFamily() {
	const { out, t, navigation } = await open('ergoptia/text-expansion/[family]', family(2), 'fr');
	assert.deepEqual(given(out, 'Opening'), [
		{
			title: 'Family',
			lead: t('expansion.family.lead', {
				text: t('expansion.families.magickey.text'),
				count: 7
			}),
			parent: { route: navigation.ROUTES.expansion, label: t('expansion.name') }
		}
	]);
	assert.deepEqual(given(out, 'EntryFinder'), [{ lang: 'fr' }]);
	const folds = elements(out, 'details');
	assert.deepEqual(
		folds.map((fold) => fold.attributes.open),
		[undefined, undefined]
	);
	assert.deepEqual(texts(out, 'h2'), ['L one', 'L two']);
	assert.deepEqual(texts(out, 'small'), ['1', '1']);
	assert.deepEqual(
		elements(out, 'tbody').map((body) => body.attributes.lang),
		['fr', 'fr']
	);
	assert.deepEqual(texts(out, 'code'), ['t-one', 't-two']);
	assert.deepEqual(texts(out, 'td'), ['t-one', 'w-one', 't-two', 'w-two']);
	assert.deepEqual(texts(folds[0].inner, 'th'), [
		t('expansion.family.typed'),
		t('expansion.family.written')
	]);
	const single = await open('ergoptia/text-expansion/[family]', family(1));
	assert.equal(only(single.out, 'details').attributes.open, '');
}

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

await run('application reference pages', async () => {
	await ai();
	await actions();
	await help();
	await settings();
	await statistics();
	await textExpansion();
	await expansionFamily();
	await plus();
	await variables();
	await analyzers();
});
