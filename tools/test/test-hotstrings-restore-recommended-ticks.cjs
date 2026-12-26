// tools/test/test-hotstrings-restore-recommended-ticks.cjs

/**
 * ==============================================================================
 * MODULE: Hotstrings « Restore Recommended » Leaves Its Rows Ticked
 * DESCRIPTION:
 * Regression hotstrings-restore-ticks (Windows field report, 2026-12-21: after
 * « ↺ Restaurer les valeurs conseillées » in the Hotstrings submenu,
 * « Autocorrection » and « Hotstrings dynamiques » read unticked).
 *
 * The restore of every driver plans the same rows from the features manifest
 * ([scopes.hotstrings]): a static row takes its `recommended`, a dynamic
 * identity its scope's `dynamic_defaults` (a Lua section through
 * `recommended_from`). A category row of the Hotstrings submenu is then ticked
 * by the shared family rule (menu.engine.labels family_checked, Windows
 * HS_FamilyChecked): its gate open and one of its hotstrings active, never
 * « checked (0) » (maintainer, 2026-11-25).
 *
 * WHAT THIS HOLDS, on Windows, macOS and Linux:
 *   1. Every hotstrings row recommended on is planned on by the restore, unless
 *      the scope keeps it out on purpose (`restore_exclude`, pinned here).
 *   2. Every category gate the restore can name is planned on, and a category
 *      with one section recommended on reads ticked.
 *   3. The categories that read unticked after a restore are exactly those
 *      whose every section is recommended off. That is the manifest's choice,
 *      not a defect: the English magic-key pack ships recommended off, so its
 *      gate is restored on and its row reads « (0) », unticked. English
 *      autocorrection reads ticked: its common misspellings are recommended on
 *      (maintainer, 2026-12-23), its contractions stay off. « Hotstrings
 *      dynamiques » reads ticked: its three date families are recommended on
 *      (maintainer, 2026-12-21), personal information, prefixes and
 *      programmable hotstrings stay off.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');
const { parseManifest } = require('../lib/features/feature-requirements.cjs');

const MANIFEST = repoPaths.abs('ergoptia.shared', 'settings', 'data', 'features', 'manifest.toml');
const DRIVERS = ['ahk', 'hs', 'linux'];

// The rows the restore leaves as they are, on purpose: the AI preview is a
// consent the user gives, and the personal sections are the user's own files.
const RESTORE_EXCLUDED = [
	'hotstrings.preview_ai_enabled',
	'hotstrings.personal',
	'hotstrings.groups.personal',
	'hotstrings.modules.personal',
	'hotstrings.groups.custom',
	'hotstrings.modules.custom'
];

// Categories whose every section ships recommended off: their row reads
// « (0) », unticked, after a restore, by the family rule.
const UNTICKED_AFTER_RESTORE = ['english_magickey'];

const parsed = parseManifest(fs.readFileSync(MANIFEST, 'utf8'));
const scope = parsed.scopes.hotstrings;
const entries = parsed.entries.map((entry) => ({
	...entry,
	path: `${entry.path_prefix}.${entry.id}`,
	platforms: Array.isArray(entry.platforms) ? entry.platforms : DRIVERS
}));
const byPath = new Map(entries.map((entry) => [entry.path, entry]));

/** Whether `candidate` is `prefix` or below it, by whole segments. */
function belongs(candidate, prefix) {
	return candidate === prefix || candidate.startsWith(`${prefix}.`);
}

/**
 * The value a config leaf holds once the restore ran over a neutral file. A
 * static row is planned when a scope prefix covers it; a dynamic identity when
 * its driver's runtime inventory names it (ManifestScopeOperations and the
 * Lua manifest planner), which every category's gate and sections are.
 */
function restored(leaf) {
	const kept = scope.restore_exclude.some((prefix) => belongs(leaf, prefix));
	const owner = byPath.get(leaf) || byPath.get(leaf.replace(/\.enabled$/, ''));
	if (owner) {
		const planned = !kept && scope.prefixes.some((prefix) => belongs(owner.path, prefix));
		const pick = (value) => (owner.path === leaf ? value : value.enabled);
		return planned ? pick(owner.recommended) : pick(owner.default);
	}
	const planned = !kept;
	const dynamic = scope.dynamic_defaults.find((definition) => {
		if (!belongs(leaf, definition.prefix)) return false;
		const tail = leaf.slice(definition.prefix.length + 1).split('.');
		const suffix = definition.suffix ? [definition.suffix] : [];
		return (
			tail.length === definition.depth + suffix.length &&
			(!definition.suffix || tail[tail.length - 1] === definition.suffix)
		);
	});
	assert.ok(dynamic, `the hotstrings scope declares no owner for ${leaf}`);
	if (!planned) return dynamic.default;
	if (!dynamic.recommended_from) return dynamic.recommended;
	// Same identity rule as ManifestDynamicRecommendation and the Lua
	// publication defaults: underscores are not part of a group's identity.
	const wanted = `${dynamic.recommended_from}.${leaf.slice(dynamic.prefix.length + 1)}`.replace(
		/_/g,
		''
	);
	const source = entries.find((entry) => entry.path.replace(/_/g, '') === wanted);
	if (!source) return dynamic.recommended;
	return typeof source.recommended === 'object' ? source.recommended.enabled : source.recommended;
}

/** Whether a manifest value reads « on ». */
function on(value) {
	return value === true || (value !== null && typeof value === 'object' && value.enabled === true);
}

/** The bundled categories of the Hotstrings submenu, with their section rows. */
function categories() {
	const ids = parsed.sections.hotstrings.subsections.filter((id) => id !== 'personal');
	return ids.map((id) => ({
		id,
		sections: entries.filter(
			(entry) => entry.path_prefix === `hotstrings.${id}` && entry.type === 'feature'
		)
	}));
}

/** The gate leaves one category's row reads on `driver`. */
function gates(id, driver) {
	const leaves = [];
	if (driver === 'ahk') leaves.push('category_enabled.hotstrings');
	if (driver === 'hs') leaves.push('hotstrings.enabled');
	if (id === 'dynamic') leaves.push('hotstrings.dynamic.enabled');
	else leaves.push(driver === 'ahk' ? `category_enabled.${id}` : `hotstrings.groups.${id}`);
	return leaves;
}

/** One section's switch on `driver`: the Lua drivers spell it as a module. */
function sectionLeaf(category, section, driver) {
	return driver === 'ahk' || category === 'dynamic'
		? `${section.path}.enabled`
		: `hotstrings.modules.${category}.${section.id}`;
}

/** Whether the category's row reads ticked after a restore on `driver`. */
function tickedAfterRestore(category, driver) {
	const open = gates(category.id, driver).every((leaf) => restored(leaf) === true);
	const active = category.sections.some(
		(section) =>
			section.platforms.includes(driver) &&
			restored(sectionLeaf(category.id, section, driver)) === true
	);
	return open && active;
}

assert.deepEqual(
	[...scope.restore_exclude].sort(),
	[...RESTORE_EXCLUDED].sort(),
	'the rows a restore leaves alone changed: say why in the manifest and update this list'
);

let checked = 0;
for (const entry of entries) {
	const hotstringsRow =
		belongs(entry.path, 'hotstrings') || belongs(entry.path, 'category_enabled');
	if (!hotstringsRow || !on(entry.recommended)) continue;
	if (!scope.prefixes.some((prefix) => belongs(entry.path, prefix))) continue;
	if (scope.restore_exclude.some((prefix) => belongs(entry.path, prefix))) continue;
	const leaf = typeof entry.recommended === 'object' ? `${entry.path}.enabled` : entry.path;
	assert.equal(restored(leaf), true, `${leaf} is recommended on but the restore leaves it off`);
	checked += 1;
}
assert.ok(checked > 50, `the walk reached the recommended rows (${checked})`);

// A category gate row of its own must be named by the scope, or the restore
// never writes it and its category keeps whatever the file said.
for (const entry of entries.filter((row) => row.path_prefix === 'category_enabled')) {
	const id = entry.id;
	if (!categories().some((category) => category.id === id) && id !== 'hotstrings') continue;
	assert.ok(
		scope.prefixes.includes(entry.path),
		`${entry.path} gates a hotstring category but [scopes.hotstrings] does not name it`
	);
}

for (const driver of DRIVERS) {
	const unticked = [];
	for (const category of categories()) {
		for (const leaf of gates(category.id, driver)) {
			assert.equal(restored(leaf), true, `${driver}: the restore leaves the gate ${leaf} off`);
		}
		const recommended = category.sections.filter(
			(section) => section.platforms.includes(driver) && on(section.recommended)
		);
		const ticked = tickedAfterRestore(category, driver);
		if (recommended.length > 0) {
			assert.equal(
				ticked,
				true,
				`${driver}: « ${category.id} » has recommended sections but reads unticked`
			);
		} else {
			assert.equal(ticked, false, `${driver}: « ${category.id} » would read « checked (0) »`);
			unticked.push(category.id);
		}
	}
	assert.deepEqual(
		unticked.sort(),
		[...UNTICKED_AFTER_RESTORE].sort(),
		`${driver}: the categories a restore leaves unticked changed; a category whose every ` +
			'section is recommended off reads « (0) » unticked by the family rule'
	);
}

console.log(
	`hotstrings restore ticks: ${checked} recommended rows restored on, three drivers agree`
);
