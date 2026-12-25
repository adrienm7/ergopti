// tools/test/test-lib-config-template-projection.cjs

/**
 * ==============================================================================
 * MODULE: Config Template Projection Test
 * DESCRIPTION:
 * Merges three planted driver views into the shared template, projects it back on
 * each driver, and refuses every template it cannot read whole.
 *
 * ROOT CAUSE ENCODED:
 * A driver copies its projection to a new user. A key lost in the merge, or taken
 * from another driver, is a wrong default nobody chose.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const projection = require('../lib/features/config-template-projection.cjs');

const row = (key, literal, ...rank) => ({ key, literal, rank });
const table = (header, rank, ...rows) => ({ header, rank, rows });
const views = {
	ahk: [
		table('b', [2], row('same', '1', 1), row('own', '"w"', 3)),
		table('a', [1, 0], row('split', '1', 2), row('both', 'true', 1)),
		table('win', [0])
	],
	hs: [table('a', [1, 0], row('split', '2', 2)), table('b', [2], row('same', '1', 1))],
	linux: [
		table('b.c', [2, 1], row('x-y_1', '[1, 2]', 1)),
		table('b', [1, 0, 5], row('late', '0', 0), row('same', '1', 1)),
		table('a', [9], row('split', '1', 2), row('both', 'true', 1))
	]
};
const shared = projection.renderSharedTemplate(views);
const body = (text) => {
	const lines = text.split('\n');
	const first = lines.findIndex((line) => line.startsWith('['));
	assert.ok(
		lines[first - 1] === '' && lines[first - 2] !== '',
		'the first table follows the banner'
	);
	assert.ok(first > 1 && lines.slice(0, first).every((line) => line === '' || line[0] === '#'));
	return lines.slice(first);
};
const gap = (count) => Array(count).fill('');
const order = (driver, ...headers) => [
	`[platform.${driver}]`,
	'sections = [',
	...headers.map((header) => `\t"${header}",`),
	']'
];
assert.deepEqual(body(shared), [
	'[win]',
	...gap(5),
	'[a]',
	'platform.ahk.both = true',
	'platform.linux.both = true',
	'platform.ahk.split = 1',
	'platform.hs.split = 2',
	'platform.linux.split = 1',
	...gap(5),
	'[b]',
	'platform.linux.late = 0',
	'same = 1',
	'platform.ahk.own = "w"',
	...gap(3),
	'[b.c]',
	'x-y_1 = [1, 2]',
	...gap(3),
	...order('ahk', 'b', 'a', 'win'),
	...gap(3),
	...order('hs', 'a', 'b'),
	...gap(3),
	...order('linux', 'b.c', 'b', 'a'),
	''
]);

for (const [driver, sections] of [
	['ahk', [['b', ['same', '1'], ['own', '"w"']], ['a', ['both', 'true'], ['split', '1']], ['win']]],
	[
		'hs',
		[
			['a', ['split', '2']],
			['b', ['same', '1']]
		]
	],
	[
		'linux',
		[
			['b.c', ['x-y_1', '[1, 2]']],
			['b', ['late', '0'], ['same', '1']],
			['a', ['both', 'true'], ['split', '1']]
		]
	]
]) {
	const expected = sections.map(([header, ...rows]) => ({ header, rows }));
	assert.deepEqual(projection.projectSections(shared, driver), expected, driver);
	assert.equal(
		projection.projectDriverTemplate(shared, driver),
		projection.renderDriverTemplate(driver, expected)
	);
}
const driverText = projection.renderDriverTemplate('hs', [
	{ header: 'a.b', rows: [['k', '1']] },
	{ header: 'c', rows: [] }
]);
assert.deepEqual(body(driverText), ['[a.b]', 'k = 1', ...gap(5), '[c]', '']);
assert.ok(
	driverText.includes('/hs/') && !driverText.includes('/ahk/'),
	'the banner names the driver'
);

// Tables of one rank follow their names, whatever driver lists them first.
const tied = projection.renderSharedTemplate({
	ahk: [table('z', [1]), table('m', [1])],
	hs: [table('a', [1])],
	linux: [table('q', [1, 0])]
});
assert.deepEqual(
	body(tied).filter((line) => /^\[[a-z]\]$/.test(line)),
	['[a]', '[m]', '[z]', '[q]']
);

const ordered = (ahk, hs = [], linux = []) =>
	body(projection.renderSharedTemplate({ ahk, hs, linux })).filter((line) =>
		/^\[[a-z]\]$/.test(line)
	);
for (const [sections, expected] of [
	[[[table('q', [1, 0]), table('z', [1])]], ['[z]', '[q]']],
	[[[table('m', [1]), table('z', [1]), table('a', [1])]], ['[a]', '[m]', '[z]']],
	[
		[[table('x', [3]), table('y', [2])], [table('x', [1])]],
		['[x]', '[y]']
	]
])
	assert.deepEqual(ordered(...sections), expected);

const change = (driver, ...sections) => ({ ...views, [driver]: sections });
for (const [planted, said] of [
	[{ ...views, hs: undefined }, /no config template view for hs/],
	[change('hs', table('a b', [1])), /\[a b\] cannot be projected/],
	[change('hs', table('a.', [1])), /\[a\.\] cannot be projected/],
	[change('hs', table('platform.x', [1])), /\[platform\.x\] cannot be projected/],
	[change('hs', table('platform', [1])), /\[platform\] cannot be projected/],
	[change('hs', table('a', [1], row('a.b', '1', 1))), /key a\.a\.b is not a bare key/],
	[change('hs', table('a', [1], row('split', '1', 3))), /key a\.split has two places/],
	[change('hs', table('a', [1], row('split', '1', 2, 0))), /key a\.split has two places/]
])
	assert.throws(() => projection.renderSharedTemplate(planted), said, String(said));
assert.throws(() => projection.renderDriverTemplate('windows', []), /unknown driver windows/);
assert.throws(() => projection.projectSections(shared, 'windows'), /unknown driver windows/);
for (const header of ['platforms', 'ab.cd'])
	assert.ok(
		projection.renderSharedTemplate(change('hs', table(header, [1]))).includes(`\n[${header}]\n`)
	);

const lists = projection.DRIVERS.map((driver) => order(driver, 'a').join('\n')).join('\n');
const parse = (text) => projection.parseSharedTemplate(`${text}\n${lists}\n`);
assert.deepEqual(
	[...parse('# note\n\n[a]\nk = x = y\nplatform.hs.k = 2').tables],
	[
		[
			'a',
			[
				{ driver: null, key: 'k', literal: 'x = y' },
				{ driver: 'hs', key: 'k', literal: '2' }
			]
		]
	]
);
for (const [text, said] of [
	['k = 1', /line 1: key outside a table/],
	['[a]\n[a]', /line 2: \[a\] appears twice/],
	['[a]\nk=1', /line 2: expected key = value, got k=1/],
	['[a]\n = 1', /line 2: expected key = value/],
	['[a]\n"k" = 1', /line 2: "k" is not a bare key/],
	['[a]\nplatform.ahk.b.c = 1', /line 2: b\.c is not a bare key/],
	['[a]\nplatform.mac.k = 1', /line 2: unknown driver mac/],
	['[a]\n[b]x', /line 2: expected key = value, got \[b\]x/],
	['[a]\n[platform.hs]\nsections = [\nx\t"a",', /line 4: expected a quoted/],
	['[a]\n[platform.hs]\nsections = [\n\t"a",x', /line 4: expected a quoted/],
	['[a]\n[b]', /no driver lists \[b\]/],
	['[platform.mac]', /line 1: unknown driver mac/],
	['[a]\n[platform.hs]\nsections = []', /line 3: expected sections = \[/],
	['[a]\n[platform.hs]\nsections = [\n]', /\[platform\.hs\] appears twice/],
	['[a]\n[platform.hs]\nsections = [\n"a",', /line 4: expected a quoted table name/]
])
	assert.throws(() => parse(text), said, text);
assert.throws(
	() => projection.parseSharedTemplate('[a]\n[platform.hs]\nsections = ['),
	/unterminated/
);
assert.throws(() => projection.parseSharedTemplate('[a]'), /no \[platform\.ahk\] sections/);
assert.throws(
	() => projection.projectSections(lists.replace('"a"', '"gone"') + '\n[a]\n', 'ahk'),
	/ahk lists missing \[gone\]/
);
console.log('[OK] config template projection: each driver gets back its own view, byte for byte.');
