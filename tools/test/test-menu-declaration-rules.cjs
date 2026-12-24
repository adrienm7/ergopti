// tools/test/test-menu-declaration-rules.cjs

/**
 * ==============================================================================
 * MODULE: Rules Of The Menu Declarations
 * DESCRIPTION:
 * What a [menu.*] table may declare, on planted menus: one accepted row per
 * rule, then the same row with one field changed, each refused in the rule's
 * own words. The committed menu breaks no rule, so it shows which rows are
 * accepted and never which are refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const rules = require('../lib/menu-row-availability.cjs');

const PLATFORMS = ['ahk', 'hs', 'linux'];
const ABSENT = Symbol('absent');

/** A row with some fields changed; ABSENT takes a field away. */
const changed = (row, changes) =>
	Object.fromEntries(
		Object.entries({ ...row, ...changes }).filter(([, value]) => value !== ABSENT)
	);

/**
 * Accepts a row, then refuses it with each change, in the same words.
 * @param {(row: object) => void} judge Runs the rule.
 * @param {object} row An accepted row.
 * @param {string} message The refusal.
 * @param {object[]} changes The fields that break the rule, one case each.
 */
function holds(judge, row, message, changes) {
	judge(row);
	for (const change of changes)
		assert.throws(
			() => judge(changed(row, change)),
			{ message },
			JSON.stringify([message, change])
		);
}
/** One change per value of one field. */
const each = (field, ...values) => values.map((value) => ({ [field]: value }));
const NO_NAME = [ABSENT, '', 3];
const BAD_PLATFORMS = [[], 'ahk', ['ahk', 'ahk'], ['ahk', 'ios'], {}];

// ==============================
// ======= 1/ Retired rows =======
// ==============================

assert.deepEqual([...rules.RETIRED_ROW_TYPES], ['dynamic']);
rules.validateNoRetiredRows({ a: [{ type: 'list' }, null, 'dynamic'], b: 'dynamic', c: null });
const RETIRED =
	"'dynamic' rows are retired — declare a 'list' row whose provider supplies row DATA, or a declarative row";
for (const [menu, where] of [
	[{ a: [{}, { type: 'dynamic', id: 'x' }] }, 'menu.a[1] (id "x")'],
	[{ a: { b: [[{ c: { type: 'dynamic' } }]] } }, 'menu.a.b[0][0].c (id "?")'],
	[{ type: 'dynamic', id: 'm' }, 'menu (id "m")']
])
	assert.throws(() => rules.validateNoRetiredRows(menu), { message: `${where}: ${RETIRED}` });

// ==============================
// ======= 2/ Availability =======
// ==============================

const classify = (row, where = 'menu.m row "x"') => rules.classifyMenuRow(row, where);
const AT = 'menu.m row "x"';
for (const row of [null, undefined, 'row', 3, []])
	assert.throws(() => classify(row), { message: `${AT}: a menu row must be a table` });
const HIDDEN = {
	type: 'command',
	id: 'x',
	i18n: 'k',
	platforms: ['ahk', 'hs'],
	unavailable: 'hide'
};
const GREY = { ...HIDDEN, unavailable: 'grey', reason_key: 'r' };
assert.equal(classify({}), 'unclassified');
assert.equal(classify(HIDDEN), 'not-applicable');
assert.equal(classify(GREY), 'not-ported');
assert.equal(classify({ type: 'nope', platforms: ['ios'] }), 'unclassified');
for (const type of [
	...['toggle', 'feature', 'action', 'include', 'label', 'section_header', '---', 'list'],
	...['letter_picker', 'choice', 'native_content']
])
	assert.equal(classify({ type, platforms: ['hs'], unavailable: 'hide' }), 'not-applicable', type);
holds(
	classify,
	HIDDEN,
	`${AT}: unavailable must be "hide" or "grey"`,
	each('unavailable', '', 'no', true, null)
);
holds(
	classify,
	HIDDEN,
	`${AT}: unavailable needs platforms that leave some platform out`,
	each('platforms', ABSENT, ...BAD_PLATFORMS, PLATFORMS)
);
holds(
	classify,
	HIDDEN,
	`${AT}: unavailable needs a known menu row type`,
	each('type', ABSENT, 'dynamic', 'x')
);
holds(classify, HIDDEN, `${AT}: a hidden row carries no reason_key`, each('reason_key', 'r', ''));
holds(classify, GREY, `${AT}: a greyed row needs its reason_key`, each('reason_key', ...NO_NAME));
holds(classify, GREY, `${AT}: a greyed row needs an i18n label`, each('i18n', ...NO_NAME));
for (const type of ['command', 'check', 'group'])
	holds(classify, { ...HIDDEN, type }, `${AT}: unavailable needs a labelled ${type} identity`, [
		...each('id', ...NO_NAME),
		...each('i18n', ...NO_NAME)
	]);
{
	const native = changed(HIDDEN, { i18n: ABSENT, caption_source: 'native', caption_getter: 'g' });
	holds(classify, native, `${AT}: unavailable needs a labelled command identity`, [
		...each('caption_source', ABSENT, 'x'),
		...each('caption_getter', ...NO_NAME),
		...each('i18n', '')
	]);
}

const TOP = 'menu.top_level row "x"';
const top = (row) => classify(row, TOP);
const DISABLED = { type: 'command', id: 'x', i18n: 'k', reason_key: 'r', disabled: true };
holds(top, DISABLED, `${TOP}: a disabled top-level row needs its exact label and reason`, [
	...each('i18n', ...NO_NAME),
	...each('reason_key', ...NO_NAME),
	...each('id', ...NO_NAME, '---'),
	...each('unavailable', 'hide'),
	...each('disabled_when', ['s'])
]);
assert.equal(top({ disabled: false }), 'unclassified');
const GATE = 'disabled is a boolean top-level presentation gate';
holds(top, DISABLED, `${TOP}: ${GATE}`, each('disabled', 'yes', 1, null));
for (const [type, reason] of [
	['command', GATE],
	['section_header', 'section header needs a caption without behavior metadata'],
	['label', 'inert label needs an identity and caption without behavior metadata']
])
	for (const disabled of [true, false])
		assert.throws(() => classify({ ...DISABLED, type, disabled }), { message: `${AT}: ${reason}` });

const STATE = {
	type: 'command',
	id: 'x',
	i18n: 'k',
	disabled_when: ['s'],
	disabled_reason_key: 'r'
};
for (const type of ['command', 'check', 'toggle', 'choice', 'group']) classify({ ...STATE, type });
holds(
	classify,
	STATE,
	`${AT}: disabled_reason_key must name a locale key`,
	each('disabled_reason_key', '', 3, null)
);
holds(
	classify,
	STATE,
	`${AT}: disabled_reason_key is read on command/check/toggle/choice rows or identified labelled groups`,
	each('type', 'list', 'label', ABSENT)
);
holds(classify, STATE, `${AT}: disabled_reason_key needs the disabled_when that greys the row`, [
	...each('disabled_when', ABSENT, [], 's')
]);
holds(classify, STATE, `${AT}: a greyed row needs an i18n label`, each('i18n', ...NO_NAME));
{
	const marked = Object.assign(['s'], { more: 1 });
	const sparse = Array(2);
	sparse[0] = 's';
	holds(
		classify,
		{ ...STATE, type: 'group' },
		`${AT}: a reasoned group needs its identity, i18n label and nonempty disabled_when keys`,
		[
			...each('id', ...NO_NAME),
			...each('i18n', ...NO_NAME),
			...each('disabled_when', ABSENT, [], 's', ['s', ''], ['s', 3], marked, sparse)
		]
	);
}
const PRECISE = { ...STATE, disabled_reasons: [{ when: 'a', reason_key: 'b' }] };
classify({ ...PRECISE, type: 'toggle' });
{
	const message = `${AT}: disabled_reasons refines the disabled_reason_key of a command or toggle row`;
	holds(classify, PRECISE, message, [{ type: 'check' }, { type: 'choice' }]);
	holds(classify, PRECISE, message, each('disabled_reason_key', ABSENT));
}
holds(
	classify,
	PRECISE,
	`${AT}: disabled_reasons must be a nonempty array`,
	each('disabled_reasons', [], {}, 's', null)
);
holds(
	classify,
	PRECISE,
	`${AT}: each disabled_reasons entry is exactly { when, reason_key } with nonempty names`,
	[
		...[null, 's', ['when', 'reason_key'], {}, { when: 'a' }, { when: 'a', reason: 'b' }],
		...[
			{ when: '', reason_key: 'b' },
			{ when: 3, reason_key: 'b' }
		],
		...[
			{ when: 'a', reason_key: '' },
			{ when: 'a', reason_key: 3 }
		],
		{ when: 'a', reason_key: 'b', more: 1 }
	].map((entry) => ({ disabled_reasons: [{ when: 'a', reason_key: 'b' }, entry] }))
);

// ==============================
// ======= 3/ Category switch =======
// ==============================

const validate = (menu) => rules.validateMenuAvailability(menu);
/** The rule over one menu: a row judged among others. */
const among =
	(...others) =>
	(row) =>
		validate({ title: 'text', m: [...others, null, row] });
const SWITCH = { type: 'toggle', id: 'x', submenu_off_reason_key: 'r' };
const OFF_CHOICE = { ...SWITCH, type: 'choice', submenu_off_value: 0 };
holds(
	among(),
	SWITCH,
	`${AT}: submenu_off_reason_key must name a locale key`,
	each('submenu_off_reason_key', '', 3, null)
);
holds(among(), SWITCH, `${AT}: an enable row is a toggle, or a choice with its off value`, [
	{ submenu_off_value: 'off' },
	{ type: 'command' },
	{ type: 'check', submenu_off_value: 'off' }
]);
holds(among(), OFF_CHOICE, `${AT}: submenu_off_value must be one of the row's choices`, [
	...each('submenu_off_value', ABSENT),
	...each('choices', [], [{ value: '0' }, { value: 1 }])
]);
among()({ ...OFF_CHOICE, choices: [{ value: 1 }, { value: 0 }] });
holds(
	among(),
	SWITCH,
	`${AT}: the enable row is live already`,
	each('readable_when_off', true, false)
);
assert.throws(() => among(SWITCH)(SWITCH), { message: 'menu.m: a menu has one enable row' });
validate({ m: [SWITCH], n: [SWITCH] });

const READER = { type: 'command', id: 'x', readable_when_off: true };
const READS = `${AT}: readable_when_off is true on a command row of a gated menu`;
holds(among(SWITCH), READER, READS, [
	{ type: 'check' },
	...each('readable_when_off', false, 'yes', 1)
]);
assert.throws(() => among()(READER), { message: READS });
holds(
	among(SWITCH),
	READER,
	`${AT}: a reader row cannot also grey on state`,
	each('disabled_when', ['s'], [])
);
const FREE = { type: 'group', id: 'x', independent_of_category: true };
const FREES = `${AT}: independent_of_category is true on a row of a gated menu`;
among(SWITCH)({ ...FREE, type: 'command' });
holds(among(SWITCH), FREE, FREES, each('independent_of_category', false, 'yes', 1));
assert.throws(() => among()(FREE), { message: FREES });
holds(
	among(SWITCH),
	FREE,
	`${AT}: independent_of_category is for a group or a command`,
	each('type', 'check', 'list')
);
assert.throws(() => among(SWITCH)({ ...READER, ...FREE, type: 'command' }), {
	message: `${AT}: independent_of_category is live already`
});
assert.throws(() => among()({ ...OFF_CHOICE, ...FREE, type: 'choice' }), {
	message: `${AT}: independent_of_category is for a group or a command`
});

// ==============================
// ======= 4/ Capabilities =======
// ==============================

const CAPABILITY = { reason_key: 'r', platforms: ['hs', 'linux'] };
const NEEDS = { type: 'toggle', id: 'x', requires: ['cap'] };
const withCapability = (capability) => validate({ capabilities: { cap: capability }, m: [NEEDS] });
holds(
	withCapability,
	CAPABILITY,
	'menu.capabilities.cap: a capability declares exactly reason_key and platforms',
	[...each('reason_key', ABSENT), ...each('platforms', ABSENT), { more: 1 }]
);
assert.throws(() => withCapability(null), /declares exactly reason_key and platforms$/);
holds(
	withCapability,
	CAPABILITY,
	'menu.capabilities.cap: reason_key must name a locale key',
	each('reason_key', '', 3)
);
withCapability({ ...CAPABILITY, platforms: PLATFORMS });
holds(
	withCapability,
	CAPABILITY,
	'menu.capabilities.cap: platforms is a nonempty list of ahk, hs, linux',
	each('platforms', ...BAD_PLATFORMS)
);
for (const capabilities of ['x', [], 3])
	assert.throws(() => validate({ capabilities }), {
		message: 'menu.capabilities is a table of capabilities by name'
	});
for (const name of ['Cap', '1cap', '_cap', 'my-cap', 'capA', '9 cap'])
	assert.throws(() => validate({ capabilities: { [name]: CAPABILITY }, m: [] }), {
		message: `menu.capabilities.${name}: a capability name is snake_case`
	});
validate({ capabilities: { a_1: CAPABILITY }, m: [{ ...NEEDS, requires: ['a_1'] }] });
assert.throws(() => validate({ capabilities: { cap: CAPABILITY }, m: [] }), {
	message: 'menu.capabilities.cap: no feature requires it'
});

/** Judges a row in a menu whose capabilities another menu requires. */
const capable = (row) =>
	validate({
		capabilities: { cap: CAPABILITY, other: CAPABILITY },
		n: [{ ...NEEDS, requires: ['cap', 'other'] }],
		m: [null, row]
	});
const BAD_NAMES = {
	'is a nonempty list of capability names': [[], 'cap', {}, null],
	'names a capability twice': [['cap', 'cap']],
	'names "toString", which [menu.capabilities] does not declare': [['cap', 'toString']],
	'names "3", which [menu.capabilities] does not declare': [[3]]
};
const FIXES = { type: 'command', id: 'x', fixes: ['cap'], platforms: ['hs'] };
for (const [field, row] of [
	['requires', NEEDS],
	['fixes', FIXES]
])
	for (const [reason, values] of Object.entries(BAD_NAMES))
		holds(capable, row, `${AT}: ${field} ${reason}`, each(field, ...values));
holds(
	capable,
	NEEDS,
	`${AT}: requires is declared on a menu's toggle row`,
	each('type', 'command', 'group')
);
holds(
	capable,
	FIXES,
	`${AT}: only a command row fixes a capability`,
	each('type', 'toggle', 'group')
);
holds(
	capable,
	FIXES,
	`${AT}: a row fixing "cap" is drawn only where it is probed`,
	each('platforms', ABSENT, ['ahk'], ['hs', 'ahk'])
);
assert.throws(
	() => validate({ capabilities: { cap: CAPABILITY }, m: [NEEDS, { ...NEEDS, id: 'y' }] }),
	{ message: 'menu.m: a menu declares its requirements once' }
);
for (const [row, name] of [
	[{ path: 'p', i18n: 'k', type: 'group' }, 'p'],
	[{ i18n: 'k', type: 'group' }, 'k'],
	[{ type: 'group' }, 'group']
]) {
	assert.throws(
		() => capable({ ...row, requires: ['cap'] }),
		new RegExp(`^Error: menu\\.m row "${name}": `)
	);
	assert.throws(
		() => among()({ ...row, unavailable: 'no' }),
		new RegExp(`^Error: menu\\.m row "${name}": `)
	);
}
assert.throws(() => validate({ m: [{ type: 'dynamic' }, SWITCH, SWITCH] }), /retired/);

// ==============================
// ======= 5/ Native frames =======
// ==============================

const FRAME = [
	{ type: 'native_content', id: 'logo', kind: 'image' },
	{ type: '---', after: 'logo' },
	{ type: 'native_content', id: 'rows', kind: 'rows', target: true }
];
const frame = (rows) => rules.validateNativeCompositions({ m: rows, n: [{ type: 'x' }], o: 'x' });
frame(FRAME);
/** Judges one row of the frame at an index. */
const inFrame = (index) => (row) => frame(FRAME.map((own, at) => (at === index ? row : own)));
const SLOT = (index) => `menu.m completed-native row ${index}`;
for (const kind of ['boundary', 'command', 'rows']) inFrame(0)({ ...FRAME[0], kind });
holds(
	inFrame(0),
	FRAME[0],
	`${SLOT(0)}: completed content needs a unique identity without behavior fields`,
	[
		{ i18n: 'k' },
		...each('id', ...NO_NAME),
		...each('kind', ABSENT, 'x'),
		{ target: true },
		{ target: false },
		{ kind: 'rows', target: false },
		...each('unavailable', 'grey', null)
	]
);
assert.throws(() => inFrame(2)({ ...FRAME[2], id: 'logo' }), {
	message: `${SLOT(2)}: completed content needs a unique identity without behavior fields`
});
const RESTRICTED = { platforms: ['hs'], unavailable: 'hide' };
holds(
	inFrame(0),
	{ ...FRAME[0], platforms: ['hs'] },
	`${SLOT(0)}: completed content needs native platform tokens`,
	each('platforms', ...BAD_PLATFORMS)
);
holds(
	inFrame(0),
	{ ...FRAME[0], ...RESTRICTED },
	`${SLOT(0)}: hide requires a genuinely restricted native owner`,
	each('platforms', ABSENT, PLATFORMS)
);
for (const rows of [
	[FRAME[0], FRAME[2], { ...FRAME[0], id: 'late' }],
	[FRAME[2], { ...FRAME[2], id: 'second' }]
])
	assert.throws(() => frame(rows), /: one final completed slot owns the target$/);
assert.throws(() => frame([FRAME[0]]), {
	message: 'menu.m: completed composition needs one final target'
});
holds(inFrame(1), FRAME[1], `${SLOT(1)}: boundary names a preceding completed slot`, [
	{ id: 'x' },
	...each('after', ...NO_NAME, 'rows', 'gone')
]);
holds(
	inFrame(1),
	{ ...FRAME[1], platforms: ['hs'] },
	`${SLOT(1)}: boundary needs native platform tokens`,
	each('platforms', ...BAD_PLATFORMS)
);
holds(
	inFrame(1),
	{ ...FRAME[1], ...RESTRICTED },
	`${SLOT(1)}: boundary hide requires a genuinely restricted owner`,
	[...each('platforms', ABSENT, PLATFORMS), ...each('unavailable', 'grey', null)]
);
for (const row of [null, 'x', []])
	assert.throws(() => inFrame(1)(row), {
		message: `${SLOT(1)}: a physical declaration must be a table`
	});
assert.throws(() => inFrame(1)({ type: 'label', id: 'x' }), {
	message: `${SLOT(1)}: a completed frame admits only content and conditional boundaries`
});

// ==============================
// ======= 6/ Captions =======
// ==============================

const TITLES = {
	k: 'Name',
	one: 'Name %s',
	alone: '%s',
	two: '%s of %s, 100 %%',
	escaped: '100 %%s',
	stray: '%s at 5 %',
	numbered: 'Name {1}, {1} 5 %',
	braces: 'Name {1} {2}',
	control: 'Name {1}\n',
	broken: 'Name {1}\ud800',
	empty: ''
};
/** Judges child templates; the title of an unknown key throws, as the reader does. */
const templates = (menu) =>
	rules.validateChildTemplates(menu, (key) => {
		if (!Object.hasOwn(TITLES, key)) throw new Error(`no ${key}`);
		return TITLES[key];
	});
const template = (row) => templates({ title: 'x', n: [{ type: 'command', id: 'y' }], m: [row] });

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
const CONTROLS = ['a%s%s\n', '\x00%s%s', '%s%s\x1f', '%s\x7f%s', '%s%s\ud800'];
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

// ==============================
// ======= 7/ Includes =======
// ==============================

const INCLUDE = { type: 'include', section: 'n' };
const INCLUDES = 'menu.m row "include"';
template({ ...INCLUDE, row_id: 'y', present_when: 'g' });
for (const section of [ABSENT, 'gone', 'title', 3])
	assert.throws(() => template(changed(INCLUDE, { section })), {
		message: `${INCLUDES}: include needs an existing menu section`
	});
for (const field of ['platforms', 'i18n', 'unavailable'])
	assert.throws(() => template({ ...INCLUDE, [field]: 'x' }), {
		message: `${INCLUDES}: include only composes an existing section`
	});
for (const row_id of ['', 3, 'gone'])
	assert.throws(() => template({ ...INCLUDE, row_id }), {
		message: `${INCLUDES}: include row_id needs one exact direct declared identity`
	});
assert.throws(
	() =>
		templates({
			n: [
				{ type: 'command', id: 'y' },
				{ type: 'check', id: 'y' }
			],
			m: [{ ...INCLUDE, row_id: 'y' }]
		}),
	/one exact direct declared identity/
);
for (const present_when of ['', 3, null])
	assert.throws(() => template({ ...INCLUDE, present_when }), {
		message: `${INCLUDES}: include present_when needs a named boolean getter`
	});
assert.throws(() => template({ type: 'command', id: 'x', on_refusal: 'omit_presentation' }), {
	message: `${AT}: on_refusal belongs to an inert presentation include`
});

/** Whether an include may be left out when its target is refused. */
function omits(rows, include = {}, others = {}) {
	const own = { ...INCLUDE, on_refusal: 'omit_presentation', ...include };
	const menu = { m: [own], n: rows, ...others };
	try {
		templates(menu);
		return true;
	} catch (error) {
		assert.equal(
			error.message,
			`${INCLUDES}: omission requires an exclusively inert presentation target`
		);
		return false;
	}
}
const INERT_LABEL = { type: 'label', id: 'y', i18n: 'k' };
const INERT_HEADER = { type: 'section_header', i18n: 'k' };
const LINE = { type: '---' };
const OMITTED = [
	[INERT_LABEL],
	[LINE, INERT_HEADER, INERT_LABEL],
	[{ ...INERT_HEADER, id: 'y' }],
	[{ ...LINE, ...RESTRICTED }],
	[{ ...INERT_LABEL, ...RESTRICTED }],
	[{ ...INERT_HEADER, ...RESTRICTED }],
	[{ ...INERT_HEADER, platforms: ['hs'], unavailable: 'grey', reason_key: 'r' }],
	[{ ...INERT_HEADER, reason_key: 'r' }]
];
for (const rows of OMITTED) assert.equal(omits(rows), true, JSON.stringify(rows));
const KEPT = [
	[],
	...[null, 'x', []].map((row) => [row]),
	[LINE, { type: 'command', id: 'y', i18n: 'k' }],
	[{ ...LINE, id: 'y' }],
	...each('unavailable', 'grey', 'no').flatMap((more) => [
		[{ ...LINE, ...more }],
		[{ ...INERT_LABEL, ...more }]
	]),
	[{ ...INERT_HEADER, unavailable: 'no' }],
	[{ ...INERT_HEADER, unavailable: 'grey' }],
	[{ ...INERT_HEADER, ...RESTRICTED, reason_key: 'r' }],
	...each('reason_key', '', 3).map((more) => [{ ...INERT_HEADER, ...more }]),
	[{ ...INERT_LABEL, reason_key: 'r' }],
	[{ ...INERT_LABEL, command: 'c' }],
	...NO_NAME.map((i18n) => [changed(INERT_LABEL, { i18n })]),
	...NO_NAME.map((id) => [changed(INERT_LABEL, { id })]),
	...['', 3].map((id) => [{ ...INERT_HEADER, id }]),
	...BAD_PLATFORMS.map((platforms) => [{ ...LINE, platforms }])
];
for (const rows of KEPT) assert.equal(omits(rows), false, JSON.stringify(rows));
assert.equal(omits([INERT_LABEL], { on_refusal: 'other' }), false);
assert.equal(omits([INERT_LABEL], { row_id: 'y' }), true);
assert.equal(omits([INERT_LABEL, INERT_LABEL], { row_id: 'y' }), false);
assert.equal(omits([INERT_LABEL], { row_id: 'z' }), false);
{
	const inner = { type: 'include', section: 'o' };
	assert.equal(omits([inner], {}, { o: [INERT_LABEL] }), true);
	assert.equal(omits([inner, inner], {}, { o: [INERT_LABEL] }), true, 'a section may serve twice');
	assert.equal(omits([{ ...inner, row_id: 'y' }], {}, { o: [INERT_LABEL] }), true);
	assert.equal(omits([inner], {}, { o: [{ type: 'command', id: 'y' }] }), false);
	assert.equal(omits([{ ...inner, row_id: 'z' }], {}, { o: [INERT_LABEL] }), false);
	assert.equal(omits([{ ...inner, present_when: 'g' }], {}, { o: [INERT_LABEL] }), false);
	assert.equal(omits([inner], {}, { o: [{ type: 'include', section: 'n' }] }), false, 'a cycle');
}
for (const [menu, key] of [
	[{ a: [{ type: 'include', section: 'a' }] }, 'a'],
	[{ a: [{ type: 'include', section: 'b' }], b: [{ type: 'include', section: 'a' }] }, 'a']
])
	assert.throws(() => templates(menu), {
		message: `menu.${key}: cyclic child-template include`
	});
templates({
	a: [
		{ type: 'include', section: 'b' },
		{ type: 'include', section: 'c' }
	],
	b: [{ type: 'include', section: 'c' }],
	c: [LINE]
});
assert.throws(() => templates({ m: [FRAME[0]] }), /completed composition needs one final target/);

// ==============================
// ======= 8/ Fixed policies =======
// ==============================

/** Judges one named policy of the menu tables. */
const named = (name) => (value) => templates({ [name]: value });
const OWNED = {
	kind: 'owned_native_menu',
	platform: 'ahk',
	program: [
		'admit_markers',
		'allocate_owned_menu',
		'observe_native_builder',
		'place_observed_result'
	],
	result_frame: 'f',
	append_outcomes: ['failed', 'empty', 'missing']
};
const [first, second, third, fourth] = OWNED.program;
holds(
	named('shortcut_extension_construction_ahk'),
	OWNED,
	'menu.shortcut_extension_construction_ahk needs the finite owned Menu program and original observed placement domain',
	[
		{ more: 1 },
		...Object.keys(OWNED).flatMap((field) => [{ [field]: ABSENT }, { [field]: ABSENT, more: 1 }]),
		{ kind: 'x' },
		{ platform: 'hs' },
		...each(
			'program',
			...['x', [], [first, second, third], [first, second, third, 'x'], [...OWNED.program, 'x']],
			...[
				[second, first, third, fourth],
				[first, third, second, fourth]
			],
			...[
				[first, second, fourth, third],
				[first, second, third, third]
			]
		),
		...each('result_frame', '', 3),
		...each('append_outcomes', 'failed', ['failed', 'failed'], ['x'])
	]
);
named('shortcut_extension_construction_ahk')({ ...OWNED, append_outcomes: [] });
const FILE = { format: '%s: %s' };
holds(
	named('hotstring_personal_file_caption'),
	FILE,
	'menu.hotstring_personal_file_caption needs one literal format and two scalar slots',
	[
		{ more: 1 },
		{ format: ABSENT },
		{ format: ABSENT, more: 1 },
		...each('format', 3, '%s', '%s%s%s', ...CONTROLS)
	]
);
const FOLDER = { positive_format: '%s (%s)', nonpositive_format: '%s' };
holds(
	named('hotstring_personal_folder_caption'),
	FOLDER,
	'menu.hotstring_personal_folder_caption needs exact positive two-slot and nonpositive one-slot formats',
	[
		{ more: 1 },
		{ positive_format: ABSENT },
		{ positive_format: ABSENT, more: 1 },
		...each('positive_format', 3, '%s', ...CONTROLS),
		...each('nonpositive_format', 3, '', '%s%s', '%s\n', '%s\ud800')
	]
);
for (const name of [
	...['shortcut_extension_construction_ahk', 'hotstring_personal_file_caption'],
	'hotstring_personal_folder_caption'
])
	for (const value of [null, 'x', [], undefined])
		assert.throws(() => named(name)(value), new RegExp(`^Error: menu\\.${name} needs `));

console.log('menu declaration rules: ok');
