// tools/test/mutation/tools/maintainer-live/checks-layout-emulation.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, The Layout To Emulate
 * DESCRIPTION:
 * A scripted tray that ticks the chosen layout, restarts on a choice and types
 * with it, then each way that row can mislead the user.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import products from '../../../../lib/product/products.cjs';
import configKeys from '../../../../lib/_generated/config_keys.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { assertPass, assertVerdict, runCheck } from './lib/expect.cjs';
import layoutIds from './lib/layout-ids.cjs';

const { KEY } = configKeys;
const { ERGOPTI_ID, PLUS_ID } = layoutIds;
const read = (...parts) => JSON.parse(fs.readFileSync(repoPaths.abs(...parts), 'utf8'));
// The drivers show the catalogue with its product placeholders filled.
const LOCALE = products.fillCatalogue(read('i18n', 'data', 'locales', 'en.json'));
const NONE = LOCALE['onboarding.layout.emulated_none'];
const ERGOPTI = LOCALE[`onboarding.layout.emulated_${ERGOPTI_ID}`];
const PLUS = LOCALE[`onboarding.layout.emulated_${PLUS_ID}`];
const OTHERS = LOCALE['menu.layout.emulation_others'];
const SUB = LOCALE['menu.layout.emulated_layout'];
const REGISTRY = read('layouts.registry', 'index.json')
	.layouts.filter((layout) => ![ERGOPTI_ID, PLUS_ID].includes(layout.id))
	.map((layout) => layout.name || layout.id);
const WINDOWS = repoPaths.abs('ergoptia.windows');
const GOLDEN = read('ergoptia.windows', 'tests', 'fixtures', 'ergopti_emulation_golden.json').levels
	.base;
const ERGOPTI_TEXT = ['10', '11', '12', '13'].map((code) => GOLDEN[`SC0${code}`].text).join('');
const ABSENT = 'zz_live_absent';
const CONFIG = 'autohotkey/config.toml';

const OFFERED = [
	{ id: ERGOPTI_ID, label: ERGOPTI },
	{ id: PLUS_ID, label: PLUS },
	...REGISTRY.map((name, index) => ({ id: `r${index}`, label: name }))
];
const toml = (entries) =>
	Object.entries(entries)
		.map(([key, value]) => `"${key.split('.').join('"."')}" = ${value}\n`)
		.join('');
const stored = (variant, extra = {}) => ({
	[KEY.LAYOUT_ERGOPTI_BASE]: true,
	[KEY.LAYOUT_ERGOPTI_ALT_GR]: true,
	[KEY.LAYOUT_ERGOPTI_VARIANT]: `"${variant}"`,
	[KEY.LAYOUT_EMULATED_LAYOUT]: '""',
	...extra
});

/**
 * The tray and the typed text of a driver whose layout row works. `o` bends it.
 * @param {object} [o] fresh (menu captions), offered, tick(selected), answer(label),
 *     reload(label), config(label, default), typed(selected), system, absent rows,
 *     absentKept, errors, skip.
 */
function world(o = {}) {
	let selected = NONE;
	const chosen = [];
	const row = (caption, checked, head) =>
		`Layouts > ${head} > ${caption}${checked ? '  [checked]' : ''}`;
	const menu = () => {
		const names = chosen.length === 0 ? (o.fresh ?? [NONE, OTHERS]) : [NONE, ...chosen, OTHERS];
		const tick = o.tick ? o.tick(selected) : selected;
		const head = `${SUB}: ${selected}`;
		// A native menu keeps two like captions apart with a zero-width space.
		return [
			'Layouts > Other',
			...names.map((name) => row(name === PLUS ? `${name}\u200B` : name, name === tick, head))
		].join(' | ');
	};
	const choose = (label, session) => {
		selected = label;
		if (label !== NONE && !chosen.includes(label)) chosen.push(label);
		const variant = { [ERGOPTI]: ERGOPTI_ID, [PLUS]: PLUS_ID, [NONE]: 'none' }[label];
		session.write(CONFIG, toml(o.config?.(label, stored(variant)) ?? stored(variant)));
		return o.answer?.(label) ?? 'dialog=none';
	};
	return {
		windows: WINDOWS,
		skip: o.skip,
		script: (name) => {
			if (name === 'absent')
				return {
					files: {
						[CONFIG]:
							o.absentKept ?? toml(stored('none', { [KEY.LAYOUT_EMULATED_LAYOUT]: `"${ABSENT}"` }))
					},
					run: {
						rows: o.absentRows ?? `Layouts > ${SUB}: ${ABSENT} (cannot) > ${ABSENT}  [checked]`
					}
				};
			return {
				errors: o.errors,
				quiesce: (pid) => ({ pid: pid + 1, reloaded: o.reload?.(selected) ?? true }),
				run: {
					rows: menu,
					emulation_choices: JSON.stringify(o.offered ?? OFFERED),
					click_confirming: (args, session) => choose(NONE, session),
					emulation_choose: (args, session) =>
						choose(OFFERED.find((one) => one.id === args[0]).label, session),
					edit_value: () =>
						`value=${o.typed?.(selected) ?? (selected === NONE ? 'qwer' : ERGOPTI_TEXT)}`,
					foreground_chars: `chars=${o.system ?? 'q w e r'} hkl=0409`
				}
			};
		}
	};
}
const ID = 'layout-emulation-row';
const offeredNames = OFFERED.map((one) => one.label).join(', ');
const PASS = `${OFFERED.length} layouts offered (${offeredNames}); Ergopti typed "${ERGOPTI_TEXT}", None typed "qwer" like 0409; ${ABSENT} stays named and ticked`;

test('the layout row passes when every choice ticks, restarts and types', async () => {
	await assertPass(ID, world(), PASS);
});

test('the layout row is not judged beside another driver', async () => {
	await assertVerdict(ID, world({ skip: 'busy' }), 'NOT EXECUTED', 'busy');
});

const on = (label, value) => (name) => (name === label ? value : undefined);
const keep = (label, change) => ({
	config: (name, entries) => (name === label ? { ...entries, ...change } : entries)
});
for (const [name, o, detail] of [
	[
		'another fresh menu',
		{ fresh: [NONE, ERGOPTI, OTHERS] },
		`a fresh profile's menu lists ${NONE}, ${ERGOPTI}, ${OTHERS}`
	],
	[
		'a fresh tick elsewhere',
		{ tick: (s) => (s === NONE ? OTHERS : s), fresh: [NONE, OTHERS] },
		`a fresh profile ticks "${OTHERS}"; after choosing ${NONE} the tick is on "${OTHERS}"`
	],
	[
		'a picker out of order',
		{ offered: [OFFERED[1], OFFERED[0], ...OFFERED.slice(2)] },
		`the picker starts ${PLUS}, ${ERGOPTI}`
	],
	[
		'a registry layout missing',
		{ offered: OFFERED.slice(0, -2) },
		`the picker does not list the registry layouts ${REGISTRY.slice(-2).join(', ')}`
	],
	[
		'a dialog',
		{ answer: on(ERGOPTI, 'dialog=Boom') },
		`choosing ${ERGOPTI} showed the dialog "Boom"`
	],
	['no restart', { reload: (s) => s !== PLUS }, `choosing ${PLUS} did not restart the driver`],
	[
		'a stale tick',
		{ tick: (s) => (s === PLUS ? ERGOPTI : s) },
		`after choosing ${PLUS} the tick is on "${ERGOPTI}"`
	],
	[
		'the base layer off',
		keep(ERGOPTI, { [KEY.LAYOUT_ERGOPTI_BASE]: false }),
		'Ergopti stored base false, variant "ergopti"'
	],
	[
		'the AltGr layer off',
		keep(ERGOPTI, { [KEY.LAYOUT_ERGOPTI_ALT_GR]: false }),
		'Ergopti stored base true, variant "ergopti"'
	],
	[
		'another variant',
		keep(ERGOPTI, { [KEY.LAYOUT_ERGOPTI_VARIANT]: '"x"' }),
		'Ergopti stored base true, variant "x"'
	],
	[
		'a wrong typed row',
		{ typed: (s) => (s === NONE ? 'qwer' : 'zzzz') },
		`with Ergopti the top row typed "zzzz", "${ERGOPTI_TEXT}" expected`
	],
	[
		'another plus variant',
		keep(PLUS, { [KEY.LAYOUT_ERGOPTI_VARIANT]: '"ergopti"' }),
		`${PLUS} stored the variant "ergopti"`
	],
	[
		'none keeping a variant',
		keep(NONE, { [KEY.LAYOUT_ERGOPTI_VARIANT]: '"ergopti"' }),
		'None stored variant "ergopti", emulated ""'
	],
	[
		'none keeping a layout',
		keep(NONE, { [KEY.LAYOUT_EMULATED_LAYOUT]: '"r0"' }),
		'None stored variant "none", emulated "r0"'
	],
	[
		'a system dead key',
		{ system: 'q dead e r' },
		'the system layout 0409 has a dead or empty key there: qdeader'
	],
	[
		'a system empty key',
		{ system: 'q none e r' },
		'the system layout 0409 has a dead or empty key there: qnoneer'
	],
	[
		'none typing something else',
		{ system: 'a z e r' },
		'with None the top row typed "qwer", the system layout 0409 types "azer"'
	],
	['an error', { errors: ['[ERROR] l'] }, 'the log holds an error: [ERROR] l'],
	[
		'an absent layout not ticked',
		{ absentRows: `Layouts > ${SUB}: ${ABSENT} > ${NONE}  [checked]` },
		`an absent stored layout ticks "${NONE}", "${ABSENT}" expected`
	],
	[
		'an absent layout not named',
		{ absentRows: `Layouts > ${SUB} > ${ABSENT}  [checked]` },
		`the submenu does not name ${ABSENT}: ${SUB}`
	],
	[
		'an absent layout dropped',
		{ absentKept: toml(stored('none')) },
		'the boot dropped the absent stored layout'
	]
])
	test(`the layout row check fails on ${name}`, async () => {
		await assertVerdict(ID, world(o), 'FAIL', detail);
	});

test('an empty absent menu is reported without failing to report', async () => {
	const { verdict } = await runCheck(ID, world({ absentRows: 'a' }));
	assert.match(verdict.detail, /the submenu does not name zz_live_absent: undefined/);
});
