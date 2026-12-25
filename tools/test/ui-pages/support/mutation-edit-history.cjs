// tools/test/ui-pages/support/mutation-edit-history.cjs

/**
 * ==============================================================================
 * MODULE: Edit History Test Module
 * DESCRIPTION:
 * Loads _shared/ui/edit_history.js in a VM over a recording element, with the
 * steps its mutation tests name.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const SOURCE = path.join(shared('ui'), 'edit_history.js');

/** A DOM element recording what the controls do to it. */
function element(tag) {
	const attributes = {};
	const listeners = {};
	return {
		tag,
		attributes,
		listeners,
		children: [],
		setAttribute(name, value) {
			attributes[name] = value;
		},
		addEventListener(type, listener) {
			listeners[type] = listener;
		},
		append(...nodes) {
			this.children.push(...nodes);
		}
	};
}

/** Loads the module in a fresh VM. */
function load() {
	const context = vm.createContext(withMutant({ document: { createElement: element } }));
	vm.runInContext(fs.readFileSync(SOURCE, 'utf8'), context, { filename: SOURCE });
	return context.ERGOPTI_EDIT_HISTORY;
}

const H = load();
/** A copy in this realm, for deep comparisons of VM objects. */
const plain = (value) => JSON.parse(JSON.stringify(value));
const A = { key: 'edit_history.step.a' };
const B = { key: 'edit_history.step.b', values: { name: 'x' } };
const exactly = (message) => ({ message });

module.exports = { A, B, H, SOURCE, element, exactly, plain };
