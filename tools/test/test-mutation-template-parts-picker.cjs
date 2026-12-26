// tools/test/test-mutation-template-parts-picker.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Picker Behavior
 * DESCRIPTION:
 * What the picker model (hotstring_template_picker.js) answers: the items of its
 * catalogue, the search, the insertion range, the did-you-mean and the refusal
 * in words. Its previews and key chords are in the -preview test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const { loadScript } = require('./lib/mutation-template-parts-load.cjs');
const { loadTemplatePage } = require('./lib/hotstring-template-scripts.cjs');

const PICKER = loadScript('hotstring_template_picker.js', 'HOTSTRING_TEMPLATE_PICKER');
const page = loadTemplatePage();
const plain = (value) => JSON.parse(JSON.stringify(value));
const registry = plain(page.registry);
const engine = page.Template.create(page.registry);
const model = PICKER.create(registry, engine);
assert.ok(Object.isFrozen(PICKER) && Object.isFrozen(model));

const itemsOf = (target, os) => target.catalogue(os).flatMap((group) => group.items);
const find = (items, kind, id) => items.find((entry) => entry.kind === kind && entry.id === id);

/** One item of each kind, field by field. */
function catalogueItems() {
	const groups = model.catalogue('linux');
	assert.deepStrictEqual(
		groups.map((group) => group.id),
		registry.families
	);
	assert.deepStrictEqual(
		groups.find((group) => group.id === 'filters').items.map((entry) => entry.id),
		registry.filters.map((filter) => filter.id)
	);
	const items = itemsOf(model, 'linux');
	assert.deepStrictEqual(plain(find(items, 'variable', 'date')), {
		kind: 'variable',
		id: 'date',
		family: 'time',
		syntax: registry.variables.find((entry) => entry.id === 'date').syntax,
		insert: '{date:YYYY-MM-DD}',
		select: 'YYYY-MM-DD',
		example: '{date:DD/MM/YYYY}',
		preview: '01/12/2026',
		availability: 'yes',
		reason: null,
		helpKey: 'hotstring_template.var.date',
		permission: 'none'
	});
	const url = find(items, 'variable', 'url');
	assert.deepStrictEqual(
		[url.availability, url.reason, url.permission, url.select],
		['partial', 'browser_only', 'automation', null]
	);
	const click = find(items, 'variable', 'click');
	assert.deepStrictEqual(
		[click.availability, click.reason, click.preview],
		['no', 'deferred', null]
	);
	assert.deepStrictEqual(plain(find(items, 'filter', 'upper')), {
		kind: 'filter',
		id: 'upper',
		family: 'filters',
		syntax: '|upper',
		insert: '|upper',
		select: null,
		example: '{clipboard|upper}',
		preview: 'HTTPS://DOCS.GOOGLE.COM/SPREADSHEETS/D/1ABC-DEF_123/EDIT#GID=0',
		availability: 'yes',
		reason: null,
		helpKey: 'hotstring_template.filter.upper',
		permission: 'none'
	});
	assert.deepStrictEqual(plain(find(items, 'example', 'date_stamp')), {
		kind: 'example',
		id: 'date_stamp',
		family: 'examples',
		syntax: '{date:YYYY-MM-DD}',
		insert: '{date:YYYY-MM-DD}',
		select: null,
		example: '{date:YYYY-MM-DD}',
		preview: '2026-12-01',
		availability: 'yes',
		reason: null,
		helpKey: 'hotstring_template.example.date_stamp',
		permission: 'none'
	});
}

/** A system without executor offers nothing; a variable without the system neither. */
function availability() {
	const pending = PICKER.create(
		{ ...registry, pending_executors: { linux: 'soon' } },
		engine,
		'en'
	);
	for (const entry of itemsOf(pending, 'linux'))
		assert.deepStrictEqual([entry.availability, entry.reason], ['no', 'soon'], entry.id);
	assert.strictEqual(find(itemsOf(pending, 'macos'), 'filter', 'upper').availability, 'yes');
	const bare = { ...registry };
	delete bare.pending_executors;
	const without = PICKER.create(bare, engine);
	assert.strictEqual(find(itemsOf(without, 'linux'), 'variable', 'date').availability, 'yes');
	const date = registry.variables.find((entry) => entry.id === 'date');
	const unsupported = PICKER.create(
		{ ...registry, variables: [{ ...date, os: {} }], filters: [], examples: [] },
		engine
	);
	assert.strictEqual(find(itemsOf(unsupported, 'linux'), 'variable', 'date').availability, 'no');
}

/** The search over names, syntax and translated help. */
function search() {
	const groups = model.catalogue('linux');
	const help = { 'hotstring_template.filter.upper': 'CAPITALS only' };
	const translate = (key) => help[key] || '';
	const ids = (query) =>
		model
			.search(groups, query, translate)
			.flatMap((group) => group.items.map((entry) => `${entry.kind}:${entry.id}`));
	assert.strictEqual(model.search(groups, '', translate), groups);
	assert.strictEqual(model.search(groups, ' \t ', translate), groups);
	assert.deepStrictEqual(ids('  capitals  '), ['filter:upper']);
	assert.deepStrictEqual(ids('upper |upper capitals'), ['filter:upper']);
	assert.deepStrictEqual(ids('upper|upper'), []);
	assert.deepStrictEqual(ids('|UPPER'), ['filter:upper', 'example:upper_selection']);
	assert.deepStrictEqual(ids('upperx'), []);
	assert.deepStrictEqual(
		model.search(groups, 'capitals', translate).map((group) => group.id),
		['filters'],
		'empty groups are left out'
	);
}

/** The text to insert and what to select in it. */
function insertion() {
	const range = (insert, select) => plain(model.insertionOf({ insert, select }));
	assert.deepStrictEqual(range('{a:bc}', 'bc'), { text: '{a:bc}', from: 3, to: 5 });
	assert.deepStrictEqual(range('abc', 'a'), { text: 'abc', from: 0, to: 1 });
	assert.deepStrictEqual(range('abc', null), { text: 'abc', from: 3, to: 3 });
	assert.deepStrictEqual(range('anull', null), { text: 'anull', from: 5, to: 5 });
	assert.deepStrictEqual(range('abc', 'zz'), { text: 'abc', from: 3, to: 3 });
}

/** A picker over a registry that only holds these names. */
const named = (variables, filters = []) =>
	PICKER.create(
		{
			...registry,
			variables: variables.map((id) => ({ id })),
			filters: filters.map((id) => ({ id }))
		},
		engine
	);

/** The edit distance, by its definition. */
function distanceOf(a, b, memo = new Map()) {
	if (!a.length || !b.length) return a.length + b.length;
	const key = `${a}/${b}`;
	if (!memo.has(key))
		memo.set(
			key,
			Math.min(
				distanceOf(a.slice(1), b, memo) + 1,
				distanceOf(a, b.slice(1), memo) + 1,
				distanceOf(a.slice(1), b.slice(1), memo) + (a[0] === b[0] ? 0 : 1)
			)
		);
	return memo.get(key);
}

/** The closest name: two edits at most, a prefix counting as one. */
function didYouMean() {
	const words = [''];
	for (let index = 0; words[index].length < 4; index++)
		for (const letter of 'abc') words.push(words[index] + letter);
	for (const id of ['abc', 'cab', 'a', 'bbbb', 'abcabc']) {
		const single = named([id]);
		for (const name of words.slice(1)) {
			const prefix = id.startsWith(name) || name.startsWith(id);
			const expected = prefix || distanceOf(name, id) <= 2 ? id : null;
			assert.strictEqual(single.suggest(name, 'variable'), expected, `${name} against ${id}`);
		}
	}
	const two = named(['abx', 'aby'], ['zzz']);
	assert.strictEqual(two.suggest('abz', 'variable'), 'abx', 'the first of two equals');
	assert.strictEqual(named(['azz', 'abc']).suggest('abd', 'variable'), 'abc', 'the nearer one');
	assert.strictEqual(two.suggest('zzy', 'filter'), 'zzz');
	assert.strictEqual(two.suggest('zzz', 'variable'), null);
	assert.strictEqual(named(['abcdefgh', 'abd']).suggest('abc', 'variable'), 'abcdefgh');
	assert.strictEqual(named(['ABCD']).suggest('ABCDEF', 'variable'), 'ABCD');
	assert.strictEqual(named(['abcd']).suggest('ABCD', 'variable'), 'abcd');
	assert.strictEqual(named(['abc']).suggest('', 'variable'), null);
	assert.strictEqual(named(['abc']).suggest(undefined, 'variable'), null);
}

/** The verdict on a template and its sentence. */
function refusals() {
	assert.deepStrictEqual(model.validate('{clipboard}', 'linux'), { ok: true });
	assert.deepStrictEqual(model.validate('x {clipbord}', 'linux'), {
		ok: false,
		reason: 'unknown_variable',
		pos: 3,
		name: 'clipbord',
		suggestion: 'clipboard'
	});
	const filter = model.validate('{clipboard|uper}', 'linux');
	assert.deepStrictEqual([filter.reason, filter.suggestion], ['unknown_filter', 'upper']);
	// Another refusal proposes nothing, though its name is a known one.
	const argument = model.validate('{enter:x}', 'linux');
	assert.deepStrictEqual(
		[argument.reason, argument.name, argument.suggestion],
		['unexpected_argument', 'enter', null]
	);
	assert.strictEqual(model.validate('{click}', 'linux').reason, 'unavailable_on_os');

	const texts = {
		'hotstring_template.refusal.both': '[%1] at [%2]',
		'hotstring_template.did_you_mean': 'Maybe %1?'
	};
	const t = (key) => texts[key] || `missing ${key}`;
	const say = (refusal) => model.describeRefusal({ reason: 'both', ...refusal }, t);
	assert.strictEqual(say({ name: 'x', pos: 0 }), '[x] at [0]');
	assert.strictEqual(say({}), '[] at []');
	assert.strictEqual(say({ name: 'x', pos: 7, suggestion: 'y' }), '[x] at [7] Maybe y?');
	assert.strictEqual(say({ name: 'x', pos: 7, suggestion: null }), '[x] at [7]');
}

catalogueItems();
availability();
search();
insertion();
didYouMean();
refusals();
console.log('template picker: catalogue, search, insertion, did-you-mean and refusals hold');
