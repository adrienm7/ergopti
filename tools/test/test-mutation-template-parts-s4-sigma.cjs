// tools/test/test-mutation-template-parts-s4-sigma.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Trigger Conflicts, Greek Final Sigma
 * DESCRIPTION:
 * A trigger typed in Greek capitals meets the same case-insensitive hotstrings
 * as any other: lowering a whole word turns a last Σ into ς, which the engines
 * never see since they receive one character at a time.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const { loadScript } = require('./lib/mutation-template-parts-load.cjs');

const CONFLICTS = loadScript('hotstring_trigger_conflicts.js', 'HOTSTRING_TRIGGER_CONFLICTS');
const options = { terminators: [' '] };
const auto = (trigger) => ({ trigger, auto_expand: true });
const shorter = (candidate, other) =>
	CONFLICTS.analyse(auto(candidate), [auto(other)], options).shorter.length;

// « σ » fires on the Σ that ends a word, before the rest is typed.
assert.strictEqual(shorter('ΑΣ.', 'σ'), 1);
// A trigger in capitals fires while a longer one in capitals is typed.
assert.strictEqual(shorter('ΑΣ.', 'ΑΣ'), 1);
// An entry that says it ignores case does, whatever the case typed.
const anyCase = { trigger: 'ab', auto_expand: true, is_case_sensitive: false };
assert.strictEqual(CONFLICTS.analyse(auto('ABC'), [anyCase], options).shorter.length, 1);

console.log('hotstring trigger conflicts: final sigma OK');
