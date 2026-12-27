// tools/test/test-mutation-template-engine-s3-render.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine — Render Values At Their Limits
 * DESCRIPTION:
 * Renders calculations (rounding, signed zeros, divisions), text filters at the
 * first position, a long wildcard match, a condition on a literal word, and
 * drawn texts over registries whose limits or alphabets are changed.
 * ==============================================================================
 */

'use strict';

const {
	page,
	engineWith,
	refusesRender,
	types
} = require('./lib/mutation-template-engine-harness.cjs');

const copied = (text) => ({ values: { 'clipboard:': text } });
const calc = (expression, text) => types(`{calc:${expression}}`, text);
const noResult = (expression) => refusesRender(`{calc:${expression}}`, 'calc_error', 'calc');

// ====================================
// ====================================
// ======= 1/ Calculations ============
// ====================================
// ====================================

// Ten decimals are rounded half up, well above a hundred too.
calc('104.00000000025', '104.0000000003');

calc('5/1', '5');
// A division by zero has no result, even where a later function would drop it.
noResult('min(1,1/0)');

// Of two equal values the first is kept, which shows in the sign of a zero.
calc('min(1,min(0,-0)^-1)', '1');
noResult('min(1,max(-0,0)^-1)');

// A whole result past the integer limit is written without a trailing dot.
types('{calc:100}', '100', {}, engineWith({ limits: { calc_integer_max: 100 } }));

// ====================================
// ====================================
// ======= 2/ Text filters ============
// ====================================
// ====================================

// An end mark found at once leaves nothing between the two.
types('{clipboard|between:a,b|default:none}', 'none', copied('abxx'));
types('{clipboard|between:mutated,!}', ' end', copied('not mutated end!'));

// One missing character is padded.
types('{clipboard|pad:3}', '0ab', copied('ab'));

// A wildcard over a long line costs one step a character, no depth.
const long = 'a'.repeat(1500);
types('{clipboard|regex:.+}', long, copied(long));

// A condition holds only for a text that contains its word.
types('{if:clipboard~mutated}yes{else}no{/if}', 'no', copied('other'));

// ====================================
// ====================================
// ======= 3/ Drawn texts =============
// ====================================
// ====================================

// A password over two alphabets takes one of each first, then shuffles them.
const two = engineWith({ alphabets: { ...page.registry.alphabets, password: ['ab', 'cd'] } });
types('{password:8}', 'caaaaaaa', { secureRandom: (low) => low }, two);

console.log('render values hold at their limits');
