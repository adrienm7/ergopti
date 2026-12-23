// _shared/ui/keyboard_map/board.js

/**
 * ==============================================================================
 * MODULE: Keyboard Map Board
 * DESCRIPTION:
 * The drawn keyboard of « My keyboard »: what each key shows in the view chosen,
 * its colour, its marks and its whole name, given to keyviz, then the links and
 * warnings drawn over it (marks.js).
 *
 * FEATURES & RATIONALE:
 * 1. A key's name says everything its drawing says, its conflict included.
 * 2. Keys with nothing in the view stay, quiet: the reader keeps their place.
 * ==============================================================================
 */

const KeyboardMapBoard = (function () {
	'use strict';

	const { LEVEL_NAMES, hold, t, whole } = KeyboardMapWords;
	// The one kind of the views that show a single kind of setting.
	const VIEW_KINDS = Object.freeze({
		layers: 'layer',
		shortcuts: 'shortcut',
		combinations: 'combination'
	});
	const PRESSES = Object.freeze(['tap_hold', 'key']);
	const UNORDERED = Object.freeze(['chord', 'release']);
	// The side drawn as held for a shortcut that takes either one.
	const SIDES = Object.freeze({
		ctrl: 'left_ctrl',
		shift: 'left_shift',
		alt: 'left_alt',
		option: 'left_option',
		cmd: 'left_command',
		super: 'win'
	});

	const NO_BREAK_SPACE = '\u00A0';
	// The codes of the keys that type a character, which only the layout names.
	const CHARACTER_KEY =
		/^(?:Key[A-Z]|Digit\d|Intl\w+|Bracket\w+|Backquote|Backslash|Minus|Equal|Semicolon|Quote|Comma|Period|Slash)$/;

	const warned = (shown, code) =>
		shown.map.conflicts.some((found) => [found.held, found.code].includes(code));

	/** An entry as keyviz's action, the key's usual character in its corner. */
	function drawn(shown, entry, code) {
		const corner = shown.say.typed(code).toLocaleUpperCase();
		const texts = {
			...shown.say.caption(entry),
			corner: Array.from(corner).length === 1 ? corner : ''
		};
		return Object.fromEntries(Object.entries(texts).filter(([, text]) => text));
	}

	/** The short press over the long one; null for a key with neither. */
	function presses(shown, code) {
		const one = (held) =>
			shown.reader
				.of(code)
				.find((e) => PRESSES.includes(e.family) && e.taps === 1 && e.hold === held);
		const [tap, long] = [one(false), one(true)];
		if (!tap && !long) return null;
		const alone = { words: shown.say.shortName(code), name: shown.say.keyName(code) };
		return {
			...(tap ? drawn(shown, tap, code) : alone),
			...(long ? { held: whole(shown.say.caption(long).words) } : {})
		};
	}

	/** What a key runs in the view, null for nothing. */
	function actionOf(shown, code) {
		if (shown.state.view === 'all' || shown.state.view === 'combinations') return null;
		if (shown.state.view === 'presses') return presses(shown, code);
		const found = shown.reader
			.listed(shown.state)
			.find((entry) => entry.codes.length && entry.codes[entry.codes.length - 1] === code);
		return found ? drawn(shown, found, code) : null;
	}

	/** The keys held for the layer or the shortcuts shown. */
	function heldKeys(shown) {
		if (shown.state.view === 'layers') return shown.reader.holders(shown.state.layer);
		if (shown.state.view !== 'shortcuts' || !shown.state.modifiers) return [];
		return shown.state.modifiers.split('+').map((id) => KeyboardMapModel.codeOf(SIDES[id] || id));
	}

	/** The kind a key is coloured by in the view, null for a quiet key. */
	function kindOf(shown, kinds, action) {
		if (shown.state.view === 'all')
			return shown.state.kind ? kinds.find((k) => k === shown.state.kind) : kinds[0];
		if (shown.state.view === 'combinations') return kinds.find((kind) => kind === 'combination');
		return action ? VIEW_KINDS[shown.state.view] || kinds[0] : null;
	}

	/** What a key's own keycap shows: bare, never absent, where the driver could not read it. */
	function labelOf(shown, code) {
		const text = shown.say.shortName(code);
		return text === code && CHARACTER_KEY.test(code)
			? { caption: NO_BREAK_SPACE }
			: { caption: text, captionSize: 'word' };
	}

	/** A key: its label, its look and its whole name. */
	function keyOf(shown, code, held) {
		const kinds = shown.reader.kindsOf(code);
		const action = held ? { words: hold() } : actionOf(shown, code);
		const kind = held ? null : kindOf(shown, kinds, action);
		const does = action
			? [action.name || whole(action.words), action.held && `${whole(hold())}: ${action.held}`]
			: kinds.map((each) => t(`keyboard_map.kind.${each}`));
		const name = [
			shown.say.keyName(code),
			...does,
			warned(shown, code) && t('keyboard_map.conflict.title')
		];
		return {
			classes: [
				...(held ? ['km-marked', 'km-held'] : kind ? ['km-marked', `km-${kind}`] : ['km-quiet']),
				...(shown.state.key === code ? ['km-chosen'] : [])
			],
			name: name.filter(Boolean).join(', '),
			tooltip: (action && action.name) || shown.say.keyName(code),
			...(action ? { action } : labelOf(shown, code))
		};
	}

	/** The characters each key types on a level of the layout. */
	function cells(shown, level) {
		const cell = (text) =>
			typeof text === 'string'
				? { kind: 'text', text }
				: { kind: 'dead', state: text.dead, terminator: text.dead };
		return Object.fromEntries(
			Object.entries(shown.map.levels[level]).map(([code, text]) => [code, { base: cell(text) }])
		);
	}

	const geometryOf = (shown, form) =>
		LAYOUT_KEYVIZ.shippedGeometry(form, { functionRow: shown.state.functionRow });

	/** The marks, the numbers and the warnings on the keys. */
	function mark(shown, board, geometry, codes) {
		const all = shown.state.view === 'all';
		const linked = shown.state.view === 'combinations';
		KeyboardMapMarks.draw(board, geometry, {
			marks: new Map(all ? codes.map((code) => [code, shown.reader.kindsOf(code)]) : []),
			numbers: linked ? shown.reader.numbersByKey() : new Map(),
			warned: new Set(all ? codes.filter((code) => warned(shown, code)) : [])
		});
	}

	/**
	 * Links the keys of the combinations pointed at; of the ones chosen, or of the few there
	 * are, once nothing is.
	 * @param {object} shown - As draw()'s.
	 * @param {Element} board
	 * @param {string} form - The geometry drawn.
	 * @param {{entry: string|null, key: string|null}|null} pointed
	 */
	function link(shown, board, form, pointed) {
		if (shown.state.view !== 'combinations') return;
		const links = shown.reader.links(pointed || shown.state);
		KeyboardMapMarks.link(
			board,
			geometryOf(shown, form),
			links.map(({ entry }) => ({
				codes: entry.codes,
				ordered: !UNORDERED.includes(entry.family)
			}))
		);
	}

	/**
	 * Draws the keyboard.
	 * @param {{map: object, reader: object, say: object, state: object}} shown - As list.js's.
	 * @param {Element} board
	 * @param {string} form - A keyviz geometry id.
	 * @param {Function} onKey - Called with the code of a key pressed.
	 * @returns {Set<string>} The codes drawn.
	 */
	function draw(shown, board, form, onKey) {
		const geometry = geometryOf(shown, form);
		const codes = geometry.keys.filter((key) => key.code).map((key) => key.id);
		const level =
			shown.state.view === 'layers' && LEVEL_NAMES[shown.state.layer] ? shown.state.layer : null;
		const held = heldKeys(shown);
		const keys = level ? {} : codes.map((code) => [code, keyOf(shown, code, held.includes(code))]);
		LAYOUT_KEYVIZ.draw(board, {
			model: LAYOUT_KEYVIZ.cellsModel(shown.map.layout, level ? cells(shown, level) : {}, {}),
			geometry,
			layerKeys: false,
			focusKey: codes.includes(shown.state.key) ? shown.state.key : codes[0],
			onKey: ({ key }) => codes.includes(key.id) && onKey(key.id),
			options: {
				name: shown.map.layout,
				single: 'base',
				keys: level ? keys : Object.fromEntries(keys)
			}
		});
		mark(shown, board, geometry, codes);
		link(shown, board, form, null);
		return new Set(codes);
	}

	return { draw, link };
})();
