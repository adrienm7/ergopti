// tools/test/svelte-site/components/component-tools.test.mjs

/**
 * ==============================================================================
 * MODULE: Tool Comparison Component Tests
 * DESCRIPTION:
 * The cards, lists and tables of the tool comparisons: what each tool is said
 * to do, when its facts were read, and where they come from.
 * ==============================================================================
 */

import { componentStub, run } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	hrefs,
	languagePage,
	only,
	texts
} from '../support/component-page.mjs';

const SITE = 'lib/components/site';

/** The markup of a component on a page of the comparisons. */
async function on(language, name, props, route = '/compare/editors', options = undefined) {
	const page = await languagePage(language, route, options);
	return { ...page, out: await page.html(`${SITE}/${name}.svelte`, props) };
}

const TOOL = {
	id: 'one',
	name: 'One',
	description: 'Does it.',
	url: 'https://one.test',
	strengths: ['Fast'],
	weaknesses: ['Paid'],
	systems: ['Windows', 'Linux'],
	licence: 'open-source',
	price: 'Free',
	activity: { when: '2026-03', checked: '2026-05-04' },
	read: '2026-05-01',
	sources: ['https://a.test', 'https://b.test'],
	move: { href: '/download', title: 'Move over' },
	ours: false
};

/** A date as a card writes it, in the reader's language and never a day early. */
const written = (locale, options, iso) =>
	new Intl.DateTimeFormat(locale, { ...options, timeZone: 'UTC' }).format(new Date(iso));

/** A card: its name leads to it, its points, its other page and every fact of it. */
async function toolCard() {
	const { out, t, locale } = await on('fr', 'ToolCard', { tool: TOOL });
	assert.equal(only(out, 'h3').text, 'One');
	const title = elements(out, 'a')[0];
	assert.equal(title.attributes.href, 'https://one.test');
	assert.equal(title.attributes.rel, 'external');
	assert.equal(byAttribute(out, 'li', 'id', 'one').attributes.class, 'card');
	assert.ok(!texts(out, 'p').includes(t('compare.family.ours')));
	assert.ok(texts(out, 'p').includes('Does it.'));
	assert.deepEqual(texts(out, 'h4'), [
		t('compare.family.strengths'),
		t('compare.family.weaknesses')
	]);
	const lists = elements(out, 'ul').filter((list) => classes(list).includes('marked'));
	assert.deepEqual(
		lists.map((list) => texts(list.inner, 'li')),
		[['Fast'], ['Paid']]
	);
	assert.equal(only(lists[0].inner, 'svg').attributes.class, 'good');
	assert.equal(only(lists[1].inner, 'svg').attributes.class, undefined);
	const move = elements(out, 'a')[1];
	assert.equal(move.text, 'Move over');
	assert.equal(move.attributes.href, '/fr/download');
	assert.equal(only(out, 'summary').text, t('compare.source'));
	assert.deepEqual(hrefs(only(out, 'details').inner), TOOL.sources);
	for (const source of elements(only(out, 'details').inner, 'a'))
		assert.equal(source.attributes.rel, 'external');
	const changed = t('compare.family.changed', {
		date: written(locale, { year: 'numeric', month: 'long' }, '2026-03-01')
	});
	const read = t('compare.read_on', {
		date: written(locale, { dateStyle: 'medium' }, '2026-05-04')
	});
	assert.equal(
		elements(out, 'p').at(-1).text,
		['Windows, Linux', t('compare.family.licences.open_source'), 'Free', changed, read].join(' · ')
	);
}

/** Ours, with its own page, a year alone, and only the facts it has. */
async function ownToolCard() {
	const tool = {
		id: 'two',
		name: 'Two',
		description: 'D',
		route: '/ergopti',
		strengths: [],
		weaknesses: [],
		systems: ['macOS'],
		licence: null,
		activity: { when: '2024' },
		read: '2026-05-01',
		ours: true
	};
	const { out, t, locale } = await on('en', 'ToolCard', { tool });
	const title = only(out, 'a');
	assert.equal(title.attributes.href, '/ergopti');
	assert.equal(title.attributes.rel, undefined);
	assert.ok(texts(out, 'p').includes(t('compare.family.ours')));
	assert.equal(elements(out, 'details').length, 0);
	const changed = t('compare.family.changed', {
		date: written(locale, { year: 'numeric' }, '2024-01-01')
	});
	const read = t('compare.read_on', {
		date: written(locale, { dateStyle: 'medium' }, '2026-05-01')
	});
	assert.equal(elements(out, 'p').at(-1).text, ['macOS', changed, read].join(' · '));
	const bare = await on('en', 'ToolCard', {
		tool: { ...tool, activity: null, read: null, systems: [] }
	});
	assert.equal(elements(bare.out, 'p').at(-1).text, '');
	const still = await on('en', 'ToolCard', { tool: { ...tool, activity: null, systems: [] } });
	assert.equal(elements(still.out, 'p').at(-1).text, read);
}

const ENTRIES = [
	{
		id: 'plain',
		name: 'Plain',
		version: '',
		released: null,
		price: null,
		read: '2026-05-01',
		answers: [],
		sources: ['https://p.test']
	},
	{
		id: 'noted',
		name: 'Noted',
		version: '2.0',
		released: '2026-01-31',
		price: 'Paid',
		read: '2026-05-01',
		answers: [{ id: 'layers', support: 'yes', source: 'https://layers.test' }],
		sources: ['https://n.test'],
		note: { summary: 'Sum', better: ['B1'], differ: ['D1', 'D2'] }
	},
	{
		id: 'undated',
		name: 'Undated',
		version: '1.0',
		released: null,
		price: '',
		read: '2026-05-01',
		answers: [],
		sources: [],
		note: { summary: '', better: ['B2'], differ: [] }
	}
];

/** Those with a note come first, and only they say what they do better. */
async function catalogue() {
	const { out, t, locale } = await on('en', 'Catalogue', { entries: ENTRIES });
	const cards = elements(out, 'li').filter((li) => classes(li).includes('card'));
	assert.deepEqual(
		cards.map((card) => card.attributes.id),
		['noted', 'undated', 'plain']
	);
	const day = (iso) => written(locale, { dateStyle: 'medium' }, iso);
	const read = t('compare.read_on', { date: day('2026-05-01') });
	const [noted, undated, plain] = cards;
	assert.equal(only(noted.inner, 'h3').text, 'Noted');
	assert.equal(elements(noted.inner, 'p')[0].text, 'Sum');
	assert.equal(elements(undated.inner, 'p').length, 1);
	assert.equal(elements(undated.inner, 'p')[0].text, ['1.0', read].join(' · '));
	assert.equal(
		elements(noted.inner, 'p').at(-1).text,
		[t('compare.released', { version: '2.0', date: day('2026-01-31') }), 'Paid', read].join(' · ')
	);
	assert.equal(elements(plain.inner, 'p').at(-1).text, [t('compare.undated'), read].join(' · '));
	catalogueDetails(noted, plain, t);
}

/** Behind the fold: how we differ where there is a note, and the sources always. */
function catalogueDetails(noted, plain, t) {
	assert.deepEqual(texts(noted.inner, 'h4'), [
		t('compare.better'),
		t('compare.differ'),
		t('compare.source')
	]);
	assert.equal(only(noted.inner, 'summary').text, t('compare.details'));
	assert.equal(only(plain.inner, 'summary').text, t('compare.source'));
	assert.equal(elements(plain.inner, 'h4').length, 0);
	assert.deepEqual(hrefs(plain.inner), ['https://p.test']);
	assert.equal(only(plain.inner, 'a').attributes.rel, 'external');
	const lists = elements(only(noted.inner, 'details').inner, 'ul');
	assert.deepEqual(texts(lists[0].inner, 'li'), ['D1', 'D2']);
	const answer = only(lists[1].inner, 'a');
	assert.equal(answer.attributes.href, 'https://layers.test', 'an answer leads to its source');
	assert.equal(
		answer.text,
		t('compare.answer', { feature: t('compare.features.layers'), answer: t('compare.table.yes') })
	);
	const marked = elements(noted.inner, 'ul').filter((list) => classes(list).includes('marked'));
	assert.deepEqual(texts(marked[0].inner, 'li'), ['B1']);
	assert.equal(only(marked[0].inner, 'svg').attributes.class, 'good');
}

const TABLE = [
	{
		id: 'a',
		name: 'A',
		systems: ['Windows', 'macOS'],
		features: { layers: 'yes', tap_hold: null }
	},
	{
		id: 'b',
		name: 'B',
		price: 'Paid once',
		systems: ['Linux'],
		features: { layers: 'partial', tap_hold: 'no' }
	}
];

const OURS = {
	id: 'ours',
	name: 'Ours',
	price: 'Free',
	systems: ['Windows'],
	features: { layers: 'partial', tap_hold: 'yes' },
	details: { layers: ['Not on Android yet.', 'One layer.'], tap_hold: [] }
};

/** Ours stands in the head, which stays in sight, and an answer that is partial opens its reasons. */
async function ourRow() {
	const props = { label: 'Tools', features: ['layers', 'tap_hold'], ours: OURS, entries: TABLE };
	const { out, t } = await on('fr', 'FeatureTable', props);
	assert.deepEqual(classes(only(out, 'section')), ['scroll', 'stuck']);
	const row = elements(only(out, 'thead').inner, 'tr')[1];
	assert.deepEqual(classes(row), ['ours']);
	assert.deepEqual(hrefs(row.inner), ['#ours'], 'its card is on the page');
	assert.deepEqual(texts(row.inner, 'td'), [
		'Windows',
		`${t('compare.table.partial')} Not on Android yet.One layer.`,
		t('compare.table.yes'),
		'Free'
	]);
	const ask = only(row.inner, 'button');
	assert.equal(ask.text, t('compare.table.partial'));
	assert.equal(
		ask.attributes['aria-label'],
		t('compare.table.why', { feature: t('compare.features.layers') })
	);
	assert.ok(
		ask.attributes['aria-label'].toLowerCase().includes(ask.text.toLowerCase()),
		'its name holds the words it shows'
	);
	const note = byAttribute(row.inner, 'ul', 'id', ask.attributes.popovertarget);
	assert.notEqual(note.attributes.popover, undefined, 'the note opens without a script');
	assert.deepEqual(texts(note.inner, 'li'), ['Not on Android yet.', 'One layer.']);
	const guides = { layers: '/ergoptia/features/layers', tap_hold: '/ergoptia/features/holds' };
	const led = await on('fr', 'FeatureTable', { ...props, ours: { ...OURS, guides } });
	const answers = only(led.out, 'thead').inner;
	assert.deepEqual(hrefs(answers), [
		'#ours',
		'/fr/ergoptia/features/layers',
		'/fr/ergoptia/features/holds'
	]);
	const yes = elements(answers, 'a')[2];
	assert.equal(yes.text, t('compare.table.yes'));
	assert.equal(
		yes.attributes['aria-label'],
		t('compare.table.guide', { feature: t('compare.features.tap_hold') })
	);
	const page = await on('fr', 'FeatureTable', { ...props, ours: { ...OURS, page: '/ergopti' } });
	assert.deepEqual(hrefs(only(page.out, 'thead').inner), ['/fr/ergopti'], 'no card: its page');
}

/** Who has what, each name leading to its card. */
async function featureTable() {
	const { out, t } = await on('en', 'FeatureTable', {
		label: 'Tools',
		features: ['layers', 'tap_hold'],
		ours: { ...OURS, details: { layers: [], tap_hold: [] } },
		entries: TABLE
	});
	assert.equal(only(out, 'section').attributes['aria-label'], 'Tools');
	const titles = elements(only(out, 'thead').inner, 'tr')[0].inner;
	assert.deepEqual(texts(titles, 'th'), [
		t('compare.table.name'),
		t('compare.table.systems'),
		t('compare.features.layers'),
		t('compare.features.tap_hold'),
		t('compare.table.price')
	]);
	assert.deepEqual(hrefs(out), ['#ours', '#a', '#b']);
	const rows = elements(only(out, 'tbody').inner, 'tr');
	assert.deepEqual(texts(rows[0].inner, 'td'), [
		'Windows, macOS',
		t('compare.table.yes'),
		'–',
		'–'
	]);
	assert.equal(elements(rows[0].inner, 'abbr').length, 2);
	for (const dash of elements(rows[0].inner, 'abbr'))
		assert.equal(dash.attributes.title, t('compare.table.unknown'));
	assert.deepEqual(elements(rows[0].inner, 'td').map(classes), [[], ['yes'], [], []]);
	assert.deepEqual(texts(rows[1].inner, 'td'), [
		'Linux',
		t('compare.table.partial'),
		t('compare.table.no'),
		'Paid once'
	]);
	assert.deepEqual(elements(rows[1].inner, 'td').map(classes), [[], ['partial'], ['no'], []]);
	assert.equal(elements(out, 'input').length, 0, 'every column has a difference: no box');
	const alike = await on('en', 'FeatureTable', {
		label: 'Tools',
		features: ['layers', 'tap_hold'],
		ours: {
			...OURS,
			features: { layers: 'yes', tap_hold: 'yes' },
			details: { layers: [], tap_hold: [] }
		},
		entries: TABLE.slice(0, 1)
	});
	assert.equal(elements(alike.out, 'input').length, 1);
	const cells = elements(alike.out, 'tr').flatMap(({ inner }) => elements(inner, 'td'));
	assert.ok(cells.filter((cell) => classes(cell).includes('same')).length >= 2);
}

/** Every comparison, the current one marked. */
async function compareNav() {
	const { out, t, navigation } = await on('fr', 'CompareNav', {}, '/compare/editors');
	assert.equal(only(out, 'nav').attributes['aria-label'], t('compare.subnav.label'));
	const links = elements(out, 'a');
	const routes = Object.entries(navigation.COMPARISONS);
	assert.deepEqual(
		links.map((link) => [link.attributes.href, link.text, link.attributes['aria-current']]),
		routes.map(([id, route]) => [
			`/fr${route}`,
			t(`compare.subnav.${id}`),
			id === 'editors' ? 'page' : undefined
		])
	);
}

/** The pieces of a comparison page: what each section is given. */
function sectionStubs() {
	const names = ['CompareNav', 'PageTitle', 'FeatureTable', 'ToolCard', 'Catalogue'];
	return Object.fromEntries(names.map((name) => [`${SITE}/${name}.svelte`, componentStub(name)]));
}

/** The props each stubbed child received, by its name. */
const given = (out, name) =>
	elements(out, 'site-stub')
		.filter((stub) => stub.attributes['data-stub'] === name)
		.map((stub) => JSON.parse(stub.attributes['data-props']));

/** A family: which one for which use, the table, then each tool and where to go. */
async function toolFamily() {
	const tools = [
		{ id: 'x', name: 'X', best: 'For x' },
		{ id: 'y', name: 'Y', best: 'For y', ours: true }
	];
	const props = {
		id: 'editors',
		features: ['layers'],
		tools,
		more: [{ href: '/download', words: 'Get it' }]
	};
	const { out, t } = await on('en', 'ToolFamily', props, '/compare/editors', {
		stubs: sectionStubs()
	});
	assert.deepEqual(given(out, 'PageTitle'), [
		{
			kicker: t('compare.subnav.label'),
			title: t('compare.editors.heading'),
			lead: t('compare.editors.lead')
		}
	]);
	assert.equal(given(out, 'CompareNav').length, 1);
	assert.deepEqual(given(out, 'FeatureTable'), [
		{
			label: t('compare.subnav.editors'),
			features: ['layers'],
			ours: tools[1],
			entries: [tools[0]]
		}
	]);
	assert.deepEqual(given(out, 'ToolCard'), [{ tool: tools[0] }, { tool: tools[1] }]);
	familySections(out, t);
}

/** The three sections of a family, and the links they end with. */
function familySections(out, t) {
	assert.deepEqual(texts(out, 'h2'), [
		t('compare.family.choose.title'),
		t('compare.table.title'),
		t('compare.family.each.title')
	]);
	const lines = texts(out, 'p');
	for (const key of [
		'compare.family.choose.kicker',
		'compare.family.choose.lead',
		'compare.table.kicker',
		'compare.family.table_lead',
		'compare.family.each.kicker',
		'compare.family.each.lead'
	])
		assert.ok(lines.includes(t(key)), key);
	const sections = elements(out, 'section');
	assert.deepEqual(sections.map(classes), [['band'], ['alt', 'band'], ['band']]);
	const links = elements(out, 'a');
	assert.deepEqual(
		links.map((link) => [link.attributes.href, link.text]),
		[
			['#x', 'X'],
			['#y', 'Y'],
			['/download', 'Get it']
		]
	);
	assert.ok(lines.includes('For x') && lines.includes('For y'));
}

/** A comparison of other projects: the table, then what each does better. */
async function compareCatalogue() {
	const entries = [{ id: 'e', name: 'E' }];
	const ours = { id: 'ours', name: 'Ours', route: '/ergopti' };
	const props = { id: 'apps', features: ['layers'], ours, entries };
	const { out, t } = await on('fr', 'CompareCatalogue', props, '/compare/apps', {
		stubs: sectionStubs()
	});
	assert.deepEqual(given(out, 'PageTitle'), [
		{
			kicker: t('compare.subnav.label'),
			title: t('compare.apps.heading'),
			lead: t('compare.apps.lead')
		}
	]);
	assert.equal(given(out, 'CompareNav').length, 1);
	assert.deepEqual(given(out, 'FeatureTable'), [
		{
			label: t('compare.subnav.apps'),
			features: ['layers'],
			ours: { ...ours, page: '/ergopti' },
			entries
		}
	]);
	assert.deepEqual(given(out, 'Catalogue'), [{ entries }]);
	assert.deepEqual(texts(out, 'h2'), [t('compare.table.title'), t('compare.honest.title')]);
	assert.deepEqual(elements(out, 'section').map(classes), [['alt', 'band'], ['band']]);
	const lines = texts(out, 'p');
	for (const key of [
		'compare.table.kicker',
		'compare.table.lead',
		'compare.honest.kicker',
		'compare.honest.lead'
	])
		assert.ok(lines.includes(t(key)), key);
	const parts = [
		{ title: 'Writing', features: ['layers'] },
		{ title: 'Keys', features: ['tap_hold'] }
	];
	const parted = await on('fr', 'CompareCatalogue', { id: 'apps', parts, ours, entries }, '/', {
		stubs: sectionStubs()
	});
	assert.deepEqual(texts(parted.out, 'h3'), ['Writing', 'Keys'], 'a table for each part');
	assert.deepEqual(
		given(parted.out, 'FeatureTable').map(({ label, features }) => [label, features]),
		[
			['Writing', ['layers']],
			['Keys', ['tap_hold']]
		]
	);
}

await run('tool comparison components', async () => {
	await toolCard();
	await ownToolCard();
	await catalogue();
	await featureTable();
	await ourRow();
	await compareNav();
	await toolFamily();
	await compareCatalogue();
});
