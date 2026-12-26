// tools/test/test-menu-declaration-edges.cjs

/**
 * ==============================================================================
 * MODULE: Edges Of The Menu Declarations
 * DESCRIPTION:
 * Values that only just break a [menu.*] rule: an empty or non-text name, a
 * list dressed as a table, one field too many in a closed policy, a program
 * that repeats or forgets a stage. Each is refused by the rule that owns it,
 * named by its message.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const rules = require('../lib/menu/menu-row-availability.cjs');
const { AT, holds, templates } = require('./menu-declaration-cases.cjs');

const each = (field, ...values) => values.map((value) => ({ [field]: value }));
/** A formatter that answers the same title whatever key it is asked. */
const titled = (title) => (menu) => rules.validateChildTemplates(menu, () => title);
const inMenu = (validate, others) => (row) => validate({ ...others, m: [row] });

// ==============================
// ======= 1/ Reasons and formats =======
// ==============================

const REASONED = {
	type: 'command',
	id: 'x',
	i18n: 'k',
	disabled_when: ['s'],
	disabled_reason_key: 'r',
	disabled_reasons: [{ when: 'a', reason_key: 'b' }]
};
for (const entry of [
	Object.assign([], { when: 'a', reason_key: 'b' }),
	Object.assign(() => {}, { when: 'a', reason_key: 'b' })
])
	assert.throws(() => rules.classifyMenuRow({ ...REASONED, disabled_reasons: [entry] }, AT), {
		message: `${AT}: each disabled_reasons entry is exactly { when, reason_key } with nonempty names`
	});

const FOLDER = { positive_format: '%s %s', nonpositive_format: '%s' };
const folder = (policy) => templates({ hotstring_personal_folder_caption: policy });
holds(
	folder,
	FOLDER,
	'menu.hotstring_personal_folder_caption needs exact positive two-slot and nonpositive one-slot formats',
	each('nonpositive_format', '%d', '%', '%s %d')
);

// A table only: a function stripped to look like one is still not a table.
const arrow = Object.assign(() => {}, { format: '%s %s' });
Object.setPrototypeOf(arrow, Object.prototype);
delete arrow.length;
delete arrow.name;
assert.deepEqual(Reflect.ownKeys(arrow), ['format'], 'only the format is left');
for (const policy of [null, undefined, 'x', arrow])
	assert.throws(() => templates({ hotstring_personal_file_caption: policy }), {
		message: 'menu.hotstring_personal_file_caption needs one literal format and two scalar slots'
	});

// ==============================
// ======= 2/ The translated count =======
// ==============================

const POLICY = {
	value_getter: 'v',
	present_getter: 'p',
	visibility: { ahk: 'always', hs: 'available', linux: 'positive' },
	style: { ahk: 'space', hs: 'decimal', linux: 'space' },
	format: '%s (%s)',
	maximum: 0
};
const counted = (policy) =>
	templates({ m: [{ type: 'group', id: 'g', i18n: 'k', caption_count_policy: policy }] });
holds(
	counted,
	POLICY,
	'menu.m: translated count needs a closed group policy and typed receipt identities',
	[
		{ more: 1 },
		...each('maximum', undefined),
		...each('style', undefined, { ...POLICY.style, ios: 'space' }, { ahk: 'space', hs: 'space' })
	]
);
assert.throws(() => counted(null), /translated count needs/);

// ==============================
// ======= 3/ The owned construction program =======
// ==============================

const STAGES = [
	'admit_markers',
	'allocate_owned_menu',
	'observe_native_builder',
	'place_observed_result'
];
const [admit, allocate, observe, place] = STAGES;
const RECIPE = {
	kind: 'owned_native_menu',
	platform: 'ahk',
	program: STAGES,
	result_frame: 'f',
	append_outcomes: ['failed']
};
holds(
	(recipe) => templates({ shortcut_extension_construction_ahk: recipe }),
	RECIPE,
	'menu.shortcut_extension_construction_ahk needs the finite owned Menu program and original observed placement domain',
	each(
		'program',
		[...STAGES, place],
		[allocate, observe, place, place],
		['x', allocate, observe, place],
		[...STAGES, 'x'],
		Object.assign({ length: 4 }, STAGES)
	)
);

// ==============================
// ======= 4/ Titles and included presentation =======
// ==============================

const LABEL = { type: 'label', id: 'x', i18n: 'k' };
const INERT = `menu.m: caption layout needs an inert label, literal joiner and getter`;
const LABELLED = 'inert label needs an identity and caption without behavior metadata';
const refusedLabel = (title, row) =>
	assert.throws(() => titled(title)({ m: [{ ...LABEL, ...row }] }), {
		message: `menu.m row "x": ${LABELLED}`
	});
// A title that is not text holds no slot, whatever it contains.
refusedLabel(['%', 's'], { caption_getter: 'g' });
refusedLabel(42, { caption_getters: [] });
// A label is judged by the label's own rule, a command by the layout's.
const LAYOUT = { caption_layout: 'prefix', caption_joiner: ' ', caption_getter: 'g' };
refusedLabel('Name %s', LAYOUT);
assert.throws(() => titled('Name %s')({ m: [{ ...LABEL, ...LAYOUT, type: 'command' }] }), {
	message: INERT
});

const OMIT = { type: 'include', section: 't', on_refusal: 'omit_presentation' };
const omitting = (target, more = {}) => templates({ m: [OMIT], t: target, ...more });
const OMITTED = /omission requires an exclusively inert presentation target/;
omitting([{ type: '---' }]);
for (const row of [
	null,
	Object.assign([], { type: '---' }),
	Object.assign(() => {}, { type: '---' })
])
	assert.throws(() => omitting([row]), OMITTED, String(row));
for (const [section, more] of [
	[3, { 3: [{ type: '---' }] }],
	['', { '': [{ type: '---' }] }]
])
	assert.throws(() => omitting([{ type: 'include', section }], more), OMITTED, String(section));
for (const id of ['', 3])
	assert.throws(
		() => templates({ m: [{ type: 'include', section: 't', row_id: id }], t: [{ type: 'x', id }] }),
		/include row_id needs one exact direct declared identity/,
		`row_id ${JSON.stringify(id)}`
	);
assert.throws(
	() => templates({ m: [{ type: 'section_header', i18n: 'k', caption_getter: 'g' }] }),
	/section header needs a caption without behavior metadata/
);

// ==============================
// ======= 5/ Caption metadata =======
// ==============================

const NUMBERED = {
	type: 'command',
	id: 'x',
	i18n: 'k',
	caption_getter: 'g',
	caption_format: 'numbered'
};
const SPLIT = { caption_layout: 'prefix', caption_joiner: ' ' };
/** Refuses each change of an accepted row in the words the changed row is named by. */
function refusesEach(validate, row, reason, changes) {
	validate(row);
	for (const change of changes) {
		const changedRow = { ...row, ...change };
		assert.throws(
			() => validate(changedRow),
			{ message: `menu.m row "${changedRow.id || changedRow.type}"${reason}` },
			JSON.stringify(change)
		);
	}
}
const NAMES = [...each('id', ''), ...each('i18n', '', 3)];
refusesEach(
	inMenu(titled('{1}')),
	NUMBERED,
	': numbered caption needs one named scalar getter and an original {1} command or group format',
	[...NAMES, SPLIT]
);
refusesEach(
	inMenu(titled('%s')),
	{ type: 'command', id: 'x', i18n: 'k', caption_getters: ['g'] },
	': caption_getters needs ordered named values and a translated row identity',
	NAMES
);
refusesEach(
	inMenu(titled('Name')),
	{
		type: 'group',
		id: 'x',
		caption_source: 'native',
		caption_getter: 'g',
		unavailable: 'hide',
		platforms: ['ahk']
	},
	': native caption needs a record check or group without translation or decoration metadata',
	[...each('id', ''), SPLIT]
);
assert.throws(
	() => templates({ m: [{ type: 'command', id: '', i18n: 'k', caption_getter: 'g' }] }),
	{ message: /: caption_getter needs a labelled command, check or group identity/ }
);

console.log('menu declaration edges: ok');
