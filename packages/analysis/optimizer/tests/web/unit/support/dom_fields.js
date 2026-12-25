// packages/analysis/optimizer/tests/web/unit/support/dom_fields.js

/**
 * ==============================================================================
 * MODULE: DOM Fields
 * DESCRIPTION:
 * How an element answers as a form field (its value, its options, its tick), takes
 * the focus and a click, and says its box: a browser's rules, those that refuse
 * included.
 * ==============================================================================
 */

'use strict';

const { Target } = require('./dom_events.js');

/** What an element does as a form field, a focus holder and a box. */
class FieldNode extends Target {
	get options() {
		if (this.localName !== 'select') return undefined;
		return this.querySelectorAll('option');
	}

	get value() {
		if (this.localName === 'select') {
			const chosen = this.chosenOption();
			return chosen ? chosen.value : '';
		}
		if (this.localName === 'option') return this.getAttribute('value') ?? this.textContent;
		if (this.localName === 'progress' || this.localName === 'meter')
			return Number(this.getAttribute('value') || 0);
		if (this.localName === 'output') return this.textContent;
		if (this.typed !== undefined) return this.typed;
		if (this.localName === 'textarea') return this.textContent;
		const written = this.getAttribute('value');
		if (written !== null) return written;
		return this.type === 'checkbox' || this.type === 'radio' ? 'on' : '';
	}

	set value(value) {
		if (this.localName === 'select') {
			this.picked = this.options.find((option) => option.value === String(value)) || 'none';
			this.refusedOptions = undefined;
		} else if (this.localName === 'output') this.textContent = value;
		else if (this.localName === 'progress' || this.localName === 'meter') {
			if (!Number.isFinite(Number(value))) throw new TypeError(`page_dom: value ${value}`);
			this.setAttribute('value', value);
		} else if (['option', 'button', 'li'].includes(this.localName))
			this.setAttribute('value', value);
		else if (this.type === 'checkbox' || this.type === 'radio') this.setAttribute('value', value);
		else this.typed = this.clean(String(value));
	}

	/** A field's value as its type keeps it. */
	clean(text) {
		if (this.type !== 'number' && this.type !== 'range') return text;
		const valid = /^-?\d*\.?\d+(e[-+]?\d+)?$/i.test(text);
		if (this.type === 'number') return valid ? text : '';
		const low = Number(this.getAttribute('min') || 0);
		const high = Number(this.getAttribute('max') || 100);
		const asked = valid ? Number(text) : (low + high) / 2;
		return String(Math.max(low, Math.min(high, asked)));
	}

	/** The option a select shows: the one chosen, else its first. */
	chosenOption() {
		const options = this.options;
		if (this.picked === 'none') return options.length === 0 ? null : this.resetOption(options);
		if (options.includes(this.picked)) return this.picked;
		return options.find((option) => option.hasAttribute('selected')) || options[0] || null;
	}

	/** A value no option had leaves nothing chosen while the same options stay. */
	resetOption(options) {
		if (this.refusedOptions === undefined) this.refusedOptions = options;
		const same =
			options.length === this.refusedOptions.length &&
			options.every((option, i) => option === this.refusedOptions[i]);
		if (same) return null;
		this.picked = undefined;
		this.refusedOptions = undefined;
		return options[0];
	}

	get checked() {
		if (this.localName !== 'input') return undefined;
		return this.ticked === undefined ? this.hasAttribute('checked') : this.ticked;
	}

	set checked(on) {
		this.ticked = Boolean(on);
		if (!this.ticked || this.type !== 'radio') return;
		let top = this;
		while (top.parentElement) top = top.parentElement;
		for (const node of top.descendants())
			if (node !== this && node.type === 'radio' && node.name === this.name) node.ticked = false;
	}

	// Focus, clicks and boxes

	/** Whether the node or one above it is hidden or a disabled field. */
	get reachable() {
		if (this.disabled) return false;
		for (let up = this; up; up = up.parentElement) if (up.hidden) return false;
		return this.isConnected;
	}

	focus(options) {
		if (!this.reachable) return;
		this.ownerDocument.focused = this;
		this.ownerDocument.focusCalls.push({ id: this.id, options });
	}

	blur() {
		if (this.ownerDocument.focused === this) this.ownerDocument.focused = null;
	}

	click() {
		if (this.disabled) return;
		const box = this.localName === 'input' && (this.type === 'checkbox' || this.type === 'radio');
		const before = this.checked;
		if (box) this.checked = this.type === 'radio' ? true : !before;
		this.dispatchEvent({ type: 'click', bubbles: true });
		if (box && this.checked !== before) this.dispatchEvent({ type: 'change', bubbles: true });
	}

	scrollIntoView(options) {
		this.ownerDocument.scrollCalls.push({ node: this, options });
	}

	get clientWidth() {
		return this.reachableBox ? this.ownerDocument.boxWidth : 0;
	}

	get reachableBox() {
		for (let up = this; up; up = up.parentElement) if (up.hidden) return false;
		return this.isConnected;
	}

	getBoundingClientRect() {
		const width = this.clientWidth;
		return { left: 0, top: 0, right: width, bottom: 0, x: 0, y: 0, width, height: 0 };
	}

	/** A canvas measures a text as half an em a character, at the font size it is given. */
	getContext(kind) {
		if (this.localName !== 'canvas' || kind !== '2d')
			throw new Error(`page_dom: no ${kind} context`);
		return {
			font: '10px sans-serif',
			measureText(text) {
				const size = Number(/([\d.]+)px/.exec(this.font)[1]);
				const width = (Array.from(text).length * size) / 2;
				return {
					width,
					actualBoundingBoxLeft: 0,
					actualBoundingBoxRight: width,
					actualBoundingBoxAscent: size * 0.7,
					actualBoundingBoxDescent: 0
				};
			}
		};
	}

	getClientRects() {
		return this.reachableBox ? [this.getBoundingClientRect()] : [];
	}
}

module.exports = { FieldNode };
