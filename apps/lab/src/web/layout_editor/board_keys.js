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
 * 1. Pure: it reads a document through the view it is given, and builds its one
 *    row of buttons with the page's element maker.
 * 2. A keyboard drawn may lack a key the layer uses (the ErgoDox's thumb keys
 *    have no fixed one), or draw it too small to press (Apple's half-height
 *    arrows): those keys are listed, for the page to offer them.
 * 3. On « All systems » a key mapped for one system alone looks empty; the
 *    mapping of this computer's system is shown there, and named so. The preview
 *    types by the same rule: what is drawn is what is typed (maintainer, 2026-12-31).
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

	// The keyboards of keyviz the editor draws beside the registry's own.
	const SHIPPED_FORMS = Object.freeze(['apple_iso', 'apple_ansi', 'ergodox']);

	/**
	 * The boards the editor draws, each with its name: the registry's ANSI and
	 * ISO, the JIS and ABNT ones of keyboard_forms.json (LayoutSource.KEYBOARDS),
	 * and keyviz's own, which carry their maker's name in every language.
	 * @param {object} KEYS - The Lab's keyboards (keyviz_board.js).
	 * @param {function(string): string} nameOf - The name of a registry board.
	 * @returns {string[][]} [form, name] pairs.
	 */
	const forms = (KEYS, nameOf) => [
		...['iso', 'ansi', ...LayoutSource.KEYBOARDS].map((form) => [form, nameOf(form)]),
		...SHIPPED_FORMS.map((form) => [form, KEYS.shippedGeometry(form).name])
	];

	/**
	 * What the board draws on a key, and so what the preview types: its mapping for
	 * the system edited. Where every system is, the shared mapping, else this
	 * computer's own, never another system's.
	 * @param {object} doc - An editable source.
	 * @param {string} layer - The layer drawn.
	 * @param {string} code - The key.
	 * @param {string|null} platform - The system edited, null for all.
	 * @param {string|undefined} ownPlatform - This computer's system, when the page knows it.
	 * @returns {{mapping: object, scope: string}|null}
	 */
	function drawnMapping(doc, layer, code, platform, ownPlatform) {
		const found = LayoutEditorModel.mappingAt(doc, layer, code, platform);
		return found || platform ? found : LayoutEditorModel.mappingAt(doc, layer, code, ownPlatform);
	}

	/** A copy of a source where each key holds what is drawn on it, and none is set for one system. */
	function drawnSource(doc, ownPlatform) {
		const drawn = JSON.parse(JSON.stringify(doc));
		// A kept import may have no layer.
		if (!drawn.layers) return drawn;
		for (const layer of drawn.layers) {
			const own = (layer.platform_keys || {})[ownPlatform] || {};
			for (const code of Object.keys(own))
				layer.keys[code] = drawnMapping(doc, layer.id, code, null, ownPlatform).mapping;
			delete layer.platform_keys;
		}
		return drawn;
	}

	/**
	 * The source the preview types: the one edited where a system is chosen, else
	 * as the board draws it for all; the same object until the source changes.
	 * @param {string|undefined} ownPlatform - This computer's system, when the page knows it.
	 * @returns {function(object, string|null): object} Takes the source and the system edited.
	 */
	function typedSources(ownPlatform) {
		let kept = {};
		return (doc, platform) => {
			if (platform) return doc;
			if (kept.doc !== doc) kept = { doc, source: drawnSource(doc, ownPlatform) };
			return kept.source;
		};
	}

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
			return layer ? drawnMapping(doc, layer, code, platform, ownPlatform) : null;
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
			return chord ? { words: label } : { sign: label, words: t('layer_short.key') };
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

		/**
		 * The keys a board does not draw, of a keyboard's size, that the layer uses or
		 * is held by; and, used or not, those it draws too small to press.
		 */
		function offBoard(drawn, small, hidden) {
			const held = holding();
			return data.keys.filter(
				({ kind, code, geometry }) =>
					kind === 'key' &&
					geometry &&
					!hidden.has(code) &&
					(small.has(code) || (!drawn.has(code) && (held.has(code) || mapping(code))))
			);
		}

		/** Whether the Esc and F row is drawn: as asked, else (null) when the layer uses it. */
		const showsFunctionRow = (asked) =>
			asked === null ? FUNCTION_ROW.some((code) => mapping(code)) : asked;

		return { mapping, holding, action, offBoard, showsFunctionRow };
	}

	/** The characters a mapping types, for the magnifier: its text, not a symbol. */
	function characters(found, doc) {
		const kind = found && LayoutEditorModel.kindOf(found);
		if (kind === 'text') return found.text;
		if (kind !== 'dead_key') return '';
		const dead = (doc.dead_keys || []).find((entry) => entry.id === found.dead_key);
		return (dead && dead.terminator) || '';
	}

	/** The keys by row then column, each with its row and rank said by the page's words. */
	function positionsOf(places, say) {
		const rows = [...new Set([...places.values()].map(({ row }) => row))].sort((a, b) => a - b);
		return new Map(
			rows.flatMap((row, r) =>
				[...places]
					.filter(([, place]) => place.row === row)
					.sort(([, a], [, b]) => a.col - b.col)
					.map(([code], c) => [code, say(r + 1, c + 1)])
			)
		);
	}

	/** A keyviz keyboard, and the place of each of its keys that has a code. */
	function shippedShape({ form, functionRow }, KEYS) {
		const geometry = KEYS.shippedGeometry(form, { functionRow });
		const named = geometry.keys.filter((key) => key.code);
		// The columns of a split keyboard are shifted by less than a key.
		return {
			geometry,
			remap: {},
			places: new Map(named.map((key) => [key.id, { row: Math.floor(key.y), col: key.x }]))
		};
	}

	/** A keyboard of the registry, less the blocks its size lacks. */
	function registryShape({ form, data, hidden, functionRow }, KEYS) {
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
		return {
			geometry,
			remap,
			places: new Map(keys.map(({ code, geometry: at }) => [code, at[form]]))
		};
	}

	/**
	 * The keys of a board, where they are, and their keyviz geometry.
	 * @param {{form: string, data: object, hidden: Set<string>, functionRow: boolean}} board -
	 *   hidden: the keys the keyboard's size lacks; functionRow: draw the Esc and F row.
	 * @param {object} KEYS - The Lab's keyboards (keyviz_board.js).
	 * @param {function(number, number): string} say - A row and a rank, in words.
	 * @returns {{keys: object[], geometry: object, remap: object, units: number,
	 *   positions: Map<string, string>, small: Set<string>, fixed: Map<string, string>}} The keys and
	 *   positions by row, then column; units is the board's width in keys; fixed: the
	 *   keys of the keyboard itself (Fn), which no layout maps, with their name;
	 *   small: the keys under one unit high, too small a target (WCAG 2.5.5).
	 */
	function shape(board, KEYS, say) {
		const shipped = SHIPPED_FORMS.includes(board.form);
		const { geometry, remap, places } = (shipped ? shippedShape : registryShape)(board, KEYS);
		const positions = positionsOf(places, say);
		const byCode = new Map(
			board.data.keys.filter(({ kind }) => kind === 'key').map((key) => [key.code, key])
		);
		const codes = [...positions.keys()];
		const legends = new Map(geometry.keys.map((key) => [key.id, key.legend]));
		// A key goes by its code until the catalogue of words arrives.
		const words = KEYS.labels().legends;
		return {
			keys: codes.filter((code) => byCode.has(code)).map((code) => byCode.get(code)),
			small: new Set(geometry.keys.filter((key) => key.h < 1).map((key) => key.id)),
			fixed: new Map(
				codes
					.filter((code) => !byCode.has(code))
					.map((code) => [code, words[legends.get(code)] || code])
			),
			geometry,
			remap,
			units: Math.max(...geometry.keys.map((key) => key.x + (key.w || 1))),
			positions
		};
	}

	/**
	 * The keys no drawing shows, each as a button that says what it does.
	 * @param {Function} el - The page's element maker.
	 * @param {object[]} keys
	 * @param {{sign: Function, says: Function, selected: string|null, choose: Function}} page
	 * @returns {Element}
	 */
	function buttons(el, keys, { sign, says, selected, choose }) {
		const button = ({ code }) =>
			el(
				'button',
				{
					type: 'button',
					class: `le-chip${code === selected ? ' selected' : ''}`,
					'data-code': code,
					onclick: () => choose(code)
				},
				[el('b', { 'aria-hidden': 'true', text: sign(code) }), ` ${says(code)}`]
			);
		return el('p', { class: 'le-media' }, keys.map(button));
	}

	/** A text without the places where it may break on a key. */
	const whole = (text) => text.replace(SOFT_HYPHEN, '');

	return { buttons, characters, forms, reader, shape, typedSources, whole };
})();
