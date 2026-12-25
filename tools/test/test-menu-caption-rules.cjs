// tools/test/test-menu-caption-rules.cjs

/**
 * ==============================================================================
 * MODULE: Captions Of The Menu Declarations
 * DESCRIPTION:
 * Which captions a [menu.*] row may declare, on planted menus: counts, prefixes,
 * layouts, inert labels, headers, numbered and native titles, each accepted
 * once, then refused with one field changed, in the words of its rule.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const rules = require('../lib/menu/menu-row-availability.cjs');
const {
	ABSENT,
	AT,
	CONTROLS,
	NO_NAME,
	PLATFORMS,
	RESTRICTED,
	changed,
	each,
	holds,
	template
} = require('./menu-declaration-cases.cjs');

// ==============================
// ======= 1/ Captions =======
// ==============================

const COUNT = {
	type: 'group',
	id: 'x',
	i18n: 'k',
	caption_count_policy: {
		value_getter: 'v',
		present_getter: 'p',
		visibility: { ahk: 'always', hs: 'available', linux: 'positive' },
		style: { ahk: 'space', hs: 'decimal', linux: 'space' },
		format: '%s (%s)',
		maximum: 0
	}
};
const policy = (changes) => ({
	caption_count_policy: changed(COUNT.caption_count_policy, changes)
});
holds(
	template,
	COUNT,
	'menu.m: translated count needs a closed group policy and typed receipt identities',
	[
		{ type: 'command' },
		...each('id', ...NO_NAME),
		...each('i18n', ...NO_NAME),
		...each('caption_count_policy', null, 'x', [], Object.create({ a: 1 })),
		{ caption_count_policy: Object.assign(Object.create({ a: 1 }), COUNT.caption_count_policy) },
		...[
			...['caption_source', 'caption_format', 'caption_getter', 'caption_getters'],
			...['caption_layout', 'caption_joiner', 'caption_count_getter', 'caption_count_format'],
			'label_prefix'
		].map((field) => ({ [field]: 'x' })),
		policy({ more: 1 }),
		policy({ maximum: ABSENT }),
		policy({ maximum: ABSENT, more: 1 }),
		...each('value_getter', '', 3).map(policy),
		...each('present_getter', '', 3).map(policy),
		...each('maximum', -1, 1.5, '1', 2 ** 53).map(policy),
		...each('format', 3, '%s', '%s%s%s', '%s%s%d', '%s%s%', '%s%%s', ...CONTROLS).map(policy),
		...['visibility', 'style'].flatMap((field) => {
			const { ahk, ...others } = COUNT.caption_count_policy[field];
			return each(
				field,
				...[null, 'x', [], others, { ...others, ios: ahk }, { ...others, ahk, ios: ahk }],
				...PLATFORMS.map((platform) => ({ ...others, ahk, [platform]: 'x' }))
			).map(policy);
		}),
		policy(each('style', { ahk: 'always', hs: 'space', linux: 'space' })[0]),
		...[
			{ enumerable: false, value: 'x' },
			{ enumerable: true, get: () => 'v' }
		].map((descriptor) => ({
			caption_count_policy: Object.defineProperty(
				{ ...COUNT.caption_count_policy, value_getter: undefined },
				'value_getter',
				descriptor
			)
		})),
		{ caption_count_policy: { ...COUNT.caption_count_policy, [Symbol('s')]: 1 } }
	]
);
template({ ...COUNT, ...policy({ maximum: Number.MAX_SAFE_INTEGER, format: '%% %s%s' }) });
template({
	...COUNT,
	caption_count_policy: Object.assign(Object.create(null), COUNT.caption_count_policy)
});

const PREFIXED = { type: 'command', id: 'x', i18n: 'k', label_prefix: '' };
template({ ...PREFIXED, label_prefix: '→ é ' });
holds(template, PREFIXED, 'menu.m: literal label_prefix needs a command and plain Unicode', [
	...each('type', 'check', 'group'),
	...each('id', ...NO_NAME),
	...each('i18n', ...NO_NAME),
	...each('label_prefix', 3, undefined, 'a\n', '\x00', '\x1f', '\x7f', '\ud800')
]);

const LAYOUT = {
	type: 'command',
	id: 'x',
	i18n: 'k',
	caption_layout: 'prefix',
	caption_joiner: ': ',
	caption_getter: 'g'
};
for (const type of ['command', 'group', 'label'])
	template({ ...LAYOUT, type, caption_layout: 'suffix', caption_joiner: '' });
holds(template, LAYOUT, 'menu.m: caption layout needs an inert label, literal joiner and getter', [
	...each('type', 'check', 'list'),
	...each('caption_layout', ABSENT, 'around'),
	...each('caption_joiner', ABSENT, 3, 'a\n', '\x00', '\x1f', '\x7f'),
	...each('caption_getter', ...NO_NAME),
	...each('i18n', 'one', 'empty', 'gone')
]);

const LABEL = { type: 'label', id: 'x', i18n: 'k', ...RESTRICTED };
const INERT = `${AT}: inert label needs an identity and caption without behavior metadata`;
holds(template, LABEL, INERT.replace('"x"', '"x"'), [
	...each('i18n', ...NO_NAME),
	...each('unavailable', 'grey', null),
	...each('caption_getter', 'g'),
	{ command: 'c' },
	{ reason_key: 'r' }
]);
for (const id of NO_NAME.slice(0, 2))
	assert.throws(() => template(changed(LABEL, { id })), {
		message: INERT.replace('"x"', '"label"')
	});
for (const i18n of ['one', 'alone']) template({ ...LABEL, i18n, caption_getter: 'g' });
assert.throws(() => template({ ...LABEL, i18n: 'stray', caption_getters: ['a'] }), {
	message: INERT
});
holds(
	template,
	{ ...LABEL, i18n: 'one', caption_getter: 'g' },
	INERT,
	each('i18n', 'k', 'escaped', 'gone', 'empty')
);
holds(template, { ...LABEL, i18n: 'two', caption_getters: ['a', 'b'] }, INERT, [
	...each('i18n', 'k', 'one', 'stray', 'gone', 'escaped'),
	...each('caption_getters', ['a'], ['a', 'b', 'c'], 'ab')
]);
assert.throws(
	() => rules.validateChildTemplates({ m: [{ ...LABEL, i18n: 'one', caption_getter: 'g' }] }),
	{ message: INERT },
	'without a title reader no slot is proved'
);
rules.validateChildTemplates({ m: [LABEL] });

const HEADER = { type: 'section_header', id: 'x', i18n: 'k', platforms: ['hs'] };
const HEADS = `${AT}: section header needs a caption without behavior metadata`;
for (const more of [
	{ unavailable: 'hide' },
	{ unavailable: 'grey', reason_key: 'r' },
	{ i18n: 'one', caption_getter: 'g' }
])
	template({ ...HEADER, ...more });
template(changed(HEADER, { id: ABSENT }));
holds(template, HEADER, HEADS, [
	...each('i18n', ...NO_NAME),
	...each('unavailable', 'no', null),
	...each('reason_key', '', 3),
	{ command: 'c' },
	{ caption_getter: 'g' }
]);
for (const [id, more] of [
	['', {}],
	[ABSENT, { i18n: 'one', caption_getter: 'g' }]
])
	assert.throws(() => template(changed(HEADER, { id, ...more })), {
		message: HEADS.replace('"x"', '"section_header"')
	});
assert.throws(() => template({ ...HEADER, id: 3 }), { message: HEADS.replace('"x"', '"3"') });

const NUMBERED = {
	type: 'command',
	id: 'x',
	i18n: 'numbered',
	caption_format: 'numbered',
	caption_getter: 'g'
};
template({ ...NUMBERED, type: 'group' });
holds(
	template,
	NUMBERED,
	`${AT}: numbered caption needs one named scalar getter and an original {1} command or group format`,
	[
		...each('caption_format', 'x', ''),
		...each('type', 'check', 'list'),
		...each('i18n', ...NO_NAME, 'k', 'one', 'braces', 'control', 'broken', 'gone'),
		...each('caption_getter', ...NO_NAME),
		...['caption_getters', 'caption_source', 'reason_key', 'disabled_reason_key'].map((field) => ({
			[field]: 'x'
		}))
	]
);
assert.throws(() => template(changed(NUMBERED, { id: ABSENT })), /numbered caption needs/);
assert.throws(() => template({ ...NUMBERED, id: 3 }), /numbered caption needs/);

const NATIVE = {
	type: 'group',
	id: 'x',
	caption_source: 'native',
	caption_getter: 'g',
	unavailable: 'hide'
};
template({ ...NATIVE, type: 'check' });
holds(
	template,
	NATIVE,
	`${AT}: native caption needs a record check or group without translation or decoration metadata`,
	[
		...each('caption_source', 'x', null),
		...each('type', 'command', 'list'),
		{ i18n: 'k' },
		...each('caption_getter', ...NO_NAME),
		...['caption_getters', 'reason_key', 'disabled_reason_key'].map((field) => ({ [field]: 'x' })),
		...each('unavailable', ABSENT, 'grey')
	]
);
assert.throws(() => template({ ...NATIVE, id: 3 }), /native caption needs/);
const NATIVE_COUNT = { ...NATIVE, caption_count_getter: 'c', caption_count_format: '%s (%s)' };
holds(
	template,
	NATIVE_COUNT,
	`${AT}: native count captions need a group and two ordered scalar slots`,
	[
		{ type: 'check' },
		...each('caption_count_getter', ...NO_NAME),
		...each('caption_count_format', ABSENT, 3, '%s', '%s%s%s', '%s%s%', ...CONTROLS.slice(0, 4))
	]
);
assert.throws(
	() =>
		template({ type: 'group', id: 'x', caption_count_getter: 'c', caption_count_format: '%s%s' }),
	/native count captions need/
);

const ICON = { type: 'group', id: 'x', i18n: 'k', icon_getter: 'g', platforms: ['ahk'] };
holds(template, ICON, `${AT}: native group icons need an explicit Windows getter`, [
	{ type: 'command' },
	...each('icon_getter', '', 3, null),
	...each('platforms', ABSENT, 'ahk', ['hs'], ['ahk', 'hs'], [])
]);

const GETTERS = { type: 'command', id: 'x', i18n: 'two', caption_getters: ['a', 'b'] };
for (const type of ['check', 'group', 'label']) template({ ...GETTERS, type });
{
	const sparse = Array(2);
	sparse[0] = 'a';
	holds(
		template,
		GETTERS,
		`${AT}: caption_getters needs ordered named values and a translated row identity`,
		[
			...each('type', 'toggle', 'list'),
			...each('i18n', ...NO_NAME, 'k', 'one', 'stray'),
			{ caption_getter: 'g' },
			...each('caption_getters', null, 'ab', [], ['a'], ['a', ''], ['a', 3], sparse),
			...each('caption_getters', Object.assign(['a', 'b'], { more: 1 }))
		]
	);
	assert.throws(() => template(changed(GETTERS, { id: ABSENT })), /caption_getters needs/);
}
const GETTER = { type: 'command', id: 'x', i18n: 'one', caption_getter: 'g' };
for (const type of ['check', 'group', 'label', 'section_header']) template({ ...GETTER, type });
holds(
	template,
	GETTER,
	`${AT}: caption_getter needs a labelled command, check or group identity, or a labelled inert label or section header`,
	[
		...each('type', 'toggle', 'list'),
		...each('caption_getter', '', 3, null),
		...each('i18n', ...NO_NAME)
	]
);
assert.throws(() => template(changed(GETTER, { id: ABSENT })), /caption_getter needs a labelled/);

console.log('menu caption rules: ok');
