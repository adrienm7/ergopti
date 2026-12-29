// tools/test/test-site-readers.cjs

/**
 * ==============================================================================
 * MODULE: Readers Of The Site's Content
 * DESCRIPTION:
 * What the site takes from a README, a changelog, a translated README and the
 * doc comments of a Lua module, each on planted text. The generated content is
 * compared with a fresh run elsewhere, so a reader that drops a line would
 * agree with itself there; here every expected value is written by hand.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { readmeParts, changelogReleases, luaApi, recipes } = require('../lib/site/site-content.cjs');
const translation = require('../lib/modules/readme-translation.cjs');

const text = (...lines) => lines.join('\n');

// ==============================
// ======= 1/ READMEs =======
// ==============================

assert.deepEqual(
	readmeParts(
		text(
			'<!-- a/README.md -->',
			'  <!-- another -->  ',
			'#  The title  ',
			'',
			'First.',
			'<!-- kept -->',
			'# Not a second title',
			'',
			'```',
			'plain',
			'```',
			'##No section',
			'##   One  ',
			'',
			'Body.',
			'### Below',
			'~~~c++',
			'```',
			'# code',
			'## code',
			'~~~',
			'End.',
			'',
			'## Two',
			'``` x-y',
			'```'
		),
		'a'
	),
	{
		title: 'The title',
		summary: text(
			'First.',
			'<!-- kept -->',
			'# Not a second title',
			'',
			'```',
			'plain',
			'```',
			'##No section'
		),
		sections: [
			{
				heading: 'One',
				markdown: text('Body.', '### Below', '~~~c++', '```', '# code', '## code', '~~~', 'End.')
			},
			{ heading: 'Two', markdown: text('``` x-y', '```') }
		],
		examples: [
			{ section: '', language: 'text', code: 'plain' },
			{ section: 'One', language: 'c++', code: text('```', '# code', '## code') },
			{ section: 'Two', language: 'x-y', code: '' }
		]
	}
);
assert.deepEqual(readmeParts('# T\r\n\r\nA.\r\nB.\r\n\r\n## S\r\nC.\r\n', 'a'), {
	title: 'T',
	summary: 'A.\nB.',
	sections: [{ heading: 'S', markdown: 'C.' }],
	examples: []
});
assert.equal(
	readmeParts('# T\n```js title\na\n```js\nb\n```', 'a').examples[0].code,
	'b',
	'a line that says more than a language opens no fence'
);
assert.equal(readmeParts('# T\n ```js\n', 'a').summary, '```js', 'an indented fence is text');
assert.equal(
	readmeParts('before <!-- a -->\n<!-- b --> after\n# T', 'a').summary,
	'before <!-- a -->\n<!-- b --> after',
	'only a line that is a comment and nothing else is left out'
);
assert.equal(readmeParts('# T\n```js  \na\n```', 'a').examples[0].code, 'a');
assert.deepEqual(readmeParts('# T\n```js!', 'a').examples, []);
assert.throws(() => readmeParts('# T\n```js\na\n~~~', 'a/R'), {
	message: 'a/R: unterminated code fence'
});
assert.throws(() => readmeParts('```\n# T\n```\n#T', 'a/R'), { message: 'a/R: no « # » title' });

// ==============================
// ======= 2/ Changelogs =======
// ==============================

const release = (version, date, ...entries) => ({ version, date, entries });
assert.deepEqual(
	changelogReleases(
		text(
			'# Changes',
			'- before any release',
			'  nor this',
			'',
			'## Unreleased',
			'  no entry to continue',
			'- One',
			'  continued  ',
			'\tand again',
			'',
			'* Two',
			'-Not an entry',
			'text - no entry',
			'```',
			'## 9.9.9 in code',
			'  code',
			'```',
			'- Three',
			'### Kept as text',
			'## v1.2.10 - 2026-12-01',
			'## 1.2.0-beta.1 (2026-11-30)  ',
			'## 1.1.0 — 2026-10-02',
			'## 1.0.0',
			'-   Old',
			'## 0.9.0  (2026-01-02)'
		),
		'C'
	),
	[
		release('Unreleased', null, 'One continued and again', 'Two', 'Three'),
		release('v1.2.10', '2026-12-01'),
		release('1.2.0-beta.1', '2026-11-30'),
		release('1.1.0', '2026-10-02'),
		release('1.0.0', null, 'Old'),
		release('0.9.0', '2026-01-02')
	]
);
assert.deepEqual(changelogReleases('## 1.0.0\r\n- A\r\n  b\r\n', 'C'), [
	release('1.0.0', null, 'A b')
]);
assert.deepEqual(changelogReleases('## 12.34.56 (2026-12-01)', 'C'), [
	release('12.34.56', '2026-12-01')
]);
for (const heading of [
	'## Notes',
	'## ## 1.0.0',
	'##  1.0.0',
	'## 1.0',
	'## 1.0.0 soon',
	'## 1.0.0 (26-12-01)',
	'## 1.0.0 (2026-12-01) soon',
	'## 1.0.0(2026-12-01)',
	'## 1.0.0-',
	'## Unreleased 1.0.0'
])
	assert.throws(() => changelogReleases(heading, 'a/C'), {
		message: `a/C: « ${heading} » names no release`
	});

// ==============================
// ======= 3/ Lua modules =======
// ==============================

const item = (name, signature, extra = {}) => ({
	name,
	kind: 'function',
	signature,
	description: '',
	params: [],
	returns: null,
	throws: [],
	deprecated: false,
	source: 'm.lua',
	...extra
});
const param = (name, type, description) => ({ name, type, optional: false, description });
assert.deepEqual(
	luaApi(
		text(
			'--- Not of this function.',
			'',
			'  --- Does a.',
			'---   indented',
			'---@param  first string  The first.',
			'--- @param opts.x? number',
			'--- @return  boolean  Whether.',
			'--- @see b',
			'--- Ends.',
			'function  M.do_it2 (first,   opts )',
			'end',
			'-- A plain comment.',
			'function Class:method() return 1 end',
			'local function hidden() end',
			'x = function M.no() end',
			'function plain() end',
			'function M.last(',
			'\ta,',
			'\tb',
			')',
			'--- @return nil',
			'function M.quiet() end',
			'local x = 1 --- A note on x.',
			'---',
			'--- Reads --- twice, not @param a b, nor @return c.',
			'--- @param a  string  The a.',
			'function M.quoted() end'
		),
		'm.lua'
	),
	{
		style: 'lua',
		items: [
			item('do_it2', 'do_it2(first, opts)', {
				description: 'Does a.\n  indented\nEnds.',
				params: [param('first', 'string', 'The first.'), param('opts.x', 'number', '')],
				returns: { type: 'boolean', description: 'Whether.' }
			}),
			item('method', 'method()'),
			item('quiet', 'quiet()', { returns: { type: 'nil', description: '' } }),
			item('quoted', 'quoted()', {
				description: 'Reads --- twice, not @param a b, nor @return c.',
				params: [param('a', 'string', 'The a.')]
			})
		]
	}
);
assert.deepEqual(
	luaApi('--- A.\r\n--- @param a string The a.\r\nfunction M.a(a) end\r\n', 'm.lua').items,
	[item('a', 'a(a)', { description: 'A.', params: [param('a', 'string', 'The a.')] })]
);

// ==============================
// ======= 4/ Translated READMEs =======
// ==============================

const english = readmeParts(
	text('# X', '', 'What', 'it', 'is.', ' ', 'More, in English.', '', '## Use', 'So.') +
		text('', '## Competitors', 'A table.', '## End', 'Done.'),
	'README.md'
);
const print = (heading, markdown) => translation.printOf({ heading, markdown });
assert.equal(
	print('Use', 'So.'),
	createHash('sha256').update('Use\nSo.').digest('hex').slice(0, 12),
	'twelve hexadecimal characters of the heading and the text'
);
assert.notEqual(print('Use', 'So!'), print('Use', 'So.'));
assert.notEqual(print('User', 'So.'), print('Use', 'So.'));
const french = text(
	'# X',
	'',
	`<!-- translates: ${print('', 'What\nit\nis.')} -->`,
	'',
	'Ce  que',
	'c’est.',
	'',
	'## Usage',
	'<!-- translates: 0a -->',
	'Ainsi.',
	'<!-- translates: 0b -->',
	'',
	'## Fin',
	'Fini. <!-- translates: 0c -->'
);
assert.deepEqual(translation.pairReadme(english, french, 'README.fr.md'), [
	{
		english: { heading: '', markdown: 'What\nit\nis.' },
		translated: { heading: '', markdown: 'Ce  que\nc’est.', print: print('', 'What\nit\nis.') }
	},
	{
		english: { heading: 'Use', markdown: 'So.' },
		translated: {
			heading: 'Usage',
			markdown: 'Ainsi.\n<!-- translates: 0b -->',
			print: '0a'
		}
	},
	{
		english: { heading: 'End', markdown: 'Done.' },
		translated: { heading: 'Fin', markdown: 'Fini. <!-- translates: 0c -->', print: null }
	}
]);
assert.deepEqual(translation.translatedReadme(english, french, 'README.fr.md'), {
	description: 'Ce que c’est.',
	sections: [
		{ heading: 'Usage', markdown: 'Ainsi.\n<!-- translates: 0b -->' },
		{ heading: 'Fin', markdown: 'Fini. <!-- translates: 0c -->' }
	]
});
assert.throws(() => translation.pairReadme(english, '# X\n\nA.\n\n## Usage\nB.', 'README.fr.md'), {
	message: 'README.fr.md: 1 sections, where README.md has 2 to translate'
});
assert.equal(translation.GENERATED, 'Competitors');
// Each print follows its own part, whatever the page held before.
const prints = translation
	.pairReadme(english, french, 'README.fr.md')
	.map((part) => translation.printOf(part.english));
const page = (...marks) =>
	marks.map((mark, i) => `${i === 0 ? '# X' : `## H${i}`}\n\n${mark}\n\nMot ${i}.\n`).join('\n');
const marked = (list) => page(...list.map((print) => `<!-- translates: ${print} -->`));
assert.equal(
	translation.stampReadme(english, marked(['0', 'abc9', 'f']), 'README.fr.md'),
	marked(prints)
);
assert.throws(
	() =>
		translation.stampReadme(english, page('<!-- translates: 0 -->', 'A.', 'B.'), 'README.fr.md'),
	{ message: 'README.fr.md: 1 prints, where README.md has 3 parts' }
);
assert.throws(() => translation.stampReadme(english, page('A.', 'B.', 'C.'), 'README.fr.md'), {
	message: 'README.fr.md: 0 prints, where README.md has 3 parts'
});

// The recipes: those the index lists, in its order.
{
	const texts = {
		'how/README.md':
			'# How\n\n- [Second](b-2.md): two.\n- [First](a.md): one.\n  - [Not](c.md)\nsee [d](d.md)\n',
		'how/b-2.md': '# Two\n\nDo it.\n\n## Then\n\nMore.\n',
		'how/a.md': '# One\n\nShort.\n'
	};
	const read = (rel) => texts[rel] ?? null;
	assert.deepEqual(recipes('how', read), [
		{
			name: 'b-2',
			source: 'how/b-2.md',
			title: 'Two',
			summary: 'Do it.',
			sections: [{ heading: 'Then', markdown: 'More.' }]
		},
		{ name: 'a', source: 'how/a.md', title: 'One', summary: 'Short.', sections: [] }
	]);
	assert.throws(() => recipes('none', read), { message: 'none/README.md: lists no recipe' });
	delete texts['how/a.md'];
	assert.throws(() => recipes('how', read), { message: 'how/a.md: missing' });
}

console.log('site readers: ok');
