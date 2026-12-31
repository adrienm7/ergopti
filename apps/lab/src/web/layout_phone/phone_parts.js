// apps/lab/src/web/layout_phone/phone_parts.js

/**
 * ==============================================================================
 * MODULE: The Parts Of The Lab's Phone Page
 * DESCRIPTION:
 * The texts in the language of the phone, and the few elements every view of the
 * page is made of: a button, a field with its label, a dialog.
 *
 * FEATURES & RATIONALE:
 * 1. No text is ever parsed as HTML: a layout brings its own names and signs.
 * 2. A dialog is the system's own <dialog>: the focus stays in it, Escape and the
 *    back gesture close it, and the focus returns where it was.
 * ==============================================================================
 */

/* exported LAYOUT_PHONE_PARTS */
var LAYOUT_PHONE_PARTS = (function () {
	'use strict';

	/**
	 * A text of the page, in the language of the phone.
	 * @param {string} key - The key of the text.
	 * @param {object} [values] - What stands for each {word}.
	 * @returns {string}
	 */
	function t(key, values = {}) {
		const text = (window._i18n_strings || {})[key];
		if (text === undefined) throw new Error(`layout phone: no text ${key}`);
		return text.replace(/\{(\w+)\}/g, (whole, name) =>
			values[name] === undefined ? whole : String(values[name])
		);
	}

	/**
	 * An element with its properties and its children; `attributes` become attributes.
	 * @param {string} tag - The element.
	 * @param {object} [properties] - Its properties.
	 * @param {...(Node|string)} children - What it holds.
	 * @returns {HTMLElement}
	 */
	function el(tag, { attributes = {}, ...properties } = {}, ...children) {
		const node = Object.assign(document.createElement(tag), properties);
		for (const [name, value] of Object.entries(attributes)) node.setAttribute(name, value);
		node.append(...children);
		return node;
	}

	/** A button; the main one of a view is filled. */
	const button = (label, onclick, { main = false, ...properties } = {}) =>
		el('button', {
			type: 'button',
			className: main ? 'lp-button lp-main' : 'lp-button',
			textContent: label,
			onclick,
			...properties
		});

	/** Buttons on a line that goes to the next one when it is full. */
	const actions = (...buttons) => el('div', { className: 'lp-actions' }, ...buttons);

	let fields = 0;

	/** A control under its label, beside it and not around it: a list inside its label would lend it its choices as a name. */
	function labelled(label, control) {
		control.id = `lp-field-${++fields}`;
		return el(
			'div',
			{ className: 'lp-field' },
			el('label', { htmlFor: control.id, textContent: label }),
			control
		);
	}

	/**
	 * A list to choose from.
	 * @param {[string, string][]} options - The value and the words of each.
	 * @param {string} value - The one chosen.
	 * @param {function(string): void} choose - Called with the new value.
	 * @returns {HTMLSelectElement}
	 */
	function select(options, value, choose) {
		const node = el(
			'select',
			{ className: 'lp-input' },
			...options.map(([id, words]) => el('option', { value: id, textContent: words }))
		);
		node.value = value;
		node.addEventListener('change', () => choose(node.value));
		return node;
	}

	/** A line to write signs in: nothing of the keyboard may correct or complete them. */
	function signs(value, change) {
		const node = el('input', {
			type: 'text',
			className: 'lp-input lp-signs',
			value,
			autocomplete: 'off',
			spellcheck: false,
			attributes: { autocapitalize: 'none', autocorrect: 'off', dir: 'auto' }
		});
		node.addEventListener('change', () => change(node.value));
		return node;
	}

	let shown = null;

	/**
	 * Opens a dialog with one title and a way to close it.
	 * @param {string} title - Its title.
	 * @param {Node[]} content - What it holds.
	 * @param {function(): void} [closed] - Called once it is closed.
	 * @returns {{node: HTMLDialogElement, close: function(): void}}
	 */
	function sheet(title, content, closed = () => {}) {
		if (shown) shown.close();
		const heading = el('h2', { id: 'lp-sheet-title', textContent: title });
		const node = el(
			'dialog',
			{ className: 'lp-sheet', attributes: { 'aria-labelledby': heading.id } },
			heading,
			...content
		);
		const one = { node, close: () => node.open && node.close() };
		node.addEventListener('close', () => {
			if (shown === one) shown = null;
			node.remove();
			closed();
		});
		// A touch beside the dialog closes it, as in the applications.
		node.addEventListener('click', (event) => event.target === node && one.close());
		document.body.append(node);
		shown = one;
		node.showModal();
		return one;
	}

	/** Closes the dialog on the screen, if there is one. */
	function closeSheet() {
		if (!shown) return false;
		shown.close();
		return true;
	}

	return Object.freeze({ t, el, button, actions, labelled, select, signs, sheet, closeSheet });
})();
