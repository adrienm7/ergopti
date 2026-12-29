// tools/test/test-mutation-template-engine-calc.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine, the Calculator
 * DESCRIPTION:
 * What `{calc:…}` parses and prints: the tree of an expression, precedence,
 * powers, functions, the refusals, arithmetic errors at render and the
 * rounding of the printed number.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const {
	page,
	nodeOf,
	refusesParse,
	types,
	refusesRender
} = require('./lib/mutation-template-engine-harness.cjs');

const prints = (expression, text) => types(`{calc:${expression}}`, text);
const fails = (expression) => refusesRender(`{calc:${expression}}`, 'calc_error', 'calc');

const number = (value) => ({ t: 'number', value });
const binary = (op, left, right) => ({ t: 'binary', op, left, right });
const call = (name, ...list) => ({ t: 'call', name, arguments: list });
const tree = (expression) => nodeOf(`{calc:${expression}}`).expression;

function trees() {
	assert.deepStrictEqual(tree('1+2*3'), binary('+', number(1), binary('*', number(2), number(3))));
	assert.deepStrictEqual(tree('(1)-.5'), binary('-', number(1), number(0.5)));
	assert.deepStrictEqual(tree('-2^-3'), {
		t: 'negate',
		operand: binary('^', number(2), { t: 'negate', operand: number(3) })
	});
	assert.deepStrictEqual(tree('+12.5'), number(12.5));
	assert.deepStrictEqual(tree('min(1,2,3)'), call('min', number(1), number(2), number(3)));
}

function refusals() {
	for (const bad of [
		'x',
		'1.',
		'1.+1',
		'.',
		'1..2',
		'1 2.',
		'1+',
		'1*',
		'*1',
		'+',
		'-',
		'2^',
		'^2',
		'()',
		'(1',
		'1)',
		'(1+)',
		'1(2)',
		'abs1',
		'abs',
		'abs()',
		'abs(1',
		'abs(1;2)',
		'abs(1,2)',
		'round(1,2)',
		'floor(1,2)',
		'ceil(1,2)',
		'sqrt(1,2)',
		'min()',
		'min(1,)',
		'max(1',
		'ABS(1)',
		'exp(1)',
		'1,2',
		'-*',
		'2^*',
		'1*2+'
	])
		refusesParse(`{calc:${bad}}`, 'bad_expression', 1, 'calc');
	refusesParse('{calc:   }', 'bad_expression', 1, 'calc');
	refusesParse('{calc:}', 'missing_argument', 1, 'calc');
	const max = page.registry.limits.calc_max_chars;
	assert.strictEqual(max, 200);
	assert.ok(tree('1'.repeat(max)));
	refusesParse(`{calc:${'1'.repeat(max + 1)}}`, 'bad_expression', 1, 'calc');
}

function arithmetic() {
	prints('1+2*3', '7');
	prints('(1+2)*3', '9');
	prints('10-3-2', '5');
	prints('10 - (3 - 2)', '9');
	prints('8/4/2', '1');
	prints('2*3%4', '2');
	prints('7%3', '1');
	prints('-7%3', '-1');
	prints('2^3', '8');
	prints('2^3^2', '512');
	prints('-2^2', '-4');
	prints('(-2)^2', '4');
	prints('2^-1', '0.5');
	prints('2*3^2', '18');
	prints('2^0', '1');
	prints('--3', '3');
	prints('+3', '3');
	prints('1-+2', '-1');
	prints('5*0', '0');
	prints('0/5', '0');
	prints('5+0', '5');
}

function functions() {
	prints('round(2.5)', '3');
	prints('round(2.4)', '2');
	prints('round(-2.5)', '-2');
	prints('floor(2.9)', '2');
	prints('floor(-2.1)', '-3');
	prints('ceil(2.1)', '3');
	prints('ceil(-2.9)', '-2');
	prints('abs(-4)', '4');
	prints('abs(4)', '4');
	prints('sqrt(16)', '4');
	prints('sqrt(0)', '0');
	prints('min(3,1,2)', '1');
	prints('min(1,3)', '1');
	prints('max(1,3,2)', '3');
	prints('max(3,1)', '3');
	prints('min(5)', '5');
	prints('max(-5)', '-5');
	prints('max(min(4,2)+1,1)', '3');
}

function errors() {
	for (const bad of [
		'1/0',
		'1%0',
		'sqrt(-1)',
		'-sqrt(-1)',
		'abs(sqrt(-1))',
		'1+sqrt(-1)',
		'sqrt(-1)+1',
		'sqrt(-1)*0',
		'min(1,sqrt(-1))',
		'10^400',
		'-(10^400)'
	])
		fails(bad);
}

function printing() {
	// Ten decimals and fifteen significant digits at most, no trailing zero.
	prints('1/3', '0.3333333333');
	prints('2/3', '0.6666666667');
	prints('-2/3', '-0.6666666667');
	prints('1000000/3', '333333.333333333');
	prints('100.50', '100.5');
	prints('100', '100');
	prints('0.00000000001', '0');
	prints('-0.00000000001', '0');
	prints('123456789012344.5', '123456789012345');
	prints('-123456789012344.5', '-123456789012345');
	prints('123456789012345.6', '123456789012346');
	prints('1234567890123456', '1234567890123456');
	// Past 2^52 no half is left to round with.
	prints('4503599627370497', '4503599627370497');
	prints('-4503599627370497', '-4503599627370497');
	prints('10^15', '1000000000000000');
	prints('10^20', '100000000000000000000');
	prints('10^21', '1000000000000000000000');
	prints('-(10^21)', '-1000000000000000000000');
	prints('10^22', '10000000000000000000000');
}

trees();
refusals();
arithmetic();
functions();
errors();
printing();
console.log('template engine calculator: ok');
