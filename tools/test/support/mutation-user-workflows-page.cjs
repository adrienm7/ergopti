// tools/test/support/mutation-user-workflows-page.cjs

/**
 * ==============================================================================
 * MODULE: User Workflows Page Harness
 * DESCRIPTION:
 * Runs the workflow editor (_shared/ui/user_workflows/) and its model outside a
 * browser: the real index.html parsed into a small document, the real host
 * bridge, model and page script in one vm context, and a recording host.
 *
 * FEATURES & RATIONALE:
 * 1. The document keeps the browser rules the page leans on: only attached
 *    elements are found by id, a select takes the value of one of its options
 *    or none, a disabled or detached control takes no focus, events bubble.
 * 2. outline() writes a subtree as text, attributes included, so one exact
 *    comparison covers every visible effect of a render.
 * 3. A message is copied when it is posted: the page keeps editing its document.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { REPO_ROOT, shared } = require('../../lib/paths.cjs');
const { withMutant } = require('./mutant-sandbox.cjs');

const PAGE_DIR = 'user_workflows';
const BRIDGE_NAME = 'hsWorkflows';

const VOID_TAGS = new Set(['meta', 'link', 'input', 'img', 'br']);
const FOCUSABLE_TAGS = new Set(['button', 'input', 'select', 'textarea']);
/** What the type property answers when the attribute is missing. */
const DEFAULT_TYPES = { button: 'submit', input: 'text' };
/** Attributes that a property of the same name mirrors as a string. */
const STRING_PROPERTIES = ['id', 'src', 'alt', 'min', 'max', 'step', 'rows'];
const FLAG_PROPERTIES = ['hidden', 'disabled'];

/** @param {string} name A file of _shared/ui. @returns {string} Its text. */
const readUi = (name) => fs.readFileSync(shared('ui', ...name.split('/')), 'utf8');

/** @param {string} relative A path under _shared. @returns {*} The decoded JSON file. */
const readSharedJson = (relative) =>
	JSON.parse(fs.readFileSync(shared(...relative.split('/')), 'utf8'));

/** @param {*} value @returns {*} A copy whose objects belong to this realm. */
const plain = (value) => (value === undefined ? undefined : JSON.parse(JSON.stringify(value)));

// ==========================================
// ==========================================
// ======= 1/ Document ======================
// ==========================================
// ==========================================

/**
 * Compiles a selector: compound ones (tag, #id, .class and [attribute] parts),
 * separated by commas.
 * @param {string} selector
 * @returns {function(Element): boolean}
 */
function compileSelector(selector) {
	const matchers = selector.split(',').map((part) => compileCompound(part.trim()));
	return (element) => matchers.some((matches) => matches(element));
}

/**
 * Compiles one compound selector.
 * @param {string} selector
 * @returns {function(Element): boolean}
 */
function compileCompound(selector) {
	if (!/^(?:[a-z][\w-]*)?(?:#[\w-]+|\.[\w-]+|\[[\w-]+\])*$/.test(selector) || selector === '')
		throw new Error(`SyntaxError: '${selector}' is not a selector this document knows`);
	const tag = /^[a-z][\w-]*/.exec(selector)?.[0];
	const parts = [...selector.matchAll(/([#.])([\w-]+)|\[([\w-]+)\]/g)];
	return (element) =>
		(!tag || element.tag === tag) &&
		parts.every(([, sign, name, attribute]) => {
			if (attribute) return element.attributes.has(attribute);
			return sign === '#' ? element.id === name : element.classList.contains(name);
		});
}

/** One element of the small document. */
class Element {
	/**
	 * @param {string} tag
	 * @param {object} document The owner document.
	 */
	constructor(tag, document) {
		this.tag = tag;
		this.ownerDocument = document;
		this.attributes = new Map();
		this.childNodes = [];
		this.parentNode = null;
		this.listeners = {};
		this.typed = '';
		this.selectedIndex = -1;
	}

	get tagName() {
		return this.tag.toUpperCase();
	}

	get children() {
		return this.childNodes.filter((node) => node instanceof Element);
	}

	get firstElementChild() {
		return this.children[0] || null;
	}

	/** Every descendant element, in document order. */
	get descendants() {
		return this.children.flatMap((child) => [child, ...child.descendants]);
	}

	get isConnected() {
		let at = this;
		while (at.parentNode) at = at.parentNode;
		return at === this.ownerDocument.root;
	}

	getAttribute(name) {
		return this.attributes.has(name) ? this.attributes.get(name) : null;
	}

	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}

	get className() {
		return this.getAttribute('class') || '';
	}

	set className(value) {
		this.setAttribute('class', value);
	}

	get htmlFor() {
		return this.getAttribute('for') || '';
	}

	set htmlFor(value) {
		this.setAttribute('for', value);
	}

	get type() {
		return this.getAttribute('type') || DEFAULT_TYPES[this.tag] || '';
	}

	set type(value) {
		this.setAttribute('type', value);
	}

	get classList() {
		const read = () => this.className.split(/\s+/).filter(Boolean);
		const write = (names) => (this.className = names.join(' '));
		return {
			contains: (name) => read().includes(name),
			add: (name) => write([...new Set([...read(), name])]),
			remove: (name) => write(read().filter((other) => other !== name)),
			toggle: (name, on) =>
				write(on ? [...new Set([...read(), name])] : read().filter((other) => other !== name))
		};
	}

	/** The data-* attributes, by their one-word names. */
	get dataset() {
		return new Proxy(this, {
			get: (element, key) => element.attributes.get('data-' + key),
			set(element, key, value) {
				element.setAttribute('data-' + key, value);
				return true;
			}
		});
	}

	get textContent() {
		return this.childNodes
			.map((node) => (node instanceof Element ? node.textContent : node))
			.join('');
	}

	set textContent(value) {
		this.replaceChildren(...(value === undefined || value === null ? [] : [String(value)]));
	}

	get value() {
		if (this.tag === 'option') return this.getAttribute('value') ?? this.textContent;
		if (this.tag === 'select') return this.children[this.selectedIndex]?.value ?? '';
		return this.typed;
	}

	set value(value) {
		if (this.tag === 'option') this.setAttribute('value', value);
		else if (this.tag === 'select')
			this.selectedIndex = this.children.findIndex((option) => option.value === String(value));
		else this.typed = String(value);
	}

	append(...nodes) {
		for (const node of nodes) {
			if (node instanceof Element) {
				if (node.parentNode)
					node.parentNode.childNodes = node.parentNode.childNodes.filter((other) => other !== node);
				node.parentNode = this;
			}
			this.childNodes.push(node instanceof Element ? node : String(node));
		}
		if (this.tag === 'select' && this.selectedIndex < 0 && this.children.length > 0)
			this.selectedIndex = 0;
	}

	appendChild(node) {
		if (!(node instanceof Element)) throw new TypeError('appendChild needs an element');
		this.append(node);
		return node;
	}

	replaceChildren(...nodes) {
		for (const child of this.children) child.parentNode = null;
		this.childNodes = [];
		this.append(...nodes);
	}

	cloneNode(deep = false) {
		const copy = new Element(this.tag, this.ownerDocument);
		for (const [name, value] of this.attributes) copy.attributes.set(name, value);
		if (deep)
			copy.append(
				...this.childNodes.map((node) => (node instanceof Element ? node.cloneNode(true) : node))
			);
		return copy;
	}

	querySelectorAll(selector) {
		return this.descendants.filter(compileSelector(selector));
	}

	querySelector(selector) {
		return this.querySelectorAll(selector)[0] || null;
	}

	addEventListener(type, listener) {
		(this.listeners[type] = this.listeners[type] || []).push(listener);
	}

	focus() {
		if (!FOCUSABLE_TAGS.has(this.tag) || this.disabled || !this.isConnected) return;
		for (let at = this; at; at = at.parentNode) if (at.hidden) return;
		this.ownerDocument.focused = this;
	}

	scrollIntoView(options) {
		this.ownerDocument.scrolled.push([this.id, plain(options)]);
	}
}

for (const name of STRING_PROPERTIES) {
	Object.defineProperty(Element.prototype, name, {
		get() {
			return this.getAttribute(name) || '';
		},
		set(value) {
			this.setAttribute(name, value);
		}
	});
}
for (const name of FLAG_PROPERTIES) {
	Object.defineProperty(Element.prototype, name, {
		get() {
			return this.attributes.has(name);
		},
		set(on) {
			if (on) this.setAttribute(name, '');
			else this.attributes.delete(name);
		}
	});
}

/** The document over one parsed page. */
class Document {
	/** @param {string} html The page's markup. */
	constructor(html) {
		this.root = new Element('#document', this);
		this.listeners = {};
		this.focused = null;
		this.scrolled = [];
		this.parse(html);
	}

	/** Reads well-formed markup; a template keeps its nodes in its own content. */
	parse(html) {
		const stack = [this.root];
		for (const [, close, tag, attributes, text] of html.matchAll(
			/<!--[^]*?-->|<!doctype[^>]*>|<(\/?)([a-z][a-z0-9]*)([^>]*)>|([^<]+)/g
		)) {
			const parent = stack[stack.length - 1];
			if (text !== undefined) {
				if (text.trim() !== '') parent.append(text.trim());
			} else if (close) {
				if (stack.pop().tag !== (tag === 'template' ? '#fragment' : tag))
					throw new Error(`unbalanced </${tag}> in the page`);
			} else if (tag) {
				const element = this.createElement(tag);
				for (const [, name, value] of attributes.matchAll(/([\w-]+)(?:="([^"]*)")?/g))
					element.setAttribute(name, value ?? '');
				parent.append(element);
				if (tag === 'template') {
					element.content = new Element('#fragment', this);
					stack.push(element.content);
				} else if (!VOID_TAGS.has(tag)) stack.push(element);
			}
		}
		if (stack.length !== 1) throw new Error('unclosed element in the page');
	}

	createElement(tag) {
		if (!/^[a-z][a-z0-9]*$/.test(tag)) throw new Error(`InvalidCharacterError: '${tag}'`);
		return new Element(tag, this);
	}

	getElementById(id) {
		return this.root.descendants.find((element) => id !== '' && element.id === id) || null;
	}

	querySelectorAll(selector) {
		return this.root.querySelectorAll(selector);
	}

	querySelector(selector) {
		return this.root.querySelector(selector);
	}

	addEventListener(type, listener) {
		(this.listeners[type] = this.listeners[type] || []).push(listener);
	}

	get title() {
		return this.root.querySelector('title').textContent;
	}

	set title(value) {
		this.root.querySelector('title').textContent = value;
	}

	/** The id of the focused element, or its tag; null once it left the page. */
	get focusedId() {
		if (!this.focused || !this.focused.isConnected) return null;
		return this.focused.id || this.focused.className || this.focused.tag;
	}
}

/**
 * Dispatches a bubbling event, on a disabled or detached element too, as a
 * scripted dispatchEvent() does.
 * @param {Element|Document} target
 * @param {string} type
 * @param {object} [init] Further event fields.
 * @returns {object} The event, with what its listeners did to it.
 */
function dispatch(target, type, init = {}) {
	const event = {
		type,
		target,
		defaultPrevented: false,
		stopped: false,
		preventDefault() {
			this.defaultPrevented = true;
		},
		stopPropagation() {
			this.stopped = true;
		},
		...init
	};
	let last = null;
	for (let at = target; at && !event.stopped; at = at.parentNode) {
		for (const listener of at.listeners[type] || []) listener.call(at, event);
		last = at;
	}
	const document = target.ownerDocument;
	if (!event.stopped && document && last === document.root)
		for (const listener of document.listeners[type] || []) listener.call(document, event);
	return event;
}

/**
 * Writes one element and its descendants as indented lines:
 * tag, then its attributes in name order, its value, and its own text.
 * @param {Element} element
 * @param {string} [indent]
 * @returns {Array<string>}
 */
function outline(element, indent = '') {
	const attributes = [...element.attributes]
		.filter(([name]) => name !== 'class' && name !== 'id' && !name.startsWith('data-i18n'))
		.sort(([a], [b]) => (a < b ? -1 : 1))
		.map(([name, value]) =>
			value === '' && name !== 'value' && name !== 'type' ? name : `${name}=${value}`
		);
	if (element.tag === 'select') attributes.push(`selected=${element.selectedIndex}`);
	if (element.tag === 'input' || element.tag === 'textarea')
		attributes.push(`value=${element.value}`);
	const text = element.childNodes.filter((node) => !(node instanceof Element)).join('');
	const line =
		indent +
		element.tag +
		(element.id && '#' + element.id) +
		element.className.replace(/(^|\s+)(?=\S)/g, '.') +
		(attributes.length > 0 ? ` [${attributes.join('; ')}]` : '') +
		(text === '' ? '' : ` "${text}"`);
	return [line, ...element.children.flatMap((child) => outline(child, indent + '  '))];
}

// ==========================================
// ==========================================
// ======= 2/ Page ==========================
// ==========================================
// ==========================================

const CATALOGUE = readSharedJson('shortcuts/data/workflows/steps.json');
const VOCABULARY = readSharedJson('shortcuts/data/actions/send_keys.json');
const TIMINGS = { wait_max_ms: 600000 };

/**
 * One recognisable text per key of the window, with the placeholders the
 * translated text takes: « editor.moved » reads « <editor.moved {1}> ».
 */
const STRINGS = Object.fromEntries(
	Object.entries(
		JSON.parse(
			fs.readFileSync(
				path.join(REPO_ROOT, 'packages', 'services', 'i18n', 'locales', 'en.json'),
				'utf8'
			)
		)
	)
		.filter(([key]) => key.startsWith('workflows.'))
		.map(([key, text]) => {
			const slots = [...new Set(text.match(/\{\d+\}/g) || [])].sort();
			return [key, `<${[key.slice('workflows.'.length), ...slots].join(' ')}>`];
		})
);

/**
 * Loads the window as its host does, up to its « ready » message.
 * @param {object} [options]
 * @param {Array<number>} [options.random] What Math.random() answers, in order.
 * @returns {object} The page: its document, its window, its messages and its gestures.
 */
function loadPage({ random = [] } = {}) {
	const document = new Document(readUi(`${PAGE_DIR}/index.html`));
	const messages = [];
	const sandbox = withMutant({
		document,
		console: {
			error(...parts) {
				throw new Error(parts.map(String).join(' '));
			}
		},
		webkit: {
			messageHandlers: {
				[BRIDGE_NAME]: { postMessage: (message) => messages.push(plain(message)) }
			}
		}
	});
	sandbox.window = sandbox;
	const context = vm.createContext(sandbox);
	const draws = [...random];
	vm.runInContext('Math', context).random = () => {
		if (draws.length === 0) throw new Error('the page drew more random numbers than expected');
		return draws.shift();
	};
	for (const file of ['host_bridge.js', 'workflow_model.js', `${PAGE_DIR}/script.js`])
		vm.runInContext(readUi(file), context, { filename: file });

	const page = {
		document,
		window: sandbox,
		messages,
		draws,
		/** @param {string} id @returns {Element} The attached element, or a failure. */
		byId(id) {
			const element = document.getElementById(id);
			if (!element) throw new Error(`no #${id} in the page`);
			return element;
		},
		/** Takes the messages posted since the last call. */
		take: () => messages.splice(0),
		/** Presses an enabled button. */
		click(target) {
			const element = typeof target === 'string' ? page.byId(target) : target;
			if (element.disabled) throw new Error(`#${element.id} is disabled`);
			return dispatch(element, 'click');
		},
		/** Sets a control as a person does, then sends its change event. */
		change(target, value) {
			const element = typeof target === 'string' ? page.byId(target) : target;
			element.value = value;
			return dispatch(element, 'change');
		},
		/** The status line: its text, and whether it reads as an error. */
		status() {
			const element = page.byId('status');
			return [element.textContent, element.classList.contains('error')];
		},
		/** The titles of the root steps, in order. */
		titles: () =>
			page
				.byId('steps')
				.children.filter((element) => element.classList.contains('step'))
				.map((element) => element.querySelector('.step-title').textContent),
		/** Sends the host's first data; the document is kept, and edited, by the page. */
		init(data = {}) {
			sandbox.initData({
				strings: STRINGS,
				catalogue: CATALOGUE,
				vocabulary: VOCABULARY,
				timings: TIMINGS,
				...data
			});
			page.take();
			return page;
		}
	};
	return page;
}

/**
 * Opens the window on workflows, the first one selected.
 * @param {Array<object>} workflows Kept and edited by the page.
 * @param {object} [data] Further first data.
 * @param {object} [options] Those of loadPage().
 * @returns {object} The page.
 */
const openPage = (workflows, data = {}, options = {}) =>
	loadPage(options).init({ doc: { schema_version: 1, workflows }, ...data });

/**
 * @param {Array<object>} [steps]
 * @param {object} [extra] Fields over the defaults.
 * @returns {object} A workflow the model accepts.
 */
const workflow = (steps = [], extra = {}) => ({
	id: 'wf_a',
	name: 'Alpha',
	origin: 'local',
	steps,
	...extra
});

// ==========================================
// ==========================================
// ======= 3/ Model =========================
// ==========================================
// ==========================================

/** @returns {object} The API of a freshly loaded workflow_model.js. */
function loadModel() {
	const context = vm.createContext(withMutant({}));
	vm.runInContext(readUi('workflow_model.js'), context, { filename: 'workflow_model.js' });
	return context.ErgoptiWorkflowModel;
}

module.exports = {
	CATALOGUE,
	STRINGS,
	TIMINGS,
	VOCABULARY,
	dispatch,
	loadModel,
	loadPage,
	openPage,
	outline,
	plain,
	workflow
};
