// apps/lab/src/web/layout_editor/editor_view.js

/**
 * ==============================================================================
 * MODULE: Layout Editor View
 * DESCRIPTION:
 * What the editor page keeps or works out to draw itself again: what was typed
 * in the key editor and chosen to fill a layer, the level a layer holds, what a
 * dead key rule answers to, what one side of a difference types and the name of
 * a key when no system is known.
 *
 * FEATURES & RATIONALE:
 * 1. The page redraws from the document alone, so what is chosen or typed and
 *    not applied lives here, one instance per mounted editor.
 * 2. The helpers that work something out are pure: the page passes what they
 *    read and how it names it.
 * ==============================================================================
 */

const LayoutEditorView = (function () {
	'use strict';

	// The fields a button of their panel applies: nothing else keeps what is typed there.
	const APPLIED_FIELDS = [
		'le-layer-id',
		'le-magic-after',
		'le-magic-types',
		'le-magic-fallback',
		'le-key-name',
		'le-virtual-key',
		'le-tap-text',
		'le-threshold',
		'le-win-flags',
		'le-nls-function',
		'le-mod-id',
		'le-mod-keys',
		'le-dead-id',
		'le-dead-terminator',
		'le-rule-input',
		'le-rule-output'
	]
		.map((id) => `#${id}`)
		.join(',');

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
	 * The name a key is printed with; one that no system-free name covers (the Win
	 * key) takes the name each system prints.
	 * @param {string} code
	 * @param {string[]} platforms - The systems to ask, none when one is known.
	 * @param {function(string=): string} nameOn - The key's name on a system, or
	 *   without one; the code when it has none.
	 * @returns {string}
	 */
	function keyName(code, platforms, nameOn) {
		const name = nameOn();
		if (name !== code) return name;
		const names = platforms.map(nameOn).filter((each) => each !== code);
		return names.length ? [...new Set(names)].join(' / ') : code;
	}

	/**
	 * What is typed in the panels' fields and not applied, over the redraws.
	 * @returns {{holdTyped: Function, giveTyped: Function}}
	 */
	function typedFields() {
		// The applied fields: what they were drawn with, and what was typed over it.
		const typed = { of: [], drawn: new Map(), held: new Map() };

		/**
		 * Holds what is typed in the panels' fields before a redraw replaces them.
		 * @param {Element} root - The editor.
		 */
		function holdTyped(root) {
			for (const field of root.querySelectorAll(APPLIED_FIELDS)) {
				// A field its panel added since: what it started with is not known.
				if (!typed.drawn.has(field.id)) continue;
				if (field.value === typed.drawn.get(field.id)) typed.held.delete(field.id);
				else typed.held.set(field.id, field.value);
			}
		}

		/**
		 * Gives the redrawn fields what was typed in them.
		 * @param {Element} root - The editor.
		 * @param {Array<*>} of - Document and what is chosen in it: a change of one
		 *   means the text was applied, or belongs to something else.
		 */
		function giveTyped(root, of) {
			if (!of.every((part, index) => part === typed.of[index])) typed.held.clear();
			typed.of = of;
			typed.drawn.clear();
			for (const field of root.querySelectorAll(APPLIED_FIELDS)) {
				typed.drawn.set(field.id, field.value);
				if (typed.held.has(field.id)) field.value = typed.held.get(field.id);
			}
		}

		return { holdTyped, giveTyped };
	}

	/**
	 * Calls back when an element's width changes, to the pixel, its first one
	 * included; a change of height alone says nothing. Never called by a browser
	 * without ResizeObserver.
	 * @param {Element} element - The element watched.
	 * @param {function(): void} changed - Called inside the observer: it must not write layout.
	 */
	function onWidthChange(element, changed) {
		if (typeof ResizeObserver !== 'function') return;
		let last = -1;
		new ResizeObserver((entries) => {
			const width = Math.round(entries[0].contentRect.width);
			if (width === last) return;
			last = width;
			changed();
		}).observe(element);
	}

	/**
	 * What one mounted editor keeps over its redraws.
	 * @returns {{keyDraft: Function, fillSelects: Function, holdTyped: Function, giveTyped: Function}}
	 */
	function create() {
		// The key editor last drawn: what it edits and how to read its fields.
		let drawn = null;
		const fill = { source: null, level: null };

		/**
		 * The draft of a key editor about to be drawn.
		 * @param {Array<*>} of - Document, key, layer and platform edited: another
		 *   one starts from its own mapping.
		 * @returns {{kind: (string|undefined), keep: Function}} The kind left
		 *   chosen, keep(kindNow, area, fields), to call once the fields are
		 *   drawn: it gives them back what they held, and follow(next), which
		 *   returns the next document and lets the draft go on in it.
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
					if (kept)
						controls().forEach((control, index) => {
							const held = kept.values[index];
							if (typeof held === 'boolean') control.checked = held;
							else control.value = held;
						});
					const values = () => controls().map((c) => (c.type === 'checkbox' ? c.checked : c.value));
					drawn = { of, read: () => ({ kind: kindNow(), values: values() }) };
				},
				follow(next) {
					drawn.of = [next, ...of.slice(1)];
					return next;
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

		return { keyDraft, fillSelects, ...typedFields() };
	}

	return { create, keyName, levelOf, onWidthChange, ruleInput, typedMapping };
})();
