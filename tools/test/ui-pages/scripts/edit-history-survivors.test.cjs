// tools/test/ui-pages/scripts/edit-history-survivors.test.cjs

/**
 * ==============================================================================
 * MODULE: Studio Edit History Invariant Guard
 * DESCRIPTION:
 * The stack of _shared/ui/edit_history.js refuses to read a step outside those
 * it keeps. No public call can break that, so the realm's own array methods are
 * sabotaged to put the cursor outside the list, on each side.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const SOURCE = path.join(shared('ui'), 'edit_history.js');
const LABEL = { key: 'studio.edit' };

/** Loads the module in a fresh realm, whose arrays a test may sabotage. */
function load() {
	const context = vm.createContext(withMutant({}));
	vm.runInContext(fs.readFileSync(SOURCE, 'utf8'), context, { filename: SOURCE });
	return context;
}

// A push that keeps nothing leaves the cursor one past the end.
{
	const context = load();
	const history = context.ERGOPTI_EDIT_HISTORY.create('a');
	vm.runInContext('Array.prototype.push = function () { return this.length; };', context);
	history.push('b', LABEL);
	assert.throws(() => history.current(), {
		message: 'edit history: step 1 is outside the 1 kept'
	});
}

// Trimming that drops nothing for a while takes the cursor below the start.
{
	const context = load();
	const history = context.ERGOPTI_EDIT_HISTORY.create('a', { limit: 1 });
	history.push('b', LABEL);
	vm.runInContext(
		'let calls = 0; Array.prototype.shift = function () { if (++calls > 2) this.splice(0, 1); };',
		context
	);
	history.push('c', LABEL);
	assert.throws(() => history.current(), {
		message: 'edit history: step -1 is outside the 2 kept'
	});
}

console.log('edit history invariant guard: ok');
