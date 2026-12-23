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
	const COMBINATIONS = Object.freeze(['pair', 'chord', 'release', 'sequence', 'fixed']);
	const FAMILIES = Object.freeze({
		all: null,
		presses: ['tap_hold', 'key'],
		layers: ['layer'],
		combinations: COMBINATIONS,
		shortcuts: ['shortcut', 'script', 'gesture']
	});
	// More links than this at once hide one another: only the chosen one is drawn.
	const MOST_LINKS = 8;

	const entriesOf = (on, code) => on.byCode.get(code) || [];

	/** The kind of behaviour an entry is, null for a layer's key and a gesture. */
	function kindOf(on, entry) {
		if (entry.family === 'layer' || entry.family === 'gesture') return null;
		if (entry.family === 'key') return 'remap';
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

	/** The combinations drawn as links: all, or the chosen ones when there are too many. */
	function links(on, { chosen, code }) {
		const picked = (entry) => entry.id === chosen || (code !== null && entry.codes.includes(code));
		const number = numbers(on);
		const all = on.combinations
			.filter((entry) => entry.codes.length === 2 && !entry.codes.includes(null))
			.map((entry) => ({ entry, number: number.get(entry.id), picked: picked(entry) }));
		return all.length > MOST_LINKS ? all.filter((link) => link.picked) : all;
	}

	const READS = {
		of: entriesOf,
		kindOf,
		kindsOf,
		holders,
		modifierSets,
		listed,
		numbers,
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
		const combinations = entries.filter((entry) => COMBINATIONS.includes(entry.family));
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
