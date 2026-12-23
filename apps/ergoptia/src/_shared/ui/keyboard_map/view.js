// _shared/ui/keyboard_map/view.js

/**
 * ==============================================================================
 * MODULE: Keyboard Map View
 * DESCRIPTION:
 * What each view of « My keyboard » shows, from the model's entries: the kinds
 * of behaviour a key has, what is drawn on it, the entries the list holds and
 * the layers and modifiers that can be chosen.
 *
 * FEATURES & RATIONALE:
 * 1. Pure: no document, no words. script.js draws and says what this returns.
 * 2. A key has one colour, its strongest kind (KINDS' order), and one mark per
 *    kind it has, so no kind is told by its colour alone.
 * 3. An entry that is off is shown on demand and never counts as a behaviour.
 * ==============================================================================
 */

const KeyboardMapView = (function () {
	'use strict';

	const VIEWS = Object.freeze(['all', 'presses', 'layers', 'combinations', 'shortcuts']);
	const KINDS = Object.freeze(['layer', 'remap', 'press', 'repeat', 'combination', 'shortcut']);
	const COMBINATIONS = Object.freeze(['pair', 'chord', 'release', 'sequence']);
	const FAMILIES = Object.freeze({
		all: null,
		presses: ['tap_hold', 'taps', 'key'],
		layers: ['layer'],
		combinations: COMBINATIONS,
		shortcuts: ['shortcut', 'script', 'gesture']
	});
	// More links than this at once cross one another: only the ones pointed at are drawn.
	const MOST_LINKS = 3;
	// A key pressed two ways, or replaced, is one key; the other kinds count their settings.
	const COUNTED_BY_KEY = Object.freeze(['remap', 'press', 'repeat']);

	const entriesOf = (on, code) => on.byCode.get(code) || [];

	/** The kind of behaviour an entry is, null for a layer's key and a gesture. */
	function kindOf(on, entry) {
		if (entry.family === 'layer' || entry.family === 'gesture') return null;
		if (entry.family === 'key') return 'remap';
		if (entry.family === 'taps') return 'repeat';
		if (COMBINATIONS.includes(entry.family)) return 'combination';
		if (entry.family !== 'tap_hold') return 'shortcut';
		if (entry.taps > 1) return 'repeat';
		if (entry.hold) return entry.opens ? 'layer' : 'press';
		// A key with a tap and no hold does one other thing: it is replaced.
		const held = entriesOf(on, entry.codes[0]).some(
			(other) => other.family === 'tap_hold' && other.hold
		);
		return held ? 'press' : 'remap';
	}

	/** Every kind a key has, the strongest first. */
	function kindsOf(on, code) {
		const has = new Set(
			entriesOf(on, code)
				.filter(({ on }) => on)
				.map((entry) => kindOf(on, entry))
		);
		return KINDS.filter((kind) => has.has(kind));
	}

	/** The keys that open a layer. */
	const holders = (on, layer) =>
		on.entries.filter((e) => e.hold && e.opens === layer).map((e) => e.codes[0]);

	/** Each modifier set the shortcuts use, « ctrl+shift », the most used first. */
	function modifierSets(on) {
		const count = new Map();
		for (const entry of on.entries)
			if (entry.family === 'shortcut' || entry.family === 'script') {
				const id = modifiersOf(entry);
				count.set(id, (count.get(id) || 0) + 1);
			}
		return [...count].sort((a, b) => b[1] - a[1]).map(([id]) => id);
	}

	/** The entries of a view, narrowed to its layer, its modifiers or a kind. */
	function listed(on, { view, layer, modifiers, kind }) {
		const families = FAMILIES[view];
		return on.entries.filter((entry) => {
			if (families && !families.includes(entry.family)) return false;
			if (view === 'all' && kind) return kindOf(on, entry) === kind;
			if (view === 'layers') return entry.layer === layer;
			if (view === 'shortcuts' && entry.family !== 'gesture')
				return modifiersOf(entry) === modifiers;
			return true;
		});
	}

	/** The number of each combination, the same on its link and in the list. */
	const numbers = (on) => new Map(on.combinations.map((entry, index) => [entry.id, index + 1]));

	/** The combinations of two known keys, each with its number: a longer one has no single link. */
	function linkable(on) {
		const number = numbers(on);
		return on.combinations
			.filter((entry) => entry.codes.length === 2 && !entry.codes.includes(null))
			.map((entry) => ({ entry, number: number.get(entry.id) }));
	}

	/** The combinations drawn as links: the ones pointed at, else all while they are few. */
	function links(on, { entry: chosen, key }) {
		const all = linkable(on);
		const pointed = all.filter(
			({ entry }) => entry.id === chosen || (key !== null && entry.codes.includes(key))
		);
		if (chosen !== null || key !== null) return pointed;
		return all.length > MOST_LINKS ? [] : all;
	}

	/** The numbers each key wears: those of its combinations. */
	function numbersByKey(on) {
		const found = new Map();
		const number = numbers(on);
		for (const entry of on.combinations)
			for (const code of new Set(entry.codes))
				if (code) found.set(code, [...(found.get(code) || []), number.get(entry.id)]);
		return found;
	}

	/** How many keys, or settings, are of a kind: what its name counts. */
	function countOf(on, kind) {
		const mine = on.entries.filter((entry) => entry.on && kindOf(on, entry) === kind);
		return COUNTED_BY_KEY.includes(kind)
			? new Set(mine.map((entry) => entry.codes[0])).size
			: mine.length;
	}

	const READS = {
		of: entriesOf,
		kindOf,
		kindsOf,
		holders,
		modifierSets,
		listed,
		numbers,
		numbersByKey,
		countOf,
		links
	};

	/**
	 * What reads one map.
	 * @param {object} map - KeyboardMapModel.read's result.
	 * @param {{off: boolean}} shown - off: also show the entries switched off.
	 */
	function reader(map, { off }) {
		const entries = map.entries.filter((entry) => off || entry.on);
		const byCode = new Map();
		for (const entry of entries)
			for (const code of new Set(entry.codes))
				if (code) byCode.set(code, [...(byCode.get(code) || []), entry]);
		// In the order the list groups them, so that its numbers follow one another.
		const combinations = COMBINATIONS.flatMap((family) =>
			entries.filter((entry) => entry.family === family)
		);
		/** The layers the entries fill, in their order. */
		const layers = [...new Set(entries.filter((e) => e.layer).map((e) => e.layer))];
		const on = { entries, byCode, combinations };
		return { entries, layers, ...KeyboardMapModel.bind(on, READS) };
	}

	/** The modifiers a shortcut is asked with; a script chord holds its first key. */
	function modifiersOf(entry) {
		return entry.family === 'script' ? entry.codes[0] : entry.modifiers.slice().sort().join('+');
	}

	/** The view that shows an entry best. */
	function viewOf(entry) {
		return VIEWS.find((view) => FAMILIES[view] && FAMILIES[view].includes(entry.family));
	}

	return { KINDS, VIEWS, modifiersOf, reader, viewOf };
})();
