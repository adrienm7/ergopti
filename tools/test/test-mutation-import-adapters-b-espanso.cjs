// tools/test/test-mutation-import-adapters-b-espanso.cjs

/**
 * ==============================================================================
 * MODULE: Espanso Import Test
 * DESCRIPTION:
 * States what the import makes of Espanso match files: triggers, bodies,
 * options, global and local variables and their date offsets, and which
 * matches it lists or warns about instead of importing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	read,
	scoreOf,
	pairs,
	skips,
	warnings,
	run
} = require('./support/mutation-import-adapters-b.cjs');

const yml = (text, file = 'match/base.yml') => read('espanso', { [file]: text });
/** One match written as JSON, which is YAML too. */
const match = (entry, rest = {}) => yml(JSON.stringify({ ...rest, matches: [entry] }));
const output = (replace, rest) => {
	const result = match({ trigger: ':a', replace }, rest);
	assert.deepEqual(skips(result), [], replace);
	return result.items[0].output;
};
const withVar = (type, params, rest = {}) =>
	match({ trigger: ':a', replace: '{{v}}', vars: [{ name: 'v', type, params }], ...rest });

// ===================================
// ======= 1/ Files ==================
// ===================================

const files = [
	[
		'a yml or yaml file with a matches list is recognized',
		() => {
			for (const file of ['a.yml', 'a.yaml'])
				assert.equal(scoreOf('espanso', { [file]: 'matches:\n  - trigger: x\n' }), 0.95, file);
		}
	],
	[
		'other YAML files and other kinds of files are not',
		() => {
			assert.equal(scoreOf('espanso', { 'a.yml': 'toggle_key: ALT\n' }), 0);
			assert.equal(scoreOf('espanso', { 'a.txt': 'matches:\n' }), 0);
		}
	],
	[
		'the folder and file name are the category, the usual names none',
		() => {
			const text = 'matches:\n  - {trigger: x, replace: y}\n';
			const result = read('espanso', {
				'match/base.yml': text,
				'match/packages/emoji/package.yml': text,
				'match/work/mail.yaml': text,
				'readme.md': text
			});
			assert.deepEqual(
				result.items.map((item) => [item.where, item.category]),
				[
					['match/base.yml#1', []],
					['match/packages/emoji/package.yml#1', ['emoji']],
					['match/work/mail.yaml#1', ['work', 'mail']]
				]
			);
		}
	],
	[
		'a broken file is reported with its line and the others import',
		() => {
			const result = read('espanso', {
				'bad.yml': 'matches:\n  - "open\n',
				'two.yml': 'a: 1\n---\nb: 2\n',
				'ok.yml': 'matches:\n  - {trigger: x, replace: y}\n'
			});
			assert.deepEqual(pairs(result), [['x', 'y']]);
			assert.equal(result.warnings.length, 2);
			assert.match(result.warnings[0].where, /^bad\.yml:\d+$/);
			assert.equal(result.warnings[1].where, 'two.yml');
		}
	],
	['an empty file is no error', () => assert.deepEqual(warnings(yml('')), [])],
	[
		'an entry of matches that is not one is reported',
		() => {
			const result = yml('matches:\n  -\n  - just text\n  - {trigger: x, replace: y}\n');
			assert.deepEqual(pairs(result), [['x', 'y']]);
			assert.deepEqual(warnings(result), [
				['unreadable_entry', 'match/base.yml#1'],
				['unreadable_entry', 'match/base.yml#2']
			]);
		}
	]
];

// ==================================
// ======= 2/ Matches ===============
// ==================================

const matches = [
	[
		'a trigger expands at once, inside a word too',
		() => {
			const item = match({ trigger: ':a', replace: 'b' }).items[0];
			assert.deepEqual([item.flags.is_word, item.flags.auto_expand], [false, true]);
			assert.deepEqual([item.label, item.lookalikes], ['', []]);
		}
	],
	[
		'word, left_word and right_word each wait for a word boundary',
		() => {
			for (const option of ['word', 'left_word', 'right_word']) {
				const flags = match({ trigger: ':a', replace: 'b', [option]: true }).items[0].flags;
				assert.deepEqual([flags.is_word, flags.auto_expand], [true, false], option);
			}
		}
	],
	[
		'each of several triggers imports, with the label',
		() => {
			const result = match({ triggers: [':a', 7], replace: 'b', label: 'Both' });
			assert.deepEqual(pairs(result), [
				[':a', 'b'],
				['7', 'b']
			]);
			assert.deepEqual(
				result.items.map((item) => item.label),
				['Both', 'Both']
			);
		}
	],
	[
		'a match without trigger is listed under its label',
		() => {
			const result = match({ replace: 'b', label: 'Lost' });
			assert.deepEqual(result.items, []);
			assert.deepEqual(skips(result), [['no_trigger', 'Lost', null]]);
		}
	],
	[
		'regex, form and image matches are listed, never imported',
		() => {
			const cases = [
				[{ regex: ':a(\\d)', replace: 'b', label: 'Rx' }, ['regex', 'Rx', null]],
				[{ trigger: ':f', form: 'Name: [[n]]' }, ['form', ':f', null]],
				[{ trigger: ':i', image_path: '/x.png' }, ['image', ':i', null]],
				[{ image_path: '/x.png', label: 'Logo' }, ['image', 'Logo', null]]
			];
			for (const [entry, expected] of cases) {
				const result = match(entry);
				assert.deepEqual(result.items, [], expected[0]);
				assert.deepEqual(skips(result), [expected], expected[0]);
			}
		}
	],
	[
		'html and markdown bodies import as text and say so',
		() => {
			const html = match({ trigger: ':h', html: '<p><b>Bold</b></p>' });
			assert.deepEqual(pairs(html), [[':h', 'Bold']]);
			assert.deepEqual(warnings(html), [['rich_text_flattened', 'match/base.yml#1']]);
			const markdown = match({ trigger: ':m', markdown: '**Bold**' });
			assert.deepEqual(pairs(markdown), [[':m', '**Bold**']]);
			assert.deepEqual(warnings(markdown), [['rich_text_flattened', 'match/base.yml#1']]);
		}
	],
	[
		'a match without a body is listed as empty',
		() => {
			const result = match({ trigger: ':e' });
			assert.deepEqual(skips(result), [['empty_output', ':e', null]]);
			assert.deepEqual(warnings(result), []);
		}
	],
	[
		'case options and app filters are flagged',
		() => {
			for (const option of ['propagate_case', 'uppercase_style'])
				assert.deepEqual(
					match({ trigger: ':a', replace: 'b', [option]: 'yes' }).items[0].lookalikes,
					['case_propagation'],
					option
				);
			for (const option of ['filter_class', 'filter_title', 'filter_exec', 'filter_os'])
				assert.deepEqual(
					match({ trigger: ':a', replace: 'b', [option]: 'x' }).items[0].lookalikes,
					['option_ignored'],
					option
				);
		}
	]
];

// ===================================
// ======= 3/ Variables ==============
// ===================================

const OFFSETS = [
	[31536000, '+1y'],
	[63072000, '+2y'],
	[604800, '+1w'],
	[86400, '+1d'],
	[-86400, '-1d'],
	[7200, '+2h'],
	[120, '+2min'],
	[91, '+91s'],
	[-90, '-90s']
];

const variables = [
	[
		'a date keeps its offset in the largest whole unit',
		() => {
			for (const [offset, written] of OFFSETS) {
				const result = withVar('date', { format: '%Y', offset });
				assert.equal(result.items[0].output, `{date:${written},YYYY}`, String(offset));
			}
			assert.equal(withVar('date', { format: '%Y' }).items[0].output, '{date:YYYY}');
			assert.equal(withVar('date', { format: '%Y', offset: 0 }).items[0].output, '{date:YYYY}');
		}
	],
	[
		'a date without format is answered as %c',
		() => {
			const bare = withVar('date');
			const explicit = withVar('date', { format: '%c' });
			assert.deepEqual([bare.items, skips(bare)], [explicit.items, skips(explicit)]);
		}
	],
	[
		'a date offset that is not whole seconds lists the match and reads the rest',
		() => {
			const result = yml(
				JSON.stringify({
					matches: [
						{
							trigger: ':a',
							replace: '{{v}}',
							vars: [{ name: 'v', type: 'date', params: { format: '%Y', offset: 1.5 } }]
						},
						{ trigger: ':b', replace: 'kept' }
					]
				})
			);
			assert.deepEqual(skips(result), [['unsupported_variable', ':a', '{{v}}']]);
			assert.deepEqual(pairs(result), [[':b', 'kept']]);
		}
	],
	[
		'clipboard, echo and random translate, declared locally or globally',
		() => {
			assert.equal(withVar('clipboard').items[0].output, '{clipboard}');
			assert.equal(withVar('echo', { echo: 'hi' }).items[0].output, 'hi');
			assert.equal(
				withVar('random', { choices: ['a', 'b|c'] }).items[0].output,
				'{choose:a|b\\|c}'
			);
			const globals = {
				global_vars: [null, { type: 'echo' }, { name: 'me', type: 'echo', params: { echo: 'Ada' } }]
			};
			assert.equal(output('{{me}}', globals), 'Ada');
			const local = match(
				{ trigger: ':a', replace: '{{me}}', vars: [null, { name: 'me', type: 'clipboard' }] },
				globals
			);
			assert.equal(local.items[0].output, '{clipboard}');
		}
	],
	[
		'an undeclared {{clipboard}} is the clipboard and $|$ the cursor',
		() => assert.equal(output('a {{ clipboard }} b$|$c'), 'a {clipboard} b{cursor}c')
	],
	[
		'an empty echo leaves nothing to type',
		() => {
			const result = withVar('echo');
			assert.deepEqual(skips(result), [['empty_output', ':a', null]]);
		}
	],
	[
		'what runs or asks is listed with its reason',
		() => {
			const cases = [
				['form', 'form'],
				['choice', 'form'],
				['shell', 'script'],
				['script', 'script'],
				['match', 'nested_snippet'],
				['random', 'unsupported_variable'],
				['weird', 'unsupported_variable']
			];
			for (const [type, code] of cases) {
				const result = withVar(type);
				assert.deepEqual(result.items, [], type);
				assert.deepEqual(skips(result), [[code, ':a', '{{v}}']], type);
			}
		}
	],
	[
		'a field of an unknown variable is a form answer, an undeclared name unsupported',
		() => {
			const field = match({
				trigger: ':a',
				replace: '{{v.name}}',
				vars: [{ name: 'v', type: 'weird' }]
			});
			assert.deepEqual(skips(field), [['form', ':a', '{{v.name}}']]);
			const unknown = match({ trigger: ':a', replace: '{{nobody}}' });
			assert.deepEqual(skips(unknown), [['unsupported_variable', ':a', '{{nobody}}']]);
		}
	]
];

run('Espanso', [...files, ...matches, ...variables]);
