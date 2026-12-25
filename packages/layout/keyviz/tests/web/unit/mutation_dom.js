// packages/layout/keyviz/tests/web/unit/mutation_dom.js

/**
 * ==============================================================================
 * MODULE: DOM For Mount Tests
 * DESCRIPTION:
 * The part of the browser that src/web/ uses, for Node tests: this package has
 * no dependency and no DOM library is installed. It follows the DOM standard
 * where the board depends on it, and knows nothing of keyviz.
 *
 * FEATURES & RATIONALE:
 * 1. The page is an input: a test says where elements are (document.layout),
 *    their computed styles (document.computed) and what a font measures
 *    (document.measure). Nothing here decides an answer for the board.
 * 2. An exception thrown by a listener leaves dispatchEvent, so that a test
 *    sees it; a browser would only report it.
 * 3. Mutation records are queued as the standard says (a class written again
 *    with the same value is a record), and delivered in a microtask.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { parseKeylayout } from '../../../src/web/index.js';
import {
	HTML_NS,
	checkName,
	FakeEvent,
	Target,
	observers,
	record,
	FakeMutationObserver,
	FakeText,
	FakeParent,
	compile,
	parseInto,
	markupOf,
	reflect
} from './mutation_dom_nodes.js';

export { SVG_NS, FakeEvent } from './mutation_dom_nodes.js';

const dashed = (name) => name.replace(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`);

/** Reads and writes the data attributes of the element behind a dataset. */
const DATASET = {
	get: (element, name) => element.getAttribute(`data-${dashed(name)}`) ?? undefined,
	set(element, name, value) {
		element.setAttribute(`data-${dashed(name)}`, value);
		return true;
	},
	deleteProperty(element, name) {
		element.removeAttribute(`data-${dashed(name)}`);
		return true;
	}
};

class FakeElement extends FakeParent {
	/** Tells the node tree apart from its text nodes. */
	get isElement() {
		return true;
	}

	constructor(ownerDocument, namespaceURI, localName) {
		super(ownerDocument);
		this.namespaceURI = namespaceURI;
		this.localName = localName;
		this.attributes = new Map();
		// Inline declarations, not mirrored in the style attribute.
		this.style = {};
	}

	get dataset() {
		return new Proxy(this, DATASET);
	}

	get classList() {
		const names = () => (this.getAttribute('class') ?? '').split(/\s+/).filter(Boolean);
		// As the standard's update steps: the attribute is written even when it does not change.
		const write = (list) => {
			if (this.hasAttribute('class') || list.length) this.setAttribute('class', list.join(' '));
		};
		return {
			contains: (name) => names().includes(name),
			add: (...added) => write([...new Set([...names(), ...added])]),
			remove: (...removed) => write(names().filter((name) => !removed.includes(name)))
		};
	}

	hasAttribute(name) {
		return this.attributes.has(name);
	}

	getAttribute(name) {
		return this.attributes.get(name) ?? null;
	}

	setAttribute(name, value) {
		checkName(name);
		record(this, 'attributes', this.getAttribute(name));
		this.attributes.set(name, String(value));
	}

	removeAttribute(name) {
		if (!this.attributes.has(name)) return;
		record(this, 'attributes', this.getAttribute(name));
		this.attributes.delete(name);
	}

	get innerHTML() {
		return this.childNodes.map(markupOf).join('');
	}

	set innerHTML(markup) {
		this.replaceChildren();
		parseInto(this, markup);
	}

	get outerHTML() {
		return markupOf(this);
	}

	matches(selector) {
		return compile(selector).some((test) => test(this));
	}

	closest(selector) {
		for (let at = this; at; at = at.parentElement) if (at.matches(selector)) return at;
		return null;
	}

	cloneNode(deep) {
		const copy = this.ownerDocument.createElementNS(this.namespaceURI, this.localName);
		for (const [name, value] of this.attributes) copy.attributes.set(name, value);
		if (deep) copy.append(...this.childNodes.map((node) => node.cloneNode(true)));
		return copy;
	}

	getBoundingClientRect() {
		const { left = 0, top = 0, width = 0, height = 0 } = this.ownerDocument.layout(this) ?? {};
		return { left, top, width, height, right: left + width, bottom: top + height };
	}

	get focusable() {
		return this.hasAttribute('tabindex');
	}

	focus() {
		const document = this.ownerDocument;
		const previous = document.activeElement;
		if (!this.focusable || !this.isConnected || previous === this) return;
		document.focused = this;
		previous.dispatchEvent(new FakeEvent('focusout', { relatedTarget: this }));
		this.dispatchEvent(new FakeEvent('focusin', { relatedTarget: previous }));
	}
}

class FakeHTMLElement extends FakeElement {
	get hidden() {
		return this.hasAttribute('hidden');
	}

	set hidden(value) {
		if (value) this.setAttribute('hidden', '');
		else this.removeAttribute('hidden');
	}

	get focusable() {
		return super.focusable || ['button', 'select', 'input', 'summary'].includes(this.localName);
	}

	click() {
		this.dispatchEvent(new FakeEvent('click'));
	}
}
reflect(FakeHTMLElement.prototype, 'className', 'class');
reflect(FakeElement.prototype, 'id');

class FakeButton extends FakeHTMLElement {}
reflect(FakeButton.prototype, 'type');

class FakeLabel extends FakeHTMLElement {}
reflect(FakeLabel.prototype, 'htmlFor', 'for');

class FakeOption extends FakeHTMLElement {}
reflect(FakeOption.prototype, 'value');

class FakeDetails extends FakeHTMLElement {
	get open() {
		return this.hasAttribute('open');
	}

	set open(value) {
		if (value) this.setAttribute('open', '');
		else this.removeAttribute('open');
	}
}

class FakeSelect extends FakeHTMLElement {
	get value() {
		if (this.chosen === null) return '';
		return (this.children.includes(this.chosen) ? this.chosen : this.children[0])?.value ?? '';
	}

	set value(value) {
		this.chosen = this.children.find((option) => option.value === value) ?? null;
	}
}

/** A link: a click on one with a file name downloads what it points at. */
class FakeAnchor extends FakeHTMLElement {
	click() {
		super.click();
		const { files, downloads } = this.ownerDocument;
		downloads.push({
			name: this.download,
			blob: files.get(this.href),
			connected: this.isConnected
		});
	}
}
reflect(FakeAnchor.prototype, 'href');
reflect(FakeAnchor.prototype, 'download');

/** A canvas whose picture is the list of what was drawn on it. */
class FakeCanvas extends FakeHTMLElement {
	getContext(kind) {
		if (kind !== '2d') return null;
		const { ownerDocument } = this;
		this.drawn = [];
		return {
			font: '10px sans-serif',
			textBaseline: 'alphabetic',
			scale: (x, y) => this.drawn.push(['scale', x, y]),
			drawImage: (image, x, y) => this.drawn.push(['image', image.text, x, y]),
			measureText(text) {
				const asked = { text, font: this.font, baseline: this.textBaseline };
				ownerDocument.measured.push(asked);
				const { ascent, descent, width } = ownerDocument.measure(asked);
				return { actualBoundingBoxAscent: ascent, actualBoundingBoxDescent: descent, width };
			}
		};
	}

	toBlob(callback, type) {
		const { width, height, drawn } = this;
		const picture = this.ownerDocument.encodes ? { width, height, drawn } : null;
		setTimeout(() => callback(picture && new Blob([JSON.stringify(picture)], { type })), 0);
	}
}

const HTML_CLASSES = {
	a: FakeAnchor,
	button: FakeButton,
	canvas: FakeCanvas,
	details: FakeDetails,
	label: FakeLabel,
	option: FakeOption,
	select: FakeSelect
};

// ===============================
// ===============================
// ======= 6/ The Document =======
// ===============================
// ===============================

class FakeDocument extends FakeParent {
	constructor() {
		super(null);
		this.ownerDocument = this;
		this.focused = null;
		// Whether the last input was the keyboard, for :focus-visible.
		this.focusVisible = true;
		this.fonts = new Target();
		// What the test says of the page.
		this.layout = () => null;
		this.computed = () => '';
		this.measure = () => ({ ascent: 0, descent: 0, width: 0 });
		this.pointed = () => null;
		this.encodes = true;
		// What the page did, for the test to read.
		this.measured = [];
		this.downloads = [];
		this.files = new Map();
		this.body = this.createElement('body');
		this.append(this.body);
	}

	get activeElement() {
		return this.focused?.isConnected ? this.focused : this.body;
	}

	createElement(name) {
		return this.createElementNS(HTML_NS, name);
	}

	createElementNS(namespace, name) {
		checkName(name);
		const Class = namespace === HTML_NS ? (HTML_CLASSES[name] ?? FakeHTMLElement) : FakeElement;
		return new Class(this, namespace, name);
	}

	createTextNode(data) {
		return new FakeText(this, data);
	}

	elementFromPoint(x, y) {
		return this.pointed(x, y);
	}
}

/**
 * Puts a page in the globals for one test, and takes it away after.
 * @param {object} t - The test's context.
 * @returns {FakeDocument}
 */
export function openPage(t) {
	const document = new FakeDocument();
	let files = 0;
	const stored = new Map();

	class FakeImage {
		set src(url) {
			const blob = document.files.get(url);
			const draw = async () => {
				this.text = blob?.type === 'image/svg+xml' ? await blob.text() : '';
				const size = /^<svg[^>]* width="([\d.]+)" height="([\d.]+)"/.exec(this.text);
				if (!size) return this.onerror();
				[this.naturalWidth, this.naturalHeight] = [Number(size[1]), Number(size[2])];
				return this.onload();
			};
			setTimeout(draw, 0);
		}
	}

	const page = {
		document,
		MutationObserver: FakeMutationObserver,
		Image: FakeImage,
		CSS: { escape: (text) => String(text).replace(/[^\w-]/g, '\\$&') },
		XMLSerializer: class {
			serializeToString(node) {
				return markupOf(node);
			}
		},
		getComputedStyle: (element) => ({
			getPropertyValue: (name) => document.computed(element, name),
			get backgroundColor() {
				return document.computed(element, 'background-color');
			}
		}),
		sessionStorage: {
			getItem: (key) => stored.get(key) ?? null,
			setItem: (key, value) => stored.set(key, String(value))
		}
	};
	const before = Object.keys(page).map((name) => [
		name,
		Object.getOwnPropertyDescriptor(globalThis, name)
	]);
	for (const [name, value] of Object.entries(page))
		Object.defineProperty(globalThis, name, { value, configurable: true, writable: true });
	const { createObjectURL, revokeObjectURL } = URL;
	URL.createObjectURL = (blob) => {
		const url = `blob:page/${++files}`;
		document.files.set(url, blob);
		return url;
	};
	URL.revokeObjectURL = (url) => document.files.delete(url);
	t.after(() => {
		observers.clear();
		Object.assign(URL, { createObjectURL, revokeObjectURL });
		for (const [name, descriptor] of before)
			if (descriptor) Object.defineProperty(globalThis, name, descriptor);
			else delete globalThis[name];
	});
	return document;
}

// =====================================
// =====================================
// ======= 7/ What A Reader Does =======
// =====================================
// =====================================

/** A small AZERTY with two dead keys: the parser's own fixture. */
export const AZERTY = parseKeylayout(
	fs.readFileSync(
		new URL('../../common/unit/fixtures/azerty_mini.keylayout', import.meta.url),
		'utf8'
	),
	{ convention: 'iso' }
);

/** Lets the timers and the microtasks under way run. */
export const settled = () => new Promise((resolve) => setTimeout(resolve, 5));

/** Sends an event to an element and returns it. */
export function send(target, type, init) {
	const event = new FakeEvent(type, init);
	target.dispatchEvent(event);
	return event;
}

/** The group of a key. */
export const keyOf = (root, id) => root.querySelector(`[data-key-id="${id}"]`);
/** The focusable part of a key. */
export const buttonOf = (root, id) => root.querySelector(`[data-key-id="${id}"] > .keyviz-button`);
/** The keys Tab stops on. */
export const tabStops = (root) =>
	root
		.querySelectorAll('.keyviz-button')
		.filter((button) => button.getAttribute('tabindex') === '0')
		.map((button) => button.parentElement.getAttribute('data-key-id'));
/** The id of the key that has the focus, or null. */
export const focusedKey = () =>
	document.activeElement.closest('[data-key-id]')?.getAttribute('data-key-id') ?? null;

/** An element in a few words, for a message. */
const described = (node) =>
	node instanceof FakeElement
		? `<${node.localName} class="${node.getAttribute('class') ?? ''}">`
		: typeof node;

/**
 * Whether two values are one object. assert.equal would print both when they are
 * not: a node holds its whole page, whose printing takes gigabytes.
 */
export function assertSame(actual, expected, message = 'the same object') {
	assert.ok(actual === expected, `${message}: ${described(actual)}, not ${described(expected)}`);
}

/** Whether two values are two objects, without printing them. */
export function assertOther(actual, other, message = 'another object') {
	assert.ok(actual !== other, `${message}: ${described(actual)}`);
}
