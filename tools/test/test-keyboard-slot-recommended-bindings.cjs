// tools/test/test-keyboard-slot-recommended-bindings.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard-Slot Defaults and Recommendations Gate
 * DESCRIPTION:
 * Fresh keyboard slots remain neutral. Explicit restoration uses independent
 * recommendations, none of which binds an AI prediction (maintainer's decision
 * of 2026-11-22). Production owners
 * project manifest defaults rather than maintaining private assignment tables.
 * In-memory mutations prove the gate rejects broken values and projections.
 * ==============================================================================
 */

'use strict';

require('../lib/drivers/config-key-source-view.cjs').install(); // driver Lua may name a generated config-key constant

const fs = require('fs');
const path = require('path');
const toml = require('smol-toml');
const { stripComments } = require('../lib/drivers/script-source.cjs');
const { appPath } = require('../lib/paths.cjs');
// The ★ key's slots, which open the hotstrings editor by default (2026-11-21).
const STAR_SLOTS = ['meta_star', 'secondary_star'];
// The system's own emoji combination, which opens Ergopti's picker by default (2026-12-30).
const EMOJI_SLOTS = ['meta_period', 'primary_secondary_space'];
const PREDICTION_SLOTS = { ahk: 'meta_space', hs: 'secondary_space', linux: 'meta_space' };
const read = (file) => fs.readFileSync(appPath(file), 'utf8').replace(/^\uFEFF/, '');

/**
 * Checks canonical values and the owners that initialize assignments.
 * @param {object} input Parsed entries and driver source snapshots.
 * @returns {{errors: string[], checks: number}} Violations and check count.
 */
function validate(input) {
	const errors = [];
	let checks = 0;
	const check = (ok, message) => {
		checks += 1;
		if (!ok) errors.push(message);
	};
	const slots = input.slots;
	check(slots.length >= 15, `inventory: only ${slots.length} keyboard entries parsed`);
	check(
		slots.filter((entry) => entry.platforms.includes('ahk')).length >= 15,
		'inventory: Windows must retain its full slot catalogue'
	);
	const identities = new Set();
	for (const entry of slots) {
		const emoji = EMOJI_SLOTS.includes(entry.id);
		const contextual = STAR_SLOTS.includes(entry.id) || emoji;
		const initial = emoji ? 'emoji_picker' : contextual ? 'open_hotstrings_editor' : 'none';
		check(
			entry.default === initial,
			`${emoji ? 'emoji' : contextual ? 'editor' : 'neutral'}: ${entry.id} must use its approved initial action`
		);
		check(
			contextual
				? entry.active_by_default === true && entry.cleared === 'none'
				: entry.active_by_default === undefined && entry.cleared === undefined,
			`${emoji ? 'emoji' : 'editor'}: only the ★ key and emoji slots declare activation and explicit clearing`
		);
		check(
			typeof entry.recommended === 'string' && entry.recommended.length > 0,
			`recommendation: ${entry.id} needs an independent recommended action`
		);
		check(
			entry.type === 'action' && entry.family === 'feature',
			`metadata: ${entry.id} must declare an input-altering action`
		);
		for (const platform of entry.platforms) {
			const identity = `${platform}:${entry.id}`;
			check(!identities.has(identity), `duplicate: ${identity}`);
			identities.add(identity);
			const value = (entry.default_per_platform || {})[platform];
			check(
				value === undefined || value === initial,
				`neutral: ${identity} override must stay none`
			);
		}
	}
	for (const platform of ['ahk', 'hs', 'linux']) {
		const editor = slots.filter(
			(entry) =>
				entry.platforms.includes(platform) &&
				((entry.recommended_per_platform || {})[platform] ?? entry.recommended) ===
					'open_hotstrings_editor'
		);
		check(
			editor.length === 1 && editor[0].id === (platform === 'hs' ? 'secondary_star' : 'meta_star'),
			`editor: ${platform} must recommend only its ★ key slot`
		);
		const emoji = slots.filter(
			(entry) =>
				entry.platforms.includes(platform) &&
				((entry.default_per_platform || {})[platform] ?? entry.default) === 'emoji_picker'
		);
		check(
			emoji.length === 1 &&
				emoji[0].id === (platform === 'hs' ? 'primary_secondary_space' : 'meta_period') &&
				emoji[0].recommended === 'emoji_picker',
			`emoji: ${platform} must give Ergopti's picker the system's own combination, and only it`
		);
	}
	check(
		JSON.stringify(slots.find((entry) => entry.id === 'meta_star')?.platforms) ===
			JSON.stringify(['ahk', 'linux']) &&
			JSON.stringify(slots.find((entry) => entry.id === 'secondary_star')?.platforms) ===
				JSON.stringify(['hs']),
		'editor: Win+★ belongs to Windows and Linux, Ctrl+★ to macOS'
	);
	check(
		slots.find((entry) => entry.id === 'meta_d')?.recommended === 'open_downloads',
		'editor: Win+D has no fixed editor recommendation'
	);
	for (const [platform, slot] of Object.entries(PREDICTION_SLOTS)) {
		const recommended = slots.filter(
			(entry) =>
				entry.platforms.includes(platform) &&
				String((entry.recommended_per_platform || {})[platform] ?? entry.recommended).startsWith(
					'llm_'
				)
		);
		check(recommended.length === 0, `prediction: ${platform} must recommend no AI action`);
		const entry = slots.find((candidate) => candidate.id === slot);
		const owners = Object.keys(PREDICTION_SLOTS).filter((name) => PREDICTION_SLOTS[name] === slot);
		check(
			entry && JSON.stringify(entry.platforms) === JSON.stringify(owners),
			`platform: ${slot} must belong only to ${owners.join(' and ')}`
		);
	}
	const ahk = stripComments(input.ahk, '.ahk');
	const assignments = [...ahk.matchAll(/^global KEYBOARD_SHORTCUT_DEFAULTS\s*:=\s*(.+)$/gm)];
	check(
		assignments.length === 1 &&
			assignments[0][1].trim() === '_FeatureStateDefaultsForSection("shortcuts.keyboard")',
		'windows-owner: defaults must use the canonical section projection exactly once'
	);
	const body =
		(ahk.match(/^_FeatureStateDefaultsForSection\(Section\)\s*\{([\s\S]*?)^\}/m) || [])[1] || '';
	check(
		body !== '' &&
			/for Entry in ManifestFeaturesForSection\(Section\)/.test(body) &&
			/Values\[Entry\["id"\]\]\s*:=\s*ManifestDefaultFor\(Entry\["path"\]\)/.test(body) &&
			/return Values/.test(body) &&
			!/ManifestRecommendedFor/.test(body),
		'windows-projection: section entries must resolve defaults, never recommendations'
	);
	// The shared assignment owner projects the manifest's keyboard defaults for
	// both Lua drivers; each driver only delegates to it.
	const shared = stripComments(input.shared, '.lua');
	const sharedBody =
		(shared.match(/^function M\.manifest_defaults\(features\)([\s\S]*?)^end/m) || [])[1] || '';
	check(
		sharedBody !== '' &&
			/ipairs\(features\)/.test(sharedBody) &&
			/entry\.section == "shortcuts\.keyboard"/.test(sharedBody) &&
			/defaults\[entry\.id\] = entry\.default\b/.test(sharedBody) &&
			/return defaults/.test(sharedBody) &&
			!/entry\.recommended/.test(sharedBody),
		'shared-defaults: the shared projection must resolve keyboard defaults, never recommendations'
	);
	for (const [platform, raw] of Object.entries(input.lua)) {
		const source = stripComments(raw, '.lua');
		const body =
			(source.match(/^local function manifest_defaults\(\)([\s\S]*?)^end/m) || [])[1] || '';
		// Linux reads the file in read_assignments since config_load owns the
		// load and its retry; load_assignments only asks that owner.
		const loaderName = platform === 'linux' ? 'read_assignments' : 'load_assignments';
		const loader =
			(source.match(new RegExp(`^local function ${loaderName}\\([^)]*\\)([\\s\\S]*?)^end`, 'm')) ||
				[])[1] || '';
		// Both owners publish one candidate map. macOS seeds it directly; Linux
		// projects assignable non-neutral rows into it. A dead defaults helper or
		// an unrelated loop elsewhere cannot satisfy the publication boundary.
		const direct = loader.match(/local\s+(\w+)\s*=\s*manifest_defaults\(\)/);
		const projected = loader.match(
			/for\s+(\w+)\s*,\s*(\w+)\s+in\s+pairs\(manifest_defaults\(\)\)\s+do/
		);
		const sink =
			projected &&
			loader.match(new RegExp(`(\\w+)\\[${projected[1]}\\]\\s*=\\s*${projected[2]}\\b`));
		const candidate = direct?.[1] || sink?.[1];
		const publication = loader.match(/(_actions\s*,[^=\n]*_loaded)\s*=\s*([^\n]+)/);
		const publishedFields = publication?.[1].split(',').map((value) => value.trim());
		const publishedValues = publication?.[2].split(',').map((value) => value.trim());
		const published =
			candidate &&
			((publishedFields?.length === publishedValues?.length &&
				publishedValues?.[publishedFields.indexOf('_actions')] === candidate &&
				publishedValues?.[publishedFields.indexOf('_loaded')] === 'true') ||
				new RegExp(`_assignments\\s*=\\s*${candidate}\\b`).test(loader));
		const overwritten = candidate && new RegExp(`^\\s*${candidate}\\s*=`, 'm').test(loader);
		check(
			/^local Assignment = require\("shortcuts\.engine\.assignment"\)$/m.test(source) &&
				body.trim() === 'return Assignment.manifest_defaults(Manifest.features())' &&
				loader !== '' &&
				Boolean(published) &&
				!overwritten,
			`${platform}-owner: initialization must consume manifest defaults`
		);
	}
	return { errors, checks };
}

const manifest = toml.parse(
	read('_shared/settings/data/features/manifest.toml').replace(
		/^\[\[features\.([^\]]+)\]\]\r?$/gm,
		(_match, prefix) => `[[entries]]\npath_prefix = "${prefix}"`
	)
);
const input = {
	slots: (manifest.entries || []).filter((entry) => entry.path_prefix === 'shortcuts.keyboard'),
	ahk: read('windows/settings/engine/preferences/feature_state.ahk'),
	shared: read('_shared/shortcuts/engine/assignment.lua'),
	lua: {
		hs: read('macos/shortcuts/engine/keyboard_shortcuts.lua'),
		linux: read('linux/shortcuts/engine/keyboard_shortcuts.lua')
	}
};
const result = validate(input);
const mutations = [
	[
		'editor',
		(copy) => {
			copy.slots.find((entry) => entry.id === 'meta_d').recommended_per_platform = {
				ahk: 'open_hotstrings_editor'
			};
		}
	],
	[
		'editor',
		(copy) => {
			copy.slots.find((entry) => entry.id === 'meta_star').recommended = 'copy';
		}
	],
	[
		'editor',
		(copy) => {
			copy.slots.find((entry) => entry.id === 'secondary_star').default = 'none';
		}
	],
	[
		'emoji',
		(copy) => {
			copy.slots.find((entry) => entry.id === 'meta_period').default = 'none';
		}
	],
	[
		'emoji',
		(copy) => {
			copy.slots.find((entry) => entry.id === 'primary_secondary_space').cleared = undefined;
		}
	],
	[
		'neutral',
		(copy) => {
			copy.slots.find((entry) => entry.id === 'meta_a').default = 'paste_plain';
		}
	],
	[
		'neutral',
		(copy) => {
			copy.slots.find((entry) => entry.id === 'meta_a').default_per_platform = {
				ahk: 'paste_plain'
			};
		}
	],
	[
		'prediction',
		(copy) => {
			copy.slots.find((entry) => entry.id === 'meta_space').recommended = 'llm_generate_prediction';
		}
	],
	[
		'prediction',
		(copy) => {
			copy.slots[0].recommended_per_platform = { ahk: 'llm_generate_prediction' };
		}
	],
	[
		'inventory',
		(copy) => {
			copy.slots = copy.slots.slice(0, 2);
		}
	],
	[
		'windows-owner',
		(copy) => {
			copy.ahk = copy.ahk.replace(
				'global KEYBOARD_SHORTCUT_DEFAULTS := _FeatureStateDefaultsForSection("shortcuts.keyboard")',
				'global KEYBOARD_SHORTCUT_DEFAULTS := Map()'
			);
		}
	],
	[
		'windows-projection',
		(copy) => {
			copy.ahk = copy.ahk.replace(
				'ManifestDefaultFor(Entry["path"])',
				'ManifestRecommendedFor(Entry["path"])'
			);
		}
	],
	[
		'shared-defaults',
		(copy) => {
			copy.shared = copy.shared.replace(
				'defaults[entry.id] = entry.default',
				'defaults[entry.id] = entry.recommended'
			);
		}
	],
	[
		'shared-defaults',
		(copy) => {
			copy.shared = copy.shared.replace(
				'entry.section == "shortcuts.keyboard" and',
				'entry.section ~= nil and'
			);
		}
	],
	...Object.keys(input.lua).map((platform) => [
		`${platform}-owner`,
		(copy) => {
			copy.lua[platform] = copy.lua[platform].replace(
				'return Assignment.manifest_defaults(Manifest.features())',
				'return {}'
			);
		}
	]),
	[
		'hs-owner',
		(copy) => {
			copy.lua.hs = copy.lua.hs.replace('local loaded = manifest_defaults()', 'local loaded = {}');
		}
	],
	[
		'hs-owner',
		(copy) => {
			copy.lua.hs = copy.lua.hs.replace(
				'_actions, _explicit_actions, _loaded = loaded, explicit, true',
				'_actions, _explicit_actions, _loaded = {}, explicit, true'
			);
		}
	],
	[
		'hs-owner',
		(copy) => {
			copy.lua.hs =
				copy.lua.hs.replace('local loaded = manifest_defaults()', 'local loaded = {}') +
				'\nlocal unused = manifest_defaults()';
		}
	],
	[
		'hs-owner',
		(copy) => {
			copy.lua.hs = copy.lua.hs.replace(
				'_actions, _explicit_actions, _loaded = loaded, explicit, true',
				'loaded = {}\n_actions, _explicit_actions, _loaded = loaded, explicit, true'
			);
		}
	],
	[
		'linux-owner',
		(copy) => {
			copy.lua.linux = copy.lua.linux.replace('pairs(manifest_defaults())', 'pairs({})');
		}
	],
	[
		'linux-owner',
		(copy) => {
			copy.lua.linux = copy.lua.linux.replace('_assignments = loaded', '_assignments = {}');
		}
	]
];
for (const [label, mutate] of mutations) {
	const copy = structuredClone(input);
	mutate(copy);
	if (!validate(copy).errors.some((message) => message.startsWith(`${label}:`))) {
		result.errors.push(`mutation: ${label} corruption escaped its contract check`);
	}
}
if (result.errors.length > 0) {
	for (const error of result.errors) console.error(`[FAIL] ${error}`);
	process.exit(1);
}
console.log(
	`[OK] keyboard slots: ${input.slots.length} entries, ${result.checks} checks and ${mutations.length} rejected mutations.`
);
