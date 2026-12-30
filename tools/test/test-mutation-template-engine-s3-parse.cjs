// tools/test/test-mutation-template-engine-s3-parse.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine — Tag Boundaries And Their Refusals
 * DESCRIPTION:
 * Compiles templates at the edges of the grammar (an empty tag, a condition or a
 * filter that starts with its separator, one choice, backslashes before a
 * protected character) and compares the whole refusal or the typed text.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { parses, refusesParse, types } = require('./lib/mutation-template-engine-harness.cjs');

const copied = (text) => ({ values: { 'clipboard:': text } });

// Two backslashes before a protected character escape the backslash, not it.
types('{type:a\\\\b}', 'a\\b');
types('{clipboard|regex:\\\\:}', '\\:', copied('a: b\\: c'));

// An empty tag is refused where it stands, whatever follows it.
refusesParse('a{}', 'empty_tag', 2, undefined);
refusesParse('{}b}', 'empty_tag', 1, undefined);
refusesParse('{mutated}', 'unknown_variable', 1, 'mutated');

// What starts with its separator has an empty name before it.
refusesParse('{if:=x}y{/if}', 'empty_tag', 1, undefined);
refusesParse('{clipboard|:x}', 'unknown_filter', 1, '');

// A block word read as a variable takes any count from one.
refusesParse('{if:repeat:1}y{/if}', 'bad_condition', 1, 'repeat');

// One choice is a list of one.
types('{choose:solo}', 'solo');
types('{random_choice:solo}', 'solo');

// A language is letters only: a tag with a digit is not one.
refusesParse('{clipboard|number:fr-1}', 'bad_argument', 1, 'number');
refusesParse('{clipboard|number_words:en-1}', 'bad_argument', 1, 'number_words');

// Any relative path is a path.
parses('{file:mutated}');

// Braces with no count are the two characters themselves, after a quantifier too.
types('{clipboard|regex:a+\\{\\}}', 'aa{}', copied('xaa{}y'));
types('{clipboard|regex:a*\\{,3\\}}', 'a{,3}', copied('a{,3}'));

// The arguments of a function are separated by commas alone.
refusesParse('{calc:max(1;2)}', 'bad_expression', 1, 'calc');
assert.equal(parses('{calc:max(1,2)}').nodes.length, 1);

console.log('the edges of the template grammar are refused and read as written');
