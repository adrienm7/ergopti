// tools/test/mutation/lib/changelog-element.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Minimal Document
 * DESCRIPTION:
 * The subset of the DOM the changelog page and its renderers use, built from
 * the page's own markup.
 * ==============================================================================
 */

const VOID_TAGS = new Set(['meta', 'link', 'br', 'hr', 'img', 'input']);

// The display preferences and the locale loader are left out: the tests seed the
// catalogue as they would, and nothing of script.js reads them.

/** A text node. */
class TextNode {
	/** @param {string} text Node content. */
	constructor(text) {
		this.data = String(text);
		this.nodeType = 3;
		this.parentNode = null;
	}
	get textContent() {
		return this.data;
	}
}

/** The subset of Element the changelog page and its renderers use. */
class Element {
	/**
	 * @param {string} tag Lower-case tag name.
	 * @param {Object} doc Owning document.
	 */
	constructor(tag, doc) {
		this.tag = tag;
		this.tagName = tag.toUpperCase();
		this.nodeType = 1;
		this.doc = doc;
		this.childNodes = [];
		this.parentNode = null;
		this.attributes = new Map();
		this.listeners = {};
		this.style = { display: '' };
		this.hidden = false;
		this.disabled = false;
		this.title = '';
		this.value = 0;
		this.onclick = null;
		this.onkeydown = null;
		this.textWrites = 0;
		const element = this;
		this.classList = {
			contains: (name) => element.className.split(' ').includes(name),
			add: (name) => element.classList.toggle(name, true),
			toggle(name, force) {
				const names = element.className.split(' ').filter(Boolean);
				const has = names.includes(name);
				const wanted = force === undefined ? !has : !!force;
				if (wanted && !has) names.push(name);
				if (!wanted && has) names.splice(names.indexOf(name), 1);
				element.className = names.join(' ');
				return wanted;
			}
		};
	}
	get className() {
		return this.attributes.get('class') || '';
	}
	set className(value) {
		this.attributes.set('class', String(value));
	}
	get children() {
		return this.childNodes.filter((node) => node instanceof Element);
	}
	get textContent() {
		return this.childNodes.map((node) => node.textContent).join('');
	}
	set textContent(value) {
		this.textWrites += 1;
		this.childNodes = [];
		if (value !== null && value !== undefined && value !== '') {
			this.appendChild(new TextNode(value));
		}
	}
	appendChild(node) {
		node.parentNode = this;
		this.childNodes.push(node);
		return node;
	}
	replaceChildren(...nodes) {
		for (const node of this.childNodes) node.parentNode = null;
		this.childNodes = [];
		for (const node of nodes) this.appendChild(node);
	}
	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}
	getAttribute(name) {
		return this.attributes.has(name) ? this.attributes.get(name) : null;
	}
	removeAttribute(name) {
		this.attributes.delete(name);
	}
	addEventListener(type, listener) {
		(this.listeners[type] = this.listeners[type] || []).push(listener);
	}
	/** A user click: a disabled button takes none, as in a browser. */
	click() {
		if (this.disabled) return;
		const event = { currentTarget: this, target: this, preventDefault() {} };
		for (const listener of this.listeners.click || []) listener(event);
		if (this.onclick) this.onclick(event);
	}
	/**
	 * A key press on this element.
	 * @param {string} key KeyboardEvent.key.
	 * @returns {boolean} Whether the default action was prevented.
	 */
	press(key) {
		let prevented = false;
		this.onkeydown({
			key,
			currentTarget: this,
			preventDefault: () => {
				prevented = true;
			}
		});
		return prevented;
	}
	focus() {
		this.doc.activeElement = this;
	}
	/** Every descendant element, in document order. */
	descendants() {
		return this.children.flatMap((child) => [child, ...child.descendants()]);
	}
}

/**
 * Builds the document of a page.
 * @param {string} html Markup of the page.
 * @param {string[]} omit Ids of elements to leave out.
 * @returns {Object} The document.
 */
function makeDocument(html, omit) {
	const doc = {
		activeElement: null,
		readyState: 'complete',
		listeners: {},
		createElement: (tag) => new Element(tag, doc),
		createTextNode: (text) => new TextNode(text),
		addEventListener(type, listener) {
			(doc.listeners[type] = doc.listeners[type] || []).push(listener);
		},
		getElementById: (id) =>
			doc.root.descendants().find((el) => el.getAttribute('id') === id) || null,
		querySelectorAll(selector) {
			const all = doc.root.descendants();
			if (selector === '[data-i18n]') return all.filter((el) => el.attributes.has('data-i18n'));
			if (selector === '.release-item') {
				return all.filter((el) => el.classList.contains('release-item'));
			}
			throw new Error(`Unsupported selector: ${selector}`);
		}
	};
	doc.root = new Element('#document', doc);
	doc.documentElement = { lang: 'en' };
	const stack = [doc.root];
	const tokens = html
		.replace(/<!--[\s\S]*?-->|<!doctype[^>]*>/gi, '')
		.matchAll(/<\/([a-z0-9]+)\s*>|<([a-z0-9]+)((?:\s+[a-z0-9-]+(?:="[^"]*")?)*)\s*\/?>|([^<]+)/gi);
	for (const [, closing, tag, attrs, text] of tokens) {
		if (closing) stack.pop();
		else if (tag) {
			const el = new Element(tag, doc);
			for (const [, name, value] of attrs.matchAll(/([a-z0-9-]+)(?:="([^"]*)")?/gi)) {
				el.setAttribute(name, value || '');
				if (name === 'hidden') el.hidden = true;
				if (name === 'style' && /display:\s*none/.test(value)) el.style.display = 'none';
			}
			if (!omit.includes(el.getAttribute('id'))) stack[stack.length - 1].appendChild(el);
			if (!VOID_TAGS.has(tag)) stack.push(el);
		} else if (text.trim()) stack[stack.length - 1].appendChild(new TextNode(text.trim()));
	}
	return doc;
}

/**
 * Serializes an element's content as compact markup, to compare whole subtrees.
 * @param {Element|TextNode} node
 * @returns {string}
 */
function markup(node) {
	if (node instanceof TextNode) return node.data;
	const attrs = [...node.attributes].map(([name, value]) => ` ${name}="${value}"`).join('');
	return `<${node.tag}${attrs}>${node.childNodes.map(markup).join('')}</${node.tag}>`;
}

export { makeDocument, markup };
