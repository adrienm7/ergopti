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
const rules = require('../lib/menu/menu-row-availability.cjs');
const {
	ABSENT,
	AT,
	BAD_PLATFORMS,
	NO_NAME,
	PLATFORMS,
	RESTRICTED,
	changed,
	each,
	holds
} = require('./menu-declaration-cases.cjs');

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
holds(classify, GREY, `${AT}: a grayed row needs its reason_key`, each('reason_key', ...NO_NAME));
holds(classify, GREY, `${AT}: a grayed row needs an i18n label`, each('i18n', ...NO_NAME));
for (const type of ['command', 'check', 'group'])
	holds(classify, { ...HIDDEN, type }, `${AT}: unavailable needs a labeled ${type} identity`, [
		...each('id', ...NO_NAME),
		...each('i18n', ...NO_NAME)
	]);
{
	const native = changed(HIDDEN, { i18n: ABSENT, caption_source: 'native', caption_getter: 'g' });
	holds(classify, native, `${AT}: unavailable needs a labeled command identity`, [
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
	`${AT}: disabled_reason_key is read on command/check/toggle/choice rows or identified labeled groups`,
	each('type', 'list', 'label', ABSENT)
);
holds(classify, STATE, `${AT}: disabled_reason_key needs the disabled_when that grays the row`, [
	...each('disabled_when', ABSENT, [], 's')
]);
holds(classify, STATE, `${AT}: a grayed row needs an i18n label`, each('i18n', ...NO_NAME));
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
	`${AT}: a reader row cannot also gray on state`,
	each('disabled_when', ['s'], [])
);
const CLICKED = { type: 'check', id: 'x', click_only: true };
holds(among(), CLICKED, `${AT}: click_only is true on a switch`, [
	{ type: 'command' },
	{ type: 'choice' },
	...each('click_only', false, 'yes', 1)
]);
assert.throws(() => validate({ m: [{ type: 'group', path: 'a.b', click_only: true }] }), {
	message: 'menu.m row "a.b": click_only is true on a switch'
});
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

console.log('menu declaration rules: ok');
