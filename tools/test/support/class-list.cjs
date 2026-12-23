// tools/test/support/class-list.cjs

/**
 * ==============================================================================
 * MODULE: Class List Test Double
 * DESCRIPTION:
 * The classList of an element for the page tests that run a window's script
 * against a minimal DOM. It holds its classes, so a test can assert that a
 * state class was set and that the class styling the element is still there.
 * ==============================================================================
 */

'use strict';

/**
 * Creates a classList.
 * @param {string} [initial] The element's class attribute.
 * @returns {{add: Function, remove: Function, toggle: Function, contains: Function, value: string}}
 */
function createClassList(initial = '') {
	const classes = new Set(initial.split(/\s+/).filter(Boolean));
	return {
		add: (...names) => names.forEach((name) => classes.add(name)),
		remove: (...names) => names.forEach((name) => classes.delete(name)),
		toggle(name, on = !classes.has(name)) {
			if (on) classes.add(name);
			else classes.delete(name);
			return on;
		},
		contains: (name) => classes.has(name),
		get value() {
			return [...classes].join(' ');
		}
	};
}

module.exports = { createClassList };
