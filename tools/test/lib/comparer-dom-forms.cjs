// tools/test/lib/comparer-dom-forms.cjs

/**
 * ==============================================================================
 * MODULE: Controls of the Comparer's Test DOM
 * DESCRIPTION:
 * What a control does: a reader's click and its default action, a canvas's
 * context, the values, selections and checks of form elements, and the
 * properties that reflect an attribute.
 * ==============================================================================
 */

'use strict';

const { Event } = require('./comparer-dom-events.cjs');
const { Element } = require('./comparer-dom-element.cjs');

class Controls {
	/** A reader's click: the default action of a control, then its events. */
	click(init) {
		if (this.disabled) return;
		const type = this.localName === 'input' ? this.type : '';
		const before = this.checked;
		if (type === 'checkbox') this.checked = !this.checked;
		if (type === 'radio') this.checked = true;
		const event = new Event('click', { bubbles: true, cancelable: true, button: 0, ...init });
		this.dispatchEvent(event);
		if (event.defaultPrevented) {
			if (type === 'checkbox' || type === 'radio') this.checked = before;
			return;
		}
		if ((type === 'checkbox' || type === 'radio') && this.checked !== before) {
			this.dispatchEvent(new Event('input', { bubbles: true }));
			this.dispatchEvent(new Event('change', { bubbles: true }));
		}
		if (this.localName === 'summary' && this.parentElement) {
			const details = this.parentElement;
			details.open = !details.open;
			details.dispatchEvent(new Event('toggle'));
		}
		if (this.localName === 'a' && this.hasAttribute('download'))
			this.ownerDocument.downloads.push({ name: this.getAttribute('download'), href: this.href });
	}

	select() {
		this.focus();
	}

	/**
	 * A canvas's 2D context: text measures by its length, and every other call
	 * is recorded in `element.drawn` for a test to read.
	 */
	getContext(kind) {
		if (this.localName !== 'canvas')
			throw new Error(`comparer-dom: ${this.localName} draws nothing`);
		if (kind !== '2d') return null;
		if (!this.drawn) this.drawn = [];
		const element = this;
		return new Proxy(
			{
				measureText: (text) => ({
					width: 6 * String(text).length,
					actualBoundingBoxAscent: 8,
					actualBoundingBoxDescent: 2,
					actualBoundingBoxLeft: 0,
					actualBoundingBoxRight: 6 * String(text).length
				})
			},
			{
				get: (target, name) =>
					name in target ? target[name] : (...args) => element.drawn.push([name, ...args]),
				set: (target, name, value) => {
					target[name] = value;
					return true;
				}
			}
		);
	}

	toBlob(callback, type) {
		setImmediate(() => callback(new Blob(['canvas'], { type: type || 'image/png' })));
	}

	setSelectionRange() {}

	setPointerCapture() {}

	releasePointerCapture() {}

	get isContentEditable() {
		return this.getAttribute('contenteditable') === 'true';
	}

	// ------ Form state ------

	get type() {
		const given = this.getAttribute('type');
		if (given !== null) return given;
		if (this.localName === 'input') return 'text';
		if (this.localName === 'button') return 'submit';
		if (this.localName === 'select') return 'select-one';
		return '';
	}

	set type(value) {
		this.setAttribute('type', value);
	}

	get options() {
		return Array.from(this.descendants()).filter((e) => e.localName === 'option');
	}

	get selectedOptions() {
		return this.options.filter((option) => option.selected);
	}

	get selectedIndex() {
		return this.options.findIndex((option) => option.selected);
	}

	set selectedIndex(index) {
		this.options.forEach((option, i) => (option.chosen = i === index));
		this.chosenNone = index < 0;
	}

	get selected() {
		const select = this.closest('select');
		if (!select) return Boolean(this.chosen);
		const options = select.options;
		const chosen = options.filter((option) => option.chosen);
		if (chosen.length > 0) return chosen[chosen.length - 1] === this;
		if (select.chosenNone) return false;
		const marked = options.filter((option) => option.hasAttribute('selected'));
		return (marked[marked.length - 1] || options[0]) === this;
	}

	set selected(value) {
		const select = this.closest('select');
		if (select && value) for (const option of select.options) option.chosen = false;
		this.chosen = Boolean(value);
	}

	get value() {
		if (this.localName === 'select') {
			const option = this.selectedOptions[0];
			return option ? option.value : '';
		}
		if (this.localName === 'option') {
			const value = this.getAttribute('value');
			return value === null ? this.textContent.trim() : value;
		}
		if (this.entered !== undefined) return this.entered;
		if (this.localName === 'textarea') return this.textContent;
		const value = this.getAttribute('value');
		if (value !== null) return value;
		if (this.type === 'checkbox' || this.type === 'radio') return 'on';
		if (this.type === 'range') return '50';
		return '';
	}

	set value(value) {
		const text = value === null || value === undefined ? '' : String(value);
		if (this.localName === 'select') {
			const options = this.options;
			const index = options.findIndex((option) => option.value === text);
			options.forEach((option, i) => (option.chosen = i === index));
			this.chosenNone = index < 0;
		} else if (this.localName === 'option' || this.localName === 'button')
			this.setAttribute('value', text);
		else if (this.type === 'number' && text.trim() !== '' && !Number.isFinite(Number(text)))
			this.entered = '';
		else if (this.type === 'checkbox' || this.type === 'radio') this.setAttribute('value', text);
		else this.entered = text;
	}

	get valueAsNumber() {
		return this.value === '' ? NaN : Number(this.value);
	}

	get checked() {
		return this.isChecked === undefined ? this.hasAttribute('checked') : this.isChecked;
	}

	set checked(value) {
		this.isChecked = Boolean(value);
		if (!this.isChecked || this.type !== 'radio') return;
		const name = this.getAttribute('name');
		if (!name) return;
		let root = this;
		while (root.parentNode && root.localName !== 'form') root = root.parentNode;
		for (const other of root.descendants())
			if (other !== this && other.type === 'radio' && other.getAttribute('name') === name)
				other.isChecked = false;
	}
}

const members = Object.getOwnPropertyDescriptors(Controls.prototype);
delete members.constructor;
Object.defineProperties(Element.prototype, members);

const reflectText = {
	id: 'id',
	className: 'class',
	title: 'title',
	placeholder: 'placeholder',
	name: 'name',
	href: 'href',
	src: 'src',
	alt: 'alt',
	htmlFor: 'for',
	rel: 'rel',
	lang: 'lang',
	dir: 'dir',
	download: 'download',
	accept: 'accept',
	role: 'role',
	min: 'min',
	max: 'max',
	step: 'step',
	target: 'target',
	autocomplete: 'autocomplete'
};
for (const [property, attribute] of Object.entries(reflectText))
	Object.defineProperty(Element.prototype, property, {
		configurable: true,
		get() {
			return this.getAttribute(attribute) || '';
		},
		set(value) {
			this.setAttribute(attribute, value);
		}
	});
for (const [property, attribute] of Object.entries({
	hidden: 'hidden',
	disabled: 'disabled',
	open: 'open',
	multiple: 'multiple',
	required: 'required',
	readOnly: 'readonly',
	spellcheck: 'spellcheck',
	autofocus: 'autofocus',
	draggable: 'draggable'
}))
	Object.defineProperty(Element.prototype, property, {
		configurable: true,
		get() {
			return this.hasAttribute(attribute);
		},
		set(value) {
			this.toggleAttribute(attribute, Boolean(value));
		}
	});
for (const property of ['tabIndex', 'colSpan', 'rowSpan', 'maxLength'])
	Object.defineProperty(Element.prototype, property, {
		configurable: true,
		get() {
			const value = this.getAttribute(property.toLowerCase());
			return value === null
				? property === 'colSpan' || property === 'rowSpan'
					? 1
					: -1
				: Number(value);
		},
		set(value) {
			this.setAttribute(property.toLowerCase(), value);
		}
	});
