// apps/lab/src/web/layout_editor/editor_view.js

/**
 * ==============================================================================
 * MODULE: Layout Editor View
 * DESCRIPTION:
 * What the editor page keeps or works out to draw itself again: what was typed
 * in the key editor and chosen to fill a layer, the level a layer holds, what a
 * dead key rule answers to and what one side of a difference types.
 *
 * FEATURES & RATIONALE:
 * 1. The page redraws from the document alone, so what is chosen or typed and
 *    not applied lives here, one instance per mounted editor.
 * 2. The helpers are pure: the page passes what they read and how it names it.
 * ==============================================================================
 */

const LayoutEditorView = (function () {
	'use strict';

	const ofWindows = (doc) => doc.windows || {};
	const magicTables = (doc) => doc.magic || [];
	const deadKeys = (doc) => doc.dead_keys || [];
	const place = (state) => [state.selected, state.layer, state.platform];

	// The fields that wait for their own button, and what they are about: what is chosen
	// on the page and the part of the document their button changes. The other fields
	// either act as they change or are kept by the page's state.
	const WAITING_FIELDS = [
		[
			'#le-magic-after, #le-magic-types',
			(doc, state) => [place(state), magicTables(doc).map((table) => table.rules)]
		],
		[
			'#le-magic-fallback',
			(doc, state) => [place(state), magicTables(doc).map((table) => table.fallback)]
		],
		[
			'#le-group-key input, #le-group-key select',
			(doc, state) => [place(state), (doc.keys || {})[state.selected]]
		],
		[
			'#le-group-tap_hold input, #le-group-tap_hold select',
			(doc, state) => [
				place(state),
				(doc.tap_holds || []).find((entry) => entry.key === state.selected)
			]
		],
		['#le-win-locale, #le-win-layout-id, #le-win-dll-name', (doc) => (doc.exports || {}).windows],
		['#le-win-flags', (doc) => ofWindows(doc).flags],
		[
			'#le-nls-key, #le-nls-function, #le-nls-parameter, #le-windows input[type="checkbox"]',
			(doc) => ofWindows(doc).nls
		],
		['#le-mod-id, #le-mod-mode, #le-mod-keys', (doc) => doc.modifiers],
		[
			'#le-dead-id, #le-dead-terminator',
			(doc) => deadKeys(doc).map((entry) => [entry.id, entry.terminator])
		],
		[
			'#le-rule-input, #le-rule-output, #le-rule-next',
			(doc, state) => deadKeys(doc).find((entry) => entry.id === state.deadKey)
		]
	];

	/** What tells a field from the others of its panel, whatever is drawn beside it. */
	const nameOf = (control) => control.id || control.value;

	/** What each field holds, by its name. */
	const heldBy = (controls) =>
		new Map(controls.map((c) => [nameOf(c), c.type === 'checkbox' ? c.checked : c.value]));

	/** Gives the fields back what they held; a choice no longer offered stays as drawn. */
	function giveBack(controls, held) {
		for (const control of controls) {
			const value = held.get(nameOf(control));
			if (value === undefined) continue;
			if (control.type === 'checkbox') control.checked = value;
			else if (
				control.tagName !== 'SELECT' ||
				[...control.options].some((option) => option.value === value)
			)
				control.value = value;
		}
	}

	/**
	 * The usual level a layer of the document holds, or undefined. Matched by id:
	 * the model hands out a fresh copy of its layers on every call.
	 * @param {string} id - The layer's id.
	 * @param {object[]} levels - LayoutSourceIO.LEVEL_LAYERS.
	 * @param {function(object): (object|null)} layerOf - The layer holding a level.
	 * @returns {object|undefined}
	 */
	function levelOf(id, levels, layerOf) {
		return levels.find((level) => {
			const layer = layerOf(level);
			return layer !== null && layer.id === id;
		});
	}

	/**
	 * The text of a rule's input cell: the text typed, or the dead key pressed.
	 * @param {object} rule - A dead key rule.
	 * @param {function(string): string} visible - A text made visible.
	 * @param {function(object): string} spoken - A mapping in words.
	 * @returns {string}
	 */
	function ruleInput(rule, visible, spoken) {
		if (rule.input_dead_key === undefined) return visible(rule.input);
		return spoken({ dead_key: rule.input_dead_key });
	}

	/**
	 * What one side of a difference types: its own entry, else, on a row of one
	 * OS, the mapping every OS shares.
	 * @param {object} doc - The side's document.
	 * @param {object} change - A row of LayoutEditorModel.differences.
	 * @param {object|null} own - The side's entry at the row's scope.
	 * @returns {object|null}
	 */
	function typedMapping(doc, change, own) {
		if (own || change.scope === 'all') return own;
		const layer = (doc.layers || []).find((entry) => entry.id === change.layer);
		return (layer && layer.keys[change.code]) || null;
	}

	/**
	 * How one mounted editor draws itself again without losing what was typed in
	 * its panels.
	 * @returns {function(Element, number, object, function(): void): void}
	 */
	function redrawer() {
		// What the fields last drawn were about.
		let last = [];

		const fields = (root, selector) => [...root.querySelectorAll(selector)];

		/**
		 * Draws the page again, and gives the waiting fields what they held, unless
		 * they are now about something else: another document, key or dead key, or
		 * their own part of the document applied or undone.
		 * @param {Element} root - The editor's element.
		 * @param {number} lineage - Which document is shown, whatever its edits.
		 * @param {object} state - The page's state.
		 * @param {function(): void} draw - Draws the page from it.
		 */
		return function redraw(root, lineage, state, draw) {
			const doc = state.history.current();
			const now = WAITING_FIELDS.map(([, about]) => JSON.stringify([lineage, about(doc, state)]));
			const typed = WAITING_FIELDS.filter((_, index) => last[index] === now[index]).map(
				([selector]) => [selector, heldBy(fields(root, selector))]
			);
			last = now;
			draw();
			for (const [selector, held] of typed) giveBack(fields(root, selector), held);
		};
	}

	/**
	 * What one mounted editor keeps over its redraws.
	 * @returns {{keyDraft: Function, redraw: Function, fillSelects: Function}}
	 */
	function create() {
		// The key editor last drawn: what it edits and how to read its fields.
		let drawn = null;
		const fill = { source: null, level: null };

		/**
		 * The draft of a key editor about to be drawn.
		 * @param {Array<*>} of - Document, key, layer and platform edited, and the
		 *   mapping as text: another one, or a mapping that changed, starts again.
		 * @returns {{kind: (string|undefined), keep: Function}} The kind left chosen,
		 *   and keep(kindNow, area, fields), to call once the fields are drawn: it
		 *   gives them back what they held.
		 */
		function keyDraft(of) {
			const same = drawn && drawn.of.every((part, index) => part === of[index]);
			const kept = same ? drawn.read() : null;
			return {
				kind: kept ? kept.kind : undefined,
				keep(kindNow, area, inputs, checks) {
					const controls = () => [
						...Object.values(inputs),
						...checks.map((label) => label.firstChild),
						// The palette's two fields, drawn with the text field alone.
						...area.querySelectorAll('#le-codepoint'),
						...area.querySelectorAll('#le-locate')
					];
					if (kept) giveBack(controls(), kept.held);
					drawn = { of, read: () => ({ kind: kindNow(), held: heldBy(controls()) }) };
				}
			};
		}

		/**
		 * The source and level drop-downs of « Fill », keeping what was chosen.
		 * @param {Function} select - The page's drop-down maker.
		 * @param {string[][]} sources - [id, name] pairs.
		 * @param {string[][]} levels - [id, name] pairs.
		 * @returns {Element[]} The source drop-down, then the level one.
		 */
		function fillSelects(select, sources, levels) {
			const chosen = (key, options, id) =>
				select(
					options,
					fill[key],
					(value) => {
						fill[key] = value;
					},
					{ id }
				);
			return [
				chosen('source', sources, 'le-fill-source'),
				chosen('level', levels, 'le-fill-level')
			];
		}

		return { keyDraft, redraw: redrawer(), fillSelects };
	}

	return { create, levelOf, ruleInput, typedMapping };
})();
