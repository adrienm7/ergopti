// tools/test/ui-pages/scripts/answer_page-survivors.test.cjs

/**
 * ==============================================================================
 * MODULE: Answer Page Search Edges
 * DESCRIPTION:
 * The search of AnswerPage.wire folds case downwards, so a dotless i is not an
 * i, and leaves no text in its list once a search replaces or closes it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

/** An element with the parts the search touches; textContent behaves as in a DOM. */
function element(extra = {}) {
	let text = '';
	const node = {
		children: [],
		listeners: {},
		hidden: false,
		dataset: {},
		className: 'subject-blue',
		get textContent() {
			return text + node.children.map((child) => child.textContent).join('');
		},
		set textContent(value) {
			node.children = [];
			text = String(value);
		},
		addEventListener(type, listener) {
			node.listeners[type] = listener;
		},
		appendChild(child) {
			node.children.push(child);
		},
		setAttribute() {},
		removeAttribute() {},
		querySelectorAll: () => [],
		focus() {},
		...extra
	};
	return node;
}

/** A measure reading the given words. */
function measure(words) {
	const made = element({
		closest: () => null,
		cloneNode: () => element({ textContent: words })
	});
	return made;
}

const measures = [measure('Speed'), measure('ı')];
const view = element({ id: 'view_a', querySelectorAll: () => measures });
view.dataset.tab = 'a';
const tab = element();
tab.dataset.view = 'a';
const input = element({ value: '' });
input.parentElement = element();
const list = element();
list.querySelectorAll = () => [];
const status = element();
const parts = {
	'.answer': element({ clientWidth: 0 }),
	'[id*="view_"]:not([hidden])': view,
	'.page-filters-toggle': element(),
	'.page-search input': input,
	'.page-search ul': list,
	'.page-search output': status
};
const root = {
	querySelector: (selector) => parts[selector] || null,
	querySelectorAll: (selector) =>
		selector === '[id*="view_"]' ? [view] : selector === 'button[data-view]' ? [tab] : []
};

const context = vm.createContext(
	withMutant({
		document: { createElement: () => element(), activeElement: null, addEventListener() {} },
		window: { addEventListener() {} }
	})
);
for (const file of ['answer_drawing.js', 'answer_page.js'])
	vm.runInContext(fs.readFileSync(path.join(repoPaths.abs('lab.ui'), file), 'utf8'), context);
context.AnswerPage.wire({ root, measures: '.measure', found: (count) => `${count} found` });

/** Types a query into the search field. */
function search(query) {
	input.value = query;
	input.listeners.input();
}

search('i');
assert.equal(status.textContent, '0 found', 'a dotless i is another letter than i');
assert.equal(list.textContent, '', 'a new search leaves no text of its own');

search('SPEED');
assert.equal(status.textContent, '1 found');
assert.equal(list.textContent, 'Speed');

input.parentElement.listeners.keydown({ key: 'Escape', stopPropagation() {} });
assert.equal(list.hidden, true);
assert.equal(list.textContent, '', 'a closed list is empty');

console.log('answer page search edges: ok');
