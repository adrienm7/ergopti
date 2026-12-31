// tools/test/mutation/tools/test_runners/lib/tiny_document.js

/**
 * ==============================================================================
 * MODULE: A Tiny Document
 * DESCRIPTION:
 * The few parts of a page the screen reader adapters touch from inside it: elements
 * found by an id or an attribute, a focus that may lie in a shadow tree, and
 * observers told of a change. A page runs its functions on it.
 * ==============================================================================
 */

/** An element with its attributes, and how it is found again. */
function element(tagName = 'DIV', more = {}) {
	const attributes = new Map();
	return {
		tagName,
		attributes,
		style: {},
		isConnected: true,
		textContent: '',
		shown: true,
		setAttribute: (name, value) => attributes.set(name, value),
		removeAttribute: (name) => attributes.delete(name),
		checkVisibility() {
			return this.shown;
		},
		...more
	};
}

/**
 * Builds a document.
 * @returns {object} `globals` for the page's functions, and the parts the test plays.
 */
export function tinyDocument() {
	const children = [];
	const observers = new Set();
	const selected = [];
	const body = element('BODY', {
		blur() {},
		prepend(child) {
			children.unshift(child);
			child.remove = () => children.splice(children.indexOf(child), 1);
		}
	});
	const find = (selector) => {
		selected.push(selector);
		const attribute = /^\[([\w-]+)\]$/.exec(selector)?.[1];
		return children.filter((child) =>
			attribute
				? child.attributes.has(attribute)
				: selector === `#${child.id}` || selector.includes('aria-live')
		);
	};
	const document = {
		body,
		documentElement: element('HTML'),
		activeElement: body,
		hasFocus: () => true,
		createElement: (name) => element(name.toUpperCase()),
		getElementById: (id) => children.find((child) => child.id === id) ?? null,
		querySelector: (selector) => find(selector)[0] ?? null,
		querySelectorAll: find
	};
	class MutationObserver {
		constructor(told) {
			this.told = told;
		}
		observe(...watched) {
			this.watched = watched;
			observers.add(this);
		}
		disconnect() {
			observers.delete(this);
		}
	}
	return {
		...{ document, body, children, observers, selected, element },
		globals: { document, window: {}, MutationObserver },
		change: () => [...observers].forEach(({ told }) => told())
	};
}

/** A page that runs its functions on a document, whose body and marks read as told. */
export function tinyPage(dom, { snapshot = '', marked = '- button "Save"', frames } = {}) {
	const asked = [];
	const run = async (job, given) => job(given);
	const locator = (name) => ({
		ariaSnapshot: async (options) => {
			asked.push([name, options]);
			// Playwright refuses a name two elements answer to.
			const answers = name === 'body' ? 1 : dom.document.querySelectorAll(name).length;
			if (answers > 1) throw new Error(`${name} names ${answers} elements`);
			return name === 'body' ? snapshot : marked;
		},
		evaluate: async (job) => dom.document.querySelectorAll(name).map(job),
		...Object.fromEntries(['focus', 'click', 'blur', 'waitFor'].map((act) => [act, async () => {}]))
	});
	const page = {
		asked,
		keys: [],
		title: async () => 'My page',
		bringToFront: async () => {},
		evaluate: run,
		locator,
		keyboard: { press: async (key) => page.keys.push(key) }
	};
	page.frames = () => frames ?? [page];
	return page;
}
