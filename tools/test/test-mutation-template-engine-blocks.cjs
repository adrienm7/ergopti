// tools/test/test-mutation-template-engine-blocks.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine, Keys, Filters, Blocks and Conditions
 * DESCRIPTION:
 * What the JavaScript template engine parses out of key chords, waits, date
 * offsets, the pipeline of a tag, the repeat and if blocks and the cursor: the
 * whole node, or the whole refusal with its position and name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const {
	page,
	engineWith,
	compile,
	parses,
	nodeOf,
	variable,
	refusesParse
} = require('./lib/mutation-template-engine-harness.cjs');

const chordOf = (keys) => nodeOf(`{key:${keys}}`).chord;
const chord = (key, modifiers = [], count = 1) => ({
	modifiers: new Set(modifiers),
	key,
	count
});

function chords() {
	assert.deepStrictEqual(chordOf('a'), chord('a'));
	assert.deepStrictEqual(chordOf('CTRL+Shift+A'), chord('a', ['ctrl', 'shift']));
	for (const [written, modifier] of Object.entries(page.registry.modifiers))
		assert.deepStrictEqual(chordOf(`${written}+a`), chord('a', [modifier]), written);
	for (const [written, key] of Object.entries(page.registry.key_aliases))
		assert.deepStrictEqual(chordOf(written.toUpperCase()), chord(key), written);
	assert.deepStrictEqual(chordOf('ctrl+control+a'), chord('a', ['ctrl']));
	assert.deepStrictEqual(chordOf('a*1'), chord('a'));
	assert.deepStrictEqual(chordOf('mod+tab*50'), chord('tab', ['mod'], 50));
	refusesParse('{key:a*0}', 'bad_key', 1);
	refusesParse('{key:a*51}', 'bad_key', 1);
	refusesParse('{key:a*}', 'bad_key', 1, 'a*');
	refusesParse('{key:a*x}', 'bad_key', 1, 'a*x');
	refusesParse('{key:a*2x}', 'bad_key', 1, 'a*2x');
	refusesParse('{key:*3}', 'bad_key', 1, '');
	refusesParse('{key:a*2*3}', 'bad_key', 1, 'a*2');
	refusesParse('{key:Nope}', 'bad_key', 1, 'Nope');
	refusesParse('{key:ctrl+}', 'bad_key', 1, '');
	refusesParse('{key:Hyper+a}', 'bad_key', 1, 'Hyper');
	refusesParse('{key:+a}', 'bad_key', 1, '');
	refusesParse('{key:ctrl\\+a}', 'bad_key', 1, 'ctrl\\+a');
}

function durations() {
	const wait = (text) => nodeOf(`{wait:${text}}`).ms;
	assert.strictEqual(wait('1'), 1);
	assert.strictEqual(wait('250ms'), 250);
	assert.strictEqual(wait('2s'), 2000);
	assert.strictEqual(wait('1.5s'), 1500);
	assert.strictEqual(wait('0.0005s'), 1);
	assert.strictEqual(wait('0.0014s'), 1);
	assert.strictEqual(wait('0.0015s'), 2);
	for (const bad of [
		'0',
		'0s',
		'0.0004s',
		'1.',
		'1.s',
		'1.5',
		'1.5ms',
		'.5s',
		'1m',
		's',
		'1 s',
		'1s!',
		'x1'
	])
		refusesParse(`{wait:${bad}}`, 'bad_duration', 1);
}

const dateOf = (argument, name = 'date') => nodeOf(`{${name}:${argument}}`).date;
const styled = (style, offsets = []) => ({ offsets, style });
const tokens = (list, offsets = []) => ({ offsets, tokens: list });

function dateFormats() {
	for (const style of ['short', 'medium', 'long', 'full']) {
		assert.deepStrictEqual(dateOf(style), styled(style));
		assert.deepStrictEqual(dateOf(style, 'datetime'), styled(style, []));
	}
	for (const style of ['short', 'medium'])
		assert.deepStrictEqual(dateOf(style, 'time'), styled(style));
	for (const style of ['long', 'full']) refusesParse(`{time:${style}}`, 'bad_argument', 1, 'time');
	assert.deepStrictEqual(dateOf('DD\\,[x]'), tokens([{ token: 'DD' }, { literal: ',x' }]));
	assert.deepStrictEqual(
		dateOf('+ab'),
		tokens([{ literal: '+' }, { literal: 'a' }, { literal: 'b' }])
	);
	// Only a sign at the start begins an offset.
	for (const literal of ['x+1d', 'xmon-']) assert.strictEqual(dateOf(literal).offsets.length, 0);
	assert.deepStrictEqual(dateOf(',D'), tokens([{ literal: ',' }, { token: 'D' }]));
}

function dateOffsets() {
	const days = (amount) => ({ amount, unit: 'd' });
	assert.deepStrictEqual(dateOf('+7d'), { offsets: [days(7)] });
	assert.deepStrictEqual(dateOf('+7d,'), { offsets: [days(7)] });
	assert.deepStrictEqual(dateOf('-7d,long'), styled('long', [days(-7)]));
	assert.deepStrictEqual(dateOf('+1d,D'), tokens([{ token: 'D' }], [days(1)]));
	assert.deepStrictEqual(dateOf('+1d,D,M').tokens, [
		{ token: 'D' },
		{ literal: ',' },
		{ token: 'M' }
	]);
	for (const unit of page.registry.offset_units)
		assert.deepStrictEqual(dateOf(`+12${unit}`), { offsets: [{ amount: 12, unit }] }, unit);
	page.registry.offset_weekdays.forEach((name, weekday) => {
		assert.deepStrictEqual(dateOf(`+${name}`), { offsets: [{ amount: 1, weekday }] }, name);
		assert.deepStrictEqual(dateOf(`-${name}`), { offsets: [{ amount: -1, weekday }] }, name);
	});
	assert.deepStrictEqual(dateOf('+mon-1w+2min'), {
		offsets: [
			{ amount: 1, weekday: 1 },
			{ amount: -1, unit: 'w' },
			{ amount: 2, unit: 'min' }
		]
	});
	const max = page.registry.limits.offset_amount_max;
	assert.strictEqual(max, 100000);
	assert.strictEqual(dateOf(`+${max}d`).offsets[0].amount, max);
	assert.strictEqual(dateOf('+000001d').offsets[0].amount, 1);
	for (const bad of [`+${max + 1}d`, '+0000001d', '+1x', '+1', '+1dx', '+1d x', '+1d+', '+1d+x'])
		refusesParse(`{date:${bad}}`, 'bad_argument', 1);
}

const filter = (name, extra = {}, sink = false) => ({ name, sink, ...extra });
const filtersOf = (pipeline) => nodeOf(`{user|${pipeline}}`).filters;

function filterArguments() {
	assert.deepStrictEqual(filtersOf('upper|lower'), [filter('upper'), filter('lower')]);
	assert.deepStrictEqual(filtersOf('line:2'), [filter('line', { n: 2 })]);
	for (const [name, low, high] of [
		['line', 1, 999],
		['lines', 1, 999],
		['word', 1, 999],
		['truncate', 1, 9999],
		['number_lines', 0, 99999]
	]) {
		assert.strictEqual(filtersOf(`${name}:${low}`)[0].n, low, name);
		assert.strictEqual(filtersOf(`${name}:${high}`)[0].n, high, name);
		refusesParse(`{user|${name}:${high + 1}}`, 'bad_argument', 1);
		if (low > 0) refusesParse(`{user|${name}:${low - 1}}`, 'bad_argument', 1);
	}
	assert.deepStrictEqual(filtersOf('number_lines'), [filter('number_lines', { n: 1 })]);
	assert.deepStrictEqual(filtersOf('join_lines'), [filter('join_lines', { text: ' ' })]);
	assert.deepStrictEqual(filtersOf('join_lines:'), [filter('join_lines', { text: '' })]);
	assert.deepStrictEqual(filtersOf('bullet_lines'), [filter('bullet_lines', { text: '-' })]);
	assert.deepStrictEqual(filtersOf('sort_lines'), [filter('sort_lines', { text: 'asc' })]);
	assert.deepStrictEqual(filtersOf('sort_lines:desc'), [filter('sort_lines', { text: 'desc' })]);
	assert.deepStrictEqual(filtersOf('quote'), [filter('quote', { text: 'double' })]);
	refusesParse('{user|quote:x}', 'bad_argument', 1, 'quote');
	refusesParse('{user|nope}', 'unknown_filter', 1, 'nope');
	refusesParse('{user|replace\\:a}', 'unknown_filter', 1, 'replace\\:a');
	refusesParse('{user|upper:x}', 'unexpected_argument', 1, 'upper');
	refusesParse('{user|upper:}', 'unexpected_argument', 1, 'upper');
	refusesParse('{user|replace}', 'missing_argument', 1, 'replace');
	refusesParse('{user|prefix}', 'missing_argument', 1, 'prefix');
}

function twoPartFilters() {
	assert.deepStrictEqual(filtersOf('replace:a,'), [filter('replace', { first: 'a', second: '' })]);
	assert.deepStrictEqual(filtersOf('between:,'), [filter('between', { first: '', second: '' })]);
	assert.deepStrictEqual(filtersOf('between:\\n,b'), [
		filter('between', { first: '\n', second: 'b' })
	]);
	for (const bad of ['replace:a', 'replace:,b', 'replace:a,b,c', 'between:a', 'between:a,b,c'])
		refusesParse(`{user|${bad}}`, 'bad_argument', 1, bad.split(':')[0]);
	assert.deepStrictEqual(filtersOf('pad:5'), [filter('pad', { n: 5, text: '0' })]);
	assert.deepStrictEqual(filtersOf('pad:999,😀'), [filter('pad', { n: 999, text: '😀' })]);
	assert.deepStrictEqual(filtersOf('pad:1,\\,'), [filter('pad', { n: 1, text: ',' })]);
	refusesParse('{user|pad:0}', 'bad_argument', 1);
	refusesParse('{user|pad:1000}', 'bad_argument', 1);
	refusesParse('{user|pad:3,ab}', 'bad_argument', 1, 'pad');
	refusesParse('{user|pad:3,}', 'bad_argument', 1, 'pad');
	refusesParse('{user|pad:3,a,b}', 'bad_argument', 1, 'pad');
	assert.deepStrictEqual(filtersOf('paste'), [filter('paste', {}, true)]);
	assert.deepStrictEqual(filtersOf('upper|open'), [filter('upper'), filter('open', {}, true)]);
	refusesParse('{user|paste|upper}', 'bad_argument', 1, 'paste');
	refusesParse('{user|open|paste}', 'bad_argument', 1, 'open');
}

function numberFilterArguments() {
	assert.deepStrictEqual(filtersOf('number'), [filter('number')]);
	assert.deepStrictEqual(filtersOf('number:fr,comma,0'), [
		filter('number', { language: 'fr', mark: 'comma', decimals: 0 })
	]);
	assert.deepStrictEqual(filtersOf('number:10,dot'), [
		filter('number', { decimals: 10, mark: 'dot' })
	]);
	assert.deepStrictEqual(filtersOf('number_words:fr-BE'), [
		filter('number_words', { language: 'fr-BE' })
	]);
	assert.deepStrictEqual(filtersOf('amount_words:en-GB'), [
		filter('amount_words', { language: 'en-GB' })
	]);
	refusesParse('{user|number:11}', 'bad_argument', 1);
	for (const bad of ['fr,en', 'dot,comma', '1,2', 'fr,', 'zz', 'constructor', 'x1'])
		refusesParse(`{user|number:${bad}}`, 'bad_argument', 1, 'number');
	for (const bad of ['2', 'de', 'english'])
		refusesParse(`{user|number_words:${bad}}`, 'bad_argument', 1, 'number_words');
}

function pipelineOwners() {
	for (const template of [
		'{random_choice:a,b|upper}',
		'{get:x|upper}',
		'{date|upper}',
		'{uuid|upper}',
		'{random:1-2|pad:3}'
	])
		assert.strictEqual(nodeOf(template).filters.length, 1, template);
	refusesParse('{wait:5|upper}', 'unexpected_argument', 1, 'wait');
	refusesParse('{key:a|upper}', 'unexpected_argument', 1, 'key');
	refusesParse('{enter|upper}', 'unexpected_argument', 1, 'enter');
	// The raw kinds keep the pipe in their argument.
	assert.strictEqual(nodeOf('{set:a=b|c}').text, 'b|c');
	assert.deepStrictEqual(nodeOf('{choose:a|upper}').options, ['a', 'upper']);
	assert.deepStrictEqual(
		nodeOf('{clipboard_history:2|upper}'),
		variable('clipboard_history', { n: 2 }, 1, [filter('upper')])
	);
}

const condition = (template) => parses(template).nodes[0].condition;
const is = (name, operator = null, value = null) => ({
	subject: variable(name),
	operator,
	value
});

function conditions() {
	assert.deepStrictEqual(condition('{if:user}{/if}'), is('user'));
	assert.deepStrictEqual(condition('{if:user=a=b}{/if}'), is('user', '=', 'a=b'));
	assert.deepStrictEqual(condition('{if:user!=a}{/if}'), is('user', '!=', 'a'));
	assert.deepStrictEqual(condition('{if:user~a\\n}{/if}'), is('user', '~', 'a\n'));
	assert.deepStrictEqual(condition('{if:user=}{/if}'), is('user', '=', ''));
	refusesParse('{if:user!~a}{/if}', 'unknown_variable', 1, 'user!');
	refusesParse('{if:user!}{/if}', 'unknown_variable', 1, 'user!');
	// An operator a backslash protects is part of the value of the filter.
	assert.strictEqual(condition('{if:user|default:\\a=b}{/if}').subject.filters[0].text, '\\a');
	assert.strictEqual(condition('{if:user|default:a\\=b}{/if}').operator, null);
	assert.strictEqual(condition('{if:date}{/if}').subject.name, 'date');
	assert.strictEqual(condition('{if:get:x=1}{/if}').subject.nameArg, 'x');
	refusesParse('{if:enter}{/if}', 'bad_condition', 1, 'enter');
	refusesParse('{if:beep}{/if}', 'bad_condition', 1, 'beep');
	refusesParse('{if:repeat:3}{/if}', 'bad_condition', 1, 'repeat');
	refusesParse('{if:repeat:51}{/if}', 'bad_argument', 1);
	refusesParse('{if:if:x|upper}{/if}', 'bad_condition', 1, 'if');
	refusesParse('{if:user|paste}{/if}', 'bad_condition', 1, 'paste');
	refusesParse('{if:palette:#a}{/if}', 'not_whole_output', 1, 'palette');
}

function blocks() {
	assert.deepStrictEqual(compile('a{repeat:2}b{/repeat}c').nodes, [
		{ t: 'text', s: 'a' },
		{ t: 'repeat', pos: 2, n: 2, body: [{ t: 'text', s: 'b' }] },
		{ t: 'text', s: 'c' }
	]);
	assert.deepStrictEqual(compile('{if:user}y{else}n{/if}z').nodes, [
		{
			t: 'if',
			pos: 1,
			condition: { subject: variable('user'), operator: null, value: null },
			yes: [{ t: 'text', s: 'y' }],
			no: [{ t: 'text', s: 'n' }]
		},
		{ t: 'text', s: 'z' }
	]);
	assert.strictEqual(parses('{repeat:50}{/repeat}').nodes[0].n, 50);
	refusesParse('{repeat:0}{/repeat}', 'bad_argument', 1);
	refusesParse('{repeat:51}{/repeat}', 'bad_argument', 1);
	refusesParse('{repeat}', 'missing_argument', 1, 'repeat');
	refusesParse('{repeat|2}', 'missing_argument', 1, 'repeat');
	refusesParse('{repeat2}', 'missing_argument', 1, 'repeat');
	refusesParse('{if}', 'missing_argument', 1, 'if');
	refusesParse('{repeatx}', 'unknown_variable', 1, 'repeatx');
	refusesParse('{/repeat}', 'unexpected_block_end', 1, '/repeat');
	refusesParse('{/if}', 'unexpected_block_end', 1, '/if');
	refusesParse('{else}', 'unexpected_block_end', 1, 'else');
	refusesParse('{repeat:2}{/if}', 'unexpected_block_end', 11, '/if');
	refusesParse('{if:user}{/repeat}', 'unexpected_block_end', 10, '/repeat');
	refusesParse('{repeat:2}{else}', 'unexpected_block_end', 11, 'else');
	refusesParse('{if:user}{else}{else}', 'unexpected_block_end', 16, 'else');
	refusesParse('{if:user}{/if x}', 'unexpected_argument', 10, '/if');
	refusesParse('{repeat:1}{/repeat:1}', 'unexpected_argument', 11, '/repeat');
	refusesParse('{if:user}{else:1}', 'unexpected_argument', 10, 'else');
	refusesParse('a{repeat:2}b', 'unclosed_block', 2, 'repeat');
	refusesParse('{repeat:2}{if:user}{else}', 'unclosed_block', 11, 'if');
}

function nesting() {
	const max = page.registry.limits.nesting_max;
	assert.strictEqual(max, 4);
	const nest = (count) => '{repeat:1}'.repeat(count) + '{/repeat}'.repeat(count);
	parses(nest(max));
	refusesParse(nest(max + 1), 'nesting_too_deep', 41, 'repeat');
	refusesParse('{repeat:1}'.repeat(max) + '{if:user}', 'nesting_too_deep', 41, 'if');
	// A registry that withholds `if` from a system refuses the block there.
	const variables = page.registry.variables.map((entry) =>
		entry.id === 'if' ? { ...entry, os: { windows: 'no' } } : entry
	);
	const without = engineWith({ variables });
	refusesParse('{if:user}{/if}', 'unavailable_on_os', 1, 'if', { os: 'windows' }, without);
	parses('{if:user}{/if}', { os: 'linux' }, without);
	parses('{if:user}{/if}', undefined, without);
}

function cursor() {
	assert.deepStrictEqual(nodeOf('{cursor}'), variable('cursor'));
	refusesParse('{cursor}a{cursor}', 'duplicate_cursor', 10);
	refusesParse('{if:user}{cursor}{else}{cursor}{/if}', 'duplicate_cursor', 24);
	refusesParse('{repeat:2}{cursor}{/repeat}', 'cursor_not_last', 11, 'cursor');
	refusesParse('{repeat:2}{if:user}{cursor}{/if}{/repeat}', 'cursor_not_last', 20, 'cursor');
	parses('{if:user}{cursor}{/if}{repeat:2}a{/repeat}');
	parses('{cursor}a{type:b}{space}{date}{set:a=1}{if:user}c{/if}{user|upper}');
	for (const [action, name] of [
		['{key:a}', 'key'],
		['{enter}', 'enter'],
		['{tab}', 'tab'],
		['{wait:1}', 'wait'],
		['{sleep:1}', 'sleep'],
		['{paste:a}', 'paste'],
		['{notify:a}', 'notify'],
		['{beep}', 'beep'],
		['{open:http://a}', 'open'],
		['{workflow:a}', 'workflow'],
		['{ask:a}', 'ask'],
		['{click}', 'click'],
		['{user|paste}', 'user'],
		['{user|upper|open}', 'user']
	]) {
		refusesParse(`{cursor}${action}`, 'cursor_not_last', 9, name);
		parses(`${action}{cursor}`);
	}
	refusesParse('{cursor}{repeat:2}{enter}{/repeat}', 'cursor_not_last', 19, 'enter');
	refusesParse('{cursor}{if:user}{else}{tab}{/if}', 'cursor_not_last', 24, 'tab');
}

chords();
durations();
dateFormats();
dateOffsets();
filterArguments();
twoPartFilters();
numberFilterArguments();
pipelineOwners();
conditions();
blocks();
nesting();
cursor();
console.log('template engine keys, filters and blocks: ok');
