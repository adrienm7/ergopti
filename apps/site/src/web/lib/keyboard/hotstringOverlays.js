// apps/site/src/web/lib/keyboard/hotstringOverlays.js

/**
 * ==============================================================================
 * MODULE: Site Hotstring Overlays
 * DESCRIPTION:
 * The « Virgule » and « Suffixes (À) » layers of the plus variant: what a key
 * types after the comma (the rolls and SFB reductions) or after À (the
 * suffixes), read from the hotstring files of the Ergopti layout extension
 * instead of the hand-typed display patch the site retired.
 *
 * FEATURES & RATIONALE:
 * 1. One source: every binding the extension's manifest.toml lists is read,
 *    so a new or changed two-key hotstring reaches the drawing.
 * 2. A key is found by what it types alone in the plus layout (its base cell),
 *    so the overlay follows the .keylayout, never a typed key list.
 * 3. Fail fast: a trigger whose second character no key types alone (unless
 *    it only spells a drawn trigger's output another way), or two bindings
 *    giving one trigger different outputs, throws.
 * 4. No Svelte or browser dependency, so a Node gate runs it on the real files.
 * ==============================================================================
 */

import { parse as parseToml } from 'smol-toml';

// ============================
// ======= 1/ Constants =======
// ============================

/**
 * The overlays, by keyviz layer id: the key that opens each sequence, as the
 * key whose base cell types the character the triggers start with. The
 * character is read from the layout through the key code, never typed here.
 */
export const HOTSTRING_OVERLAYS = Object.freeze({
	comma: Object.freeze({ code: 'KeyV' }),
	suffixes_a: Object.freeze({ code: 'KeyX' })
});

// ==============================
// ======= 2/ Data reading ======
// ==============================

/**
 * The hotstring files a layout extension's manifest binds.
 * @param {string} manifestToml - The text of the extension's manifest.toml.
 * @returns {string[]} Binding ids; each is the stem of a file under hotstrings/.
 * @throws {Error} On a manifest without bindings.
 */
export function extensionBindings(manifestToml) {
	const bindings = parseToml(manifestToml)?.extension?.hotstring_bindings;
	if (!bindings || typeof bindings !== 'object' || Object.keys(bindings).length === 0)
		throw new Error('The layout extension manifest binds no hotstring file');
	return Object.keys(bindings);
}

/** The base character each code types, and the code of each such character. */
function baseCharacters(model) {
	const byChar = new Map();
	for (const [code, cells] of Object.entries(model.keys)) {
		const cell = cells.base;
		if (cell?.kind !== 'text' || byChar.has(cell.text)) continue;
		byChar.set(cell.text, code);
	}
	return byChar;
}

/** The text a code types alone, refusing a key that types none. */
function baseText(model, code) {
	const cell = model.keys[code]?.base;
	if (cell?.kind !== 'text') throw new Error(`The plus layout's ${code} types no character alone`);
	return cell.text;
}

/** Every trigger and output of one hotstring file, section by section. */
function entriesOf(toml, file) {
	const out = [];
	for (const [section, tables] of Object.entries(parseToml(toml))) {
		if (section.startsWith('_') || !Array.isArray(tables)) continue;
		for (const table of tables)
			for (const [trigger, entry] of Object.entries(table)) {
				if (typeof entry?.output !== 'string')
					throw new Error(`${file}: the hotstring ${trigger} has no output`);
				out.push([trigger, entry.output]);
			}
	}
	return out;
}

/**
 * The keyviz overlays of the plus variant's two-key hotstrings.
 * @param {object} model - The plus layout model (parseKeylayout).
 * @param {Object<string, string>} files - Binding id → the text of its hotstring file.
 * @returns {Readonly<Object<string, Readonly<Object<string, {symbol: string, name: string}>>>>}
 *   Overlay id → key code → what the key types after the opening key.
 * @throws {Error} On an unreachable character, a conflicting trigger or an empty overlay.
 */
export function hotstringOverlayKeys(model, files) {
	const byChar = baseCharacters(model);
	const openers = Object.entries(HOTSTRING_OVERLAYS).map(([id, { code }]) => [
		id,
		baseText(model, code)
	]);
	const result = Object.fromEntries(openers.map(([id]) => [id, {}]));
	const seen = new Map();
	const unreachable = [];
	for (const [file, toml] of Object.entries(files))
		for (const [trigger, output] of entriesOf(toml, file)) {
			const chars = Array.from(trigger);
			if (chars.length !== 2) continue;
			const opener = openers.find(([, text]) => text === chars[0]);
			if (!opener) continue;
			if (seen.has(trigger) && seen.get(trigger) !== output)
				throw new Error(`The hotstring ${trigger} has two outputs across the extension files`);
			seen.set(trigger, output);
			const code = byChar.get(chars[1]);
			if (code === undefined) unreachable.push({ id: opener[0], trigger, output, file });
			else result[opener[0]][code] = Object.freeze({ symbol: output, name: output });
		}
	// A trigger no key ends alone is another spelling of a drawn one (the
	// typographic apostrophe the drivers type for the plain one); any other
	// would vanish from the drawing, so it throws.
	for (const { id, trigger, output, file } of unreachable)
		if (!Object.values(result[id]).some((key) => key.symbol === output))
			throw new Error(
				`${file}: no key of the plus layout types the ${trigger} trigger's end alone`
			);
	for (const [id, keys] of Object.entries(result)) {
		if (Object.keys(keys).length === 0) throw new Error(`The ${id} overlay has no hotstring`);
		result[id] = Object.freeze(keys);
	}
	return Object.freeze(result);
}
