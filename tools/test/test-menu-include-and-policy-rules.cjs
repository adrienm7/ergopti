// tools/test/test-menu-include-and-policy-rules.cjs

/**
 * ==============================================================================
 * MODULE: Includes And Fixed Policies Of The Menu
 * DESCRIPTION:
 * Which section a [menu.*] row may include, when that include may be left out,
 * and what the closed policies of the menu tables must hold, on planted menus:
 * each accepted once, then refused with one field changed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	ABSENT,
	AT,
	BAD_PLATFORMS,
	CONTROLS,
	NO_NAME,
	RESTRICTED,
	changed,
	each,
	holds,
	template,
	templates
} = require('./menu-declaration-cases.cjs');

// ==============================
// ======= 1/ Includes =======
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
assert.throws(
	() => templates({ m: [{ type: 'native_content', id: 'logo', kind: 'image' }] }),
	/completed composition needs one final target/
);

// ==============================
// ======= 2/ Fixed policies =======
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

console.log('menu include and policy rules: ok');
