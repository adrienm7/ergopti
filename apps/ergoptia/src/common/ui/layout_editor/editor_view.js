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

	// The panels whose fields wait for their own button. The other fields either
	// act as they change or are kept by the page's state.
	const WAITING_PANELS = [
		'#le-magic',
		'#le-group-key',
		'#le-group-tap_hold',
		'#le-windows',
		'#le-modifiers',
		'#le-dead-keys'
	];

	/** Whether two lists name the same things, in the same order. */
	const sameParts = (before, now) => before.every((part, index) => part === now[index]);

	/** What a field holds. */
	const held = (control) => (control.type === 'checkbox' ? control.checked : control.value);

	/** Gives a field back what it held. */
	function restore(control, value) {
		if (control.type === 'checkbox') control.checked = value;
		else control.value = value;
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
	 * @returns {function(Element, object, object, function(): void): void}
	 */
	function redrawer() {
		// What the panels last drawn edit.
		let last = null;

		// A panel of the same thing draws the same fields. A file cannot be set.
		const fields = (root, id) =>
			[...root.querySelectorAll(`${id} input, ${id} select`)].filter((c) => c.type !== 'file');

		/**
		 * Draws the page again, and gives the fields of the waiting panels what
		 * they held, unless they now edit another document, key or dead key.
		 * @param {Element} root - The editor's element.
		 * @param {object} doc - The document shown.
		 * @param {object} state - The page's state.
		 * @param {function(): void} draw - Draws the page from both.
		 */
		return function redraw(root, doc, state, draw) {
			const of = [doc, state.selected, state.layer, state.platform, state.deadKey];
			const same = last && sameParts(last, of);
			last = of;
			const typed = same ? WAITING_PANELS.map((id) => [id, fields(root, id).map(held)]) : [];
			draw();
			for (const [id, values] of typed)
				fields(root, id).forEach((control, index) => {
					if (index < values.length) restore(control, values[index]);
				});
		};
	}

	/**
	 * What one mounted editor keeps over its redraws.
	 * @returns {{keyDraft: Function, redraw: Function, fillSelects: Function}}
	 */
	function create() {
		// The key editor last drawn: what it edits and how to read its fields.
		let drawn = null;
		// Whether the edit under way leaves the key editor's own fields to apply.
		let crossing = false;
		const fill = { source: null, level: null };

		/**
		 * The draft of a key editor about to be drawn.
		 * @param {Array<*>} of - Document, key, layer and platform edited: another
		 *   one starts from its own mapping.
		 * @returns {{kind: (string|undefined), keep: Function, across: Function}} The kind left
		 *   chosen, keep(kindNow, area, fields), to call once the fields are
		 *   drawn: it gives them back what they held, and across(edit), which
		 *   makes an edit of the document that leaves the key as it is.
		 */
		function keyDraft(of) {
			if (drawn && crossing) drawn.of[0] = of[0];
			const same = drawn && sameParts(drawn.of, of);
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
					if (kept)
						controls().forEach((control, index) => {
							restore(control, kept.values[index]);
						});
					const values = () => controls().map(held);
					drawn = { of, read: () => ({ kind: kindNow(), values: values() }) };
				},
				across(edit) {
					crossing = true;
					try {
						edit();
					} finally {
						crossing = false;
					}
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
