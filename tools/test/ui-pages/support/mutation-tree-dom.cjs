// tools/test/ui-pages/support/mutation-tree-dom.cjs

/**
 * ==============================================================================
 * MODULE: Tree Operations For The Mutation DOM
 * DESCRIPTION:
 * Gives an element of the shared mutation DOM what a page that builds its own
 * tree uses: append, prepend, replaceChildren, remove, labels and a select
 * whose value is one of its options.
 * ==============================================================================
 */

'use strict';

/** Every element below a root, the root included, in document order. */
function walk(root) {
	return [root, ...root.children.flatMap(walk)];
}

/** Adds the tree operations to one element of makeDocument(). */
function grow(el, doc) {
	const adopt = (node) => {
		node.parentNode = el;
		return node;
	};
	el.append = (...nodes) => el.children.push(...nodes.map(adopt));
	el.prepend = (...nodes) => el.children.unshift(...nodes.map(adopt));
	el.replaceChildren = (...nodes) => {
		el.children = nodes.map(adopt);
		if (el.tagName === 'SELECT') el.value = el.options[0] ? el.options[0].value : '';
	};
	el.remove = () => {
		el.parentNode.children.splice(el.parentNode.children.indexOf(el), 1);
	};
	Object.defineProperty(el, 'lastChild', {
		get: () => el.children[el.children.length - 1] || null
	});
	Object.defineProperty(el, 'labels', {
		get: () => doc.everything().filter((node) => node.tagName === 'LABEL' && node.htmlFor === el.id)
	});
	if (el.tagName === 'SELECT') {
		let chosen = '';
		Object.defineProperty(el, 'options', {
			get: () => walk(el).filter((node) => node.tagName === 'OPTION')
		});
		// As in a browser, a value no option holds selects nothing.
		Object.defineProperty(el, 'value', {
			get: () => chosen,
			set: (next) => {
				chosen = el.options.some((option) => option.value === String(next)) ? String(next) : '';
			}
		});
	}
	return el;
}

module.exports = { grow, walk };
