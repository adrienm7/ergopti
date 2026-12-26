// tools/test/lib/mutation-editor-page-selectors.cjs

/**
 * ==============================================================================
 * MODULE: Small Page Tree — Selectors
 * DESCRIPTION:
 * The CSS selectors the hotstring editor's scripts use: comma lists, descendant
 * chains, tag, #id, .class, [attr], [attr="value"], :checked and :not(). Any
 * other syntax throws, so that a selector the tree cannot read never passes for
 * one that matches nothing.
 * ==============================================================================
 */

'use strict';

const PART =
	/^(?:([a-zA-Z][\w-]*)|#([\w-]+)|\.([\w-]+)|\[([\w-]+)(?:="((?:\\.|[^"])*)")?\]|:(checked)|:not\(([^()]+)\))/;

const cache = new Map();

/** Splits one compound selector into tests. */
function compound(source) {
	const tests = [];
	let rest = source;
	while (rest) {
		const hit = PART.exec(rest);
		if (!hit) throw new Error('unsupported selector: ' + source);
		const [whole, tag, id, cls, attr, value, checked, not] = hit;
		if (tag) tests.push((el) => el.tagName === tag.toUpperCase());
		else if (id) tests.push((el) => el.getAttribute('id') === id);
		else if (cls) tests.push((el) => el.classList.contains(cls));
		else if (attr && value === undefined) tests.push((el) => el.hasAttribute(attr));
		else if (attr) {
			const wanted = value.replace(/\\(.)/g, '$1');
			tests.push((el) => el.getAttribute(attr) === wanted);
		} else if (checked) tests.push((el) => el.checked === true);
		else {
			const inner = compound(not);
			tests.push((el) => !inner(el));
		}
		rest = rest.slice(whole.length);
	}
	return (el) => tests.every((test) => test(el));
}

/** Compiles a selector list. */
function compile(selector) {
	const chains = selector.split(',').map((chain) => chain.trim().split(/\s+/).map(compound));
	return (el) =>
		chains.some((chain) => {
			if (!chain[chain.length - 1](el)) return false;
			let node = el.parentNode;
			for (let i = chain.length - 2; i >= 0; i -= 1) {
				while (node && node.nodeType === 1 && !chain[i](node)) node = node.parentNode;
				if (!node || node.nodeType !== 1) return false;
				node = node.parentNode;
			}
			return true;
		});
}

/**
 * @param {object} el - An element.
 * @param {string} selector - A selector list.
 * @returns {boolean} Whether the element matches.
 */
function matches(el, selector) {
	if (!cache.has(selector)) cache.set(selector, compile(selector));
	return cache.get(selector)(el);
}

module.exports = { matches };
