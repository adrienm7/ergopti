// packages/layout/layouts/src/web/rows_policy.js

/**
 * ==============================================================================
 * MODULE: Layout Rows Policy (web)
 * DESCRIPTION:
 * The four physical rows a layout emulation types, each behind its own
 * [layout] switch (emulate_<row>): which keys each row holds, read from the
 * shared physical-key registry, and whether a row is emulated. The browser
 * twin of _shared/layouts/engine/layout/rows_policy.lua, which the drivers run.
 *
 * FEATURES & RATIONALE:
 * 1. Same rule as the Lua owner: the alphanumeric keys with no
 *    layout-independent Send name on ISO rows 1 to 4, left to right.
 * 2. JSON.parse keeps `ahk_send: null` as null, so null and absent are both a
 *    character key here, as the Lua owner's null predicate makes them.
 * 3. Fail fast: a missing registry or a switch that is not a boolean throws.
 * ==============================================================================
 */

// ============================
// ======= 1/ Constants =======
// ============================

/** The rows in registry order: ISO geometry rows 1 (the number row) to 4. */
export const ROW_IDS = Object.freeze(['number_row', 'top_row', 'home_row', 'bottom_row']);

// ============================
// ======= 2/ Policy ==========
// ============================

// Whether a registry entry is an alphanumeric key with no layout-independent Send name.
function isCharacterKey(key) {
	if (!key || typeof key !== 'object') return false;
	const send = key.ahk_send;
	const named = send !== undefined && send !== null && send !== '';
	return !named && key.kind === 'key' && key.group === 'alphanumeric';
}

// The key's place on the ISO board, or null off the emulated rows.
function isoPlace(key) {
	const iso = key.geometry && key.geometry.iso;
	if (!iso || typeof iso.row !== 'number') return null;
	return iso.row >= 1 && iso.row <= ROW_IDS.length ? iso : null;
}

/**
 * The character keys of each emulated row, left to right.
 * @param {{keys: Record<string, object>}} registry - The decoded physical-key registry
 *   (_shared/layouts/data/keycodes/physical_keys.json, or its web projection).
 * @returns {Record<string, string[]>} Row id -> KeyboardEvent codes.
 */
export function rowKeys(registry) {
	if (!registry || typeof registry.keys !== 'object' || registry.keys === null)
		throw new Error('The layout rows need the physical-key registry.');
	const columns = Object.fromEntries(ROW_IDS.map((row) => [row, []]));
	for (const [code, key] of Object.entries(registry.keys)) {
		const iso = isCharacterKey(key) && isoPlace(key);
		if (iso) columns[ROW_IDS[iso.row - 1]].push({ col: iso.col, code });
	}
	const rows = {};
	for (const [row, entries] of Object.entries(columns))
		rows[row] = entries.sort((a, b) => a.col - b.col).map((entry) => entry.code);
	return rows;
}

/**
 * Whether row `row` is emulated under the stored [layout] switches.
 * @param {Record<string, unknown>} layout - The [layout] settings (emulate_<row> booleans).
 * @param {string} row - One of ROW_IDS.
 * @returns {boolean}
 */
export function emulatesRow(layout, row) {
	if (!ROW_IDS.includes(row)) throw new Error(`Unknown layout row: ${row}`);
	const value = layout && typeof layout === 'object' ? layout[`emulate_${row}`] : undefined;
	if (typeof value !== 'boolean')
		throw new Error(`The layout row switch emulate_${row} is not a boolean.`);
	return value;
}
