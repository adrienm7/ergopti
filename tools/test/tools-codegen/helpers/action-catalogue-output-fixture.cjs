// tools/test/tools-codegen/helpers/action-catalogue-output-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Action Catalogue Codegen, Generated Catalogues
 * DESCRIPTION:
 * What each driver receives from codegen-action-catalogue.cjs: its filtered
 * actions, the picker order with empty headings dropped, the macOS tap-hold
 * spellings, the Linux slots, the shared Lua data, the availability table, and
 * the exact text in Lua and AutoHotkey. The command line runs in a throwaway
 * tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const toml = require('smol-toml');
const catalogue = require('../../../codegen/actions/codegen-action-catalogue.cjs');
const { makeTree } = require('./script-tree-catalogue.cjs');

const { generate, generateShared, generateAvailability, buildModel, parseRegistry } = catalogue;

// ==========================================
// ==========================================
// ======= 1/ Fixture =======================
// ==========================================
// ==========================================

const NOT_AHK = 'platform_reason.not_on_windows';

const NOT_HS = 'platform_reason.not_on_macos';

const NOT_LINUX = 'platform_reason.not_on_linux';

const hsOnly = (extra = {}) => ({
	platform: 'hs',
	reason_ahk: NOT_AHK,
	reason_linux: NOT_LINUX,
	...extra
});

const pcOnly = (extra = {}) => ({ platform: 'ahk,linux', reason_hs: NOT_HS, ...extra });

/** A registry with one row of every shape the renderers print. */
function fixture() {
	return {
		sg_actions: {
			copy: { platform: 'all', confirm: true, parameter: 'key', requires_hs: ['ai:on'] },
			_modifier_chords_placeholder: { platform: 'hs', is_header: true },
			mac_only: hsOnly(),
			pc_only: pcOnly({ requires_linux: ['tool:xdg-open', 'session:x11'] }),
			none: { platform: 'all', confirm: false }
		},
		ax_actions: {
			zoom: { platform: 'all', scalable: true },
			pc_axis: pcOnly()
		},
		sg_order: {
			items: [
				'#alpha',
				'##empty',
				'##filled',
				'copy',
				'--',
				'#mac',
				'##mac_sub',
				'mac_only',
				'#pc',
				'pc_only',
				'##chords',
				'_modifier_chords_placeholder',
				'none',
				'#trailing'
			]
		},
		ax_order: { items: ['pc_axis', 'zoom'] },
		slots: { single: ['tap_2', 'tap_3'], axis: ['swipe'] },
		karabiner_aliases: { 'z "q\\': 'copy', a_alias: 'none' }
	};
}

const source = () => toml.stringify(fixture());

const model = (platform, data = fixture()) =>
	buildModel(parseRegistry(toml.stringify(data)), platform);

const heading = (level, name) => ({
	kind: 'heading',
	level,
	key: `sg_actions.sg_order.header.${name}`
});

const action = (id) => ({ kind: 'action', id });

const CHORDS = {
	kind: 'modifier_chords',
	level: 3,
	groupKey: 'sg_actions.sg_order.header.modifier_chord_group'
};

const BAR = '='.repeat(78);

const SHARED_HEADER = [
	'--- _shared/shortcuts/engine/actions/catalogue_data.lua',
	'--- AUTO-GENERATED from _shared/shortcuts/data/actions/actions.toml.',
	'--- DO NOT EDIT BY HAND — run `npm run codegen:action-catalogue` to refresh.',
	'',
	`--- ${BAR}`,
	'--- DATA: Action Catalogue Of The Lua Drivers',
	'--- DESCRIPTION:',
	'--- Every action the macOS and Linux drivers offer, once: the picker order with',
	'--- heading levels and locale keys, the modifier-chord block, the axes and the',
	'--- per-action metadata. Each entry names the drivers that keep it (`platforms`,',
	'--- "hs" or "linux"), with the empty headings of each driver already left out;',
	'--- actions.catalogue filters it into the table each driver loads.',
	`--- ${BAR}`,
	'',
	''
].join('\n');

const driverHeader = (label) =>
	[
		'--- _generated/action_catalogue.lua',
		'--- AUTO-GENERATED from _shared/shortcuts/data/actions/actions.toml.',
		'--- DO NOT EDIT BY HAND — run `npm run codegen:action-catalogue` to refresh.',
		'',
		`--- ${BAR}`,
		`--- MODULE: Action Catalogue (${label})`,
		'--- DESCRIPTION:',
		`--- Every action the ${label} driver offers: the catalogue the two Lua drivers`,
		'--- share (_shared/shortcuts/engine/actions/catalogue_data.lua) filtered to this platform',
		'--- when it loads, plus what only this driver declares. The driver loads this',
		'--- table instead of parsing the shared TOML at runtime.',
		`--- ${BAR}`,
		'',
		'return '
	].join('\n');

const AHK_HEADER = [
	'\uFEFF; _generated/action_catalogue.ahk',
	'; AUTO-GENERATED from _shared/shortcuts/data/actions/actions.toml.',
	'; DO NOT EDIT BY HAND — run `npm run codegen:action-catalogue` to refresh.',
	'#Requires AutoHotkey v2.0',
	'',
	`; ${BAR}`,
	'; MODULE: Action Catalogue (Windows)',
	'; DESCRIPTION:',
	'; Every action the Windows driver offers, already filtered to its platform:',
	'; the picker order with heading levels and locale keys, the modifier-chord',
	'; block the driver expands from its own chord registry, and per-action',
	'; metadata (label key, parameter kind, confirmation, requirements). A data function rather',
	'; than a global, so include order cannot matter, and no TOML is parsed to',
	'; build the picker.',
	`; ${BAR}`,
	'',
	'GestureActionCatalogueData() {'
].join('\n');

// ==========================================
// ==========================================
// ======= 2/ Tap-hold spellings ============
// ==========================================
// ==========================================

/** The macOS spellings of a registry holding only the given rows. */
function spellings(rows, aliases) {
	const data = {
		sg_actions: rows,
		ax_actions: { zoom: { platform: 'all' } },
		sg_order: { items: Object.keys(rows) },
		ax_order: { items: ['zoom'] },
		slots: { single: [], axis: [] }
	};
	if (aliases) data.karabiner_aliases = aliases;
	return model('hs', data).tapHoldSpellings;
}

const mac = (id, extra) => ({ [id]: hsOnly(extra) });

const pc = (id, extra) => ({ [id]: pcOnly(extra) });

const both = (id, extra = {}) => ({ [id]: { platform: 'all', ...extra } });

// ==========================================
// ==========================================
// ======= 3/ Availability table ============
// ==========================================
// ==========================================

const ENGLISH = {
	'sg_actions.copy': 'Copy | paste',
	'sg_actions.sticky_cmd_shift': 'Sticky {1}',
	'sg_actions.sticky_hyper': 'Sticky hyper {1}',
	'ax_actions.zoom': 'Zoom',
	[NOT_AHK]: 'No Windows | API',
	[NOT_HS]: 'No macOS API',
	[NOT_LINUX]: 'No Linux API'
};

function availabilityData() {
	const data = fixture();
	data.sg_actions.sticky_cmd_shift = hsOnly({ equivalent_ahk: ['copy', 'none'] });
	data.sg_actions.sticky_hyper = { platform: 'all' };
	data.sg_order.items.push('sticky_cmd_shift', 'sticky_hyper');
	return data;
}

// ==========================================
// ==========================================
// ======= 4/ Command line ==================
// ==========================================
// ==========================================

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-action-catalogue.cjs`;

const SHARED = repoPath('{ergoptia.shared}');

/** A tree holding the generator and the fixture registry and locale. */
function tree(t, registry) {
	return makeTree(t, {
		copy: [SCRIPT, `${SHARED}/layouts/data/keycodes/key_names.json`],
		files: {
			[`${SHARED}/shortcuts/data/actions/actions.toml`]: registry,
			[`${SHARED}/core/i18n/data/locales/en.json`]: JSON.stringify(ENGLISH),
			[`${SHARED}/shortcuts/engine/actions/.keep`]: '',
			[`${repoPath('{actions}')}/_generated/common/.keep`]: ''
		}
	});
}

module.exports = {
	generate,
	generateShared,
	generateAvailability,
	NOT_AHK,
	NOT_HS,
	NOT_LINUX,
	hsOnly,
	pcOnly,
	fixture,
	source,
	model,
	heading,
	action,
	CHORDS,
	SHARED_HEADER,
	driverHeader,
	AHK_HEADER,
	spellings,
	mac,
	pc,
	both,
	ENGLISH,
	availabilityData,
	SCRIPT,
	SHARED,
	tree
};
