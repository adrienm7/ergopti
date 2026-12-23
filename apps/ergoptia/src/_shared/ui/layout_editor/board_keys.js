// apps/lab/src/web/layout_editor/board_keys.js

/**
 * ==============================================================================
 * MODULE: Layout Editor Board Keys
 * DESCRIPTION:
 * What a layer such as the navigation one shows on the drawn keyboard, so that
 * it reads at a glance: on each key a sign over short words (keyviz
 * keys[id].action) and the character it usually types, the keys that hold the
 * layer, the mappings of this computer's own system, and whether the Esc and F
 * row is worth drawing.
 *
 * FEATURES & RATIONALE:
 * 1. Pure: it reads a document through the view it is given and draws nothing.
 * 2. On « All systems » a key mapped for one system alone looks empty; the
 *    mapping of this computer's system is shown there, and named so.
 * ==============================================================================
 */

const LayoutEditorBoardKeys = (function () {
	'use strict';

	const BASE = 'base';
	const SOFT_HYPHEN = /\u00AD/g;

	// The Esc and F1 to F12 row, which few use: hidden until asked for (maintainer, 2026-12-23).
	const FUNCTION_ROW = Object.freeze([
		'Escape',
		...Array.from({ length: 12 }, (_, index) => `F${index + 1}`)
	]);

	/**
	 * The reader of one drawing of the board.
	 * @param {object} view
	 * @param {object} view.doc - An editable source.
	 * @param {string|null} view.layer - The layer drawn, null for none.
	 * @param {string|null} view.platform - The system edited, null for all.
	 * @param {string|undefined} view.ownPlatform - This computer's system, when the page knows it.
	 * @param {object} view.data - LAYER_EDITOR_DATA.
	 * @param {Function} view.t - The page's translator.
	 * @param {function(string): string} view.keyName - A key's name, or its base character.
	 * @param {function(object): string} view.legend - A mapping's whole label.
	 */
	function reader({ doc, layer, platform, ownPlatform, data, t, keyName, legend }) {
		const characters = new Set(data.keys.filter((key) => key.character).map((key) => key.code));

		/** A key's mapping, or this computer's own where all systems are edited. */
		function mapping(code) {
			if (!layer) return null;
			return (
				LayoutEditorModel.mappingAt(doc, layer, code, platform) ||
				(!platform && ownPlatform
					? LayoutEditorModel.mappingAt(doc, layer, code, ownPlatform)
					: null)
			);
		}

		/** The keys that hold the drawn layer, none for the base layer. */
		function holding() {
			const shown = (doc.layers || []).find((each) => each.id === layer);
			const required = new Set((shown && shown.required) || []);
			return new Set(
				(doc.modifiers || []).filter(({ id }) => required.has(id)).flatMap(({ keys }) => keys || [])
			);
		}

		/** The character a key types on the base layer, for the corner of another layer's key. */
		function usualCharacter(code) {
			if (layer === BASE || !characters.has(code)) return '';
			const text = keyName(code);
			return text === code || Array.from(text).length > 1 ? '' : text.toUpperCase();
		}

		/** The sign and words of an action, or of a key or shortcut it sends. */
		function caption(found, label) {
			if (LayoutEditorModel.kindOf(found) === 'action')
				return LayerModel.actionCaption(found.action, data, t);
			const chord = (found.modifiers || []).length > 0;
			return chord
				? { words: label.split('+').join('+ ') }
				: { sign: label, words: t('layer_short.key') };
		}

		/**
		 * What a key that runs an action or sends a key shows, with only the
		 * texts it has, as keyviz takes them; null for any other mapping.
		 */
		function action(code, found) {
			if (!found || !['action', 'key'].includes(LayoutEditorModel.kindOf(found))) return null;
			const name = legend(found);
			const texts = { ...caption(found, name), name, corner: usualCharacter(code) };
			return Object.fromEntries(Object.entries(texts).filter(([, text]) => text));
		}

		/** Whether the Esc and F row is drawn: as asked, else (null) when the layer uses it. */
		const showsFunctionRow = (asked) =>
			asked === null ? FUNCTION_ROW.some((code) => mapping(code)) : asked;

		return { mapping, holding, action, showsFunctionRow };
	}

	/** The characters a mapping types, for the magnifier: its text, not a symbol. */
	function characters(found, doc) {
		const kind = found && LayoutEditorModel.kindOf(found);
		if (kind === 'text') return found.text;
		if (kind !== 'dead_key') return '';
		const dead = (doc.dead_keys || []).find((entry) => entry.id === found.dead_key);
		return (dead && dead.terminator) || '';
	}

	/** Each drawn key's row from the top and rank from the left, said by the page's words. */
	function positionsOf(keys, form, say) {
		const place = (key) => key.geometry[form];
		const rows = [...new Set(keys.map((key) => place(key).row))].sort((a, b) => a - b);
		return new Map(
			rows.flatMap((row, r) =>
				keys
					.filter((key) => place(key).row === row)
					.sort((a, b) => place(a).col - place(b).col)
					.map((key, c) => [key.code, say(r + 1, c + 1)])
			)
		);
	}

	/**
	 * The keys of a board, where they are, and their keyviz geometry.
	 * @param {{form: string, data: object, hidden: Set<string>, functionRow: boolean}} board -
	 *   hidden: the keys the keyboard's format lacks; functionRow: draw the Esc and F row.
	 * @param {object} KEYS - The Lab's keyboards (keyviz_board.js).
	 * @param {function(number, number): string} say - A row and a rank, in words.
	 * @returns {{keys: object[], geometry: object, remap: object, units: number,
	 *   positions: Map<string, string>}} units is the board's width in keys.
	 */
	function shape({ form, data, hidden, functionRow }, KEYS, say) {
		const keys = data.keys.filter(
			(key) =>
				key.kind === 'key' &&
				key.geometry &&
				key.geometry[form] &&
				!hidden.has(key.code) &&
				(functionRow || !FUNCTION_ROW.includes(key.code))
		);
		const { geometry, remap } = KEYS.placesGeometry(
			`le_${form.replace(/[^a-z0-9_]/gi, '_').toLowerCase()}`,
			keys.map((key) => {
				const g = key.geometry[form];
				const place = { code: key.code, x: g.col, y: g.row, w: g.width, h: g.height || 1 };
				// The ISO Enter's lower row (bottom_col, bottom_width): keyviz draws its L.
				if (typeof g.bottom_col === 'number') place.bottom = { x: g.bottom_col, w: g.bottom_width };
				return place;
			})
		);
		const units = Math.max(...geometry.keys.map((key) => key.x + (key.w || 1)));
		return { keys, geometry, remap, units, positions: positionsOf(keys, form, say) };
	}

	/** A text without the places where it may break on a key. */
	const whole = (text) => text.replace(SOFT_HYPHEN, '');

	return { characters, reader, shape, whole };
})();
