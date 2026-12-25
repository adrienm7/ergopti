// packages/analysis/optimizer/tests/web/unit/support/dom_selectors.js

/**
 * ==============================================================================
 * MODULE: DOM Selectors
 * DESCRIPTION:
 * The selectors the page scripts write, matched on page_dom.js elements; one this
 * file does not know throws.
 * ==============================================================================
 */

'use strict';

const SIMPLE =
	/^(?:([\w*-]+)|#([\w-]+)|\.([\w-]+)|\[([\w-]+)(?:(\*?=)"((?:\\.|[^"\\])*)")?\]|:(checked)|:not\(([^()]+)\))/;

/** One compound selector (`button.lo-link[data-open="editor"]`) as a list of tests. */
function compound(text) {
	// A browser refuses an empty selector; without a test it would match every node.
	if (!text) throw new Error('page_dom: an empty selector');
	const tests = [];
	let rest = text;
	while (rest) {
		const m = SIMPLE.exec(rest);
		if (!m) throw new Error(`page_dom: unsupported selector ${text}`);
		const [whole, tag, id, cls, attr, operator, raw, checked, not] = m;
		const value = raw === undefined ? undefined : raw.replace(/\\(.)/g, '$1');
		if (tag) tests.push((node) => tag === '*' || node.localName === tag.toLowerCase());
		else if (id) tests.push((node) => node.getAttribute('id') === id);
		else if (cls) tests.push((node) => node.classList.contains(cls));
		else if (checked) tests.push((node) => node.checked === true);
		else if (not) {
			const inner = compound(not);
			tests.push((node) => !inner(node));
		} else if (operator === undefined) tests.push((node) => node.hasAttribute(attr));
		else if (operator === '=') tests.push((node) => node.getAttribute(attr) === value);
		else tests.push((node) => (node.getAttribute(attr) || '').includes(value));
		rest = rest.slice(whole.length);
	}
	return (node) => tests.every((test) => test(node));
}

/** One complex selector as its steps, last first: a test and whether its parent must match next. */
function steps(text) {
	const out = [];
	let child = false;
	for (const part of text.trim().split(/\s+(?![^[]*\])/)) {
		if (part === '>') {
			child = true;
			continue;
		}
		const test = part === ':scope' ? (node, scope) => node === scope : compound(part);
		out.unshift({ test, child: false });
		if (child) out[0].child = true;
		child = false;
	}
	return out;
}

const compiled = new Map();
/** Whether a node matches a selector list, read from `scope` (:scope). */
function matches(node, selector, scope) {
	if (!compiled.has(selector)) compiled.set(selector, selector.split(/,(?![^[]*\])/).map(steps));
	const from = (at, chain, i) => {
		if (!chain[i].test(at, scope)) return false;
		if (i === chain.length - 1) return true;
		if (chain[i].child) return Boolean(at.parentElement) && from(at.parentElement, chain, i + 1);
		for (let up = at.parentElement; up; up = up.parentElement)
			if (from(up, chain, i + 1)) return true;
		return false;
	};
	return compiled.get(selector).some((chain) => from(node, chain, 0));
}

module.exports = { matches };
