// tools/test/ui-pages/scripts/dom-utils.test.cjs

/**
 * ==============================================================================
 * MODULE: DOM Utilities Behaviour Test
 * DESCRIPTION:
 * Runs the real dom_utils.js: HTML escaping and the ready guard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const source = fs.readFileSync(shared('ui/dom_utils.js'), 'utf8');

const listeners = [];
const document = {
	readyState: 'loading',
	addEventListener: (type, fn) => listeners.push([type, fn])
};
const context = vm.createContext(withMutant({ document }));
vm.runInContext(source, context);
const { escapeHtml, domReady } = context;

assert.equal(escapeHtml('&&<<>>""\'\''), '&amp;&amp;&lt;&lt;&gt;&gt;&quot;&quot;&#039;&#039;');
assert.equal(
	escapeHtml('<a href="x">l\'été & co</a>'),
	'&lt;a href=&quot;x&quot;&gt;l&#039;été &amp; co&lt;/a&gt;'
);
assert.equal(escapeHtml('&lt;'), '&amp;lt;');
assert.equal(escapeHtml(''), '');
assert.equal(escapeHtml(null), '');
assert.equal(escapeHtml(undefined), '');
assert.equal(escapeHtml(0), '0');
assert.equal(escapeHtml(false), 'false');
assert.equal(escapeHtml('plain'), 'plain');

let calls = 0;
const callback = () => (calls += 1);
domReady(callback);
assert.equal(calls, 0, 'still loading: deferred');
assert.equal(listeners.length, 1);
assert.equal(listeners[0][0], 'DOMContentLoaded');
assert.equal(listeners[0][1], callback);
for (const state of ['interactive', 'complete']) {
	document.readyState = state;
	const before = calls;
	domReady(callback);
	assert.equal(calls, before + 1, state);
}
assert.equal(listeners.length, 1, 'no listener once parsed');

console.log('[OK] dom_utils: escaping and domReady.');
