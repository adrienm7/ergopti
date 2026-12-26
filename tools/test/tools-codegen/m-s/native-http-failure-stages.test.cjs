// tools/test/tools-codegen/m-s/native-http-failure-stages.test.cjs

/**
 * ==============================================================================
 * MODULE: Native HTTP Failure Stage Codegen Behavior
 * DESCRIPTION:
 * One authority file yields the closed stage vocabulary of the Swift, Python
 * and Go network clients: what the authority may hold, where its span is
 * rewritten, and the refusals that keep a hand edit from passing.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
	render,
	rewrite
} = require('../../../codegen/network/codegen-native-http-failure-stages.cjs');

const stage = (index, reasons = ['timeout']) => ({
	symbol: `stage${index}`,
	code: `native_stage_${'abcdefghijklmnopqrstuvwxyz'[index % 26]}${'a'.repeat(Math.floor(index / 26))}`,
	reasons
});

const authority = (stages, extra = {}) =>
	Buffer.from(JSON.stringify({ schema_version: 1, stages, ...extra }));

const words = (count) =>
	Array.from({ length: count }, (_, index) => `r_${'a'.repeat(index + 1).slice(0, 30)}`).map(
		(word, index) => (index < 30 ? word : `s_${'a'.repeat(index - 29)}`)
	);

const many = (count) => Array.from({ length: count }, (_, index) => stage(index));

test('one to thirty-two stages of one to thirty-two reasons are accepted', () => {
	assert.ok(render(authority([stage(0)])).swift);
	assert.ok(render(authority(many(32))).go.includes('native_stage_'));
	assert.ok(render(authority([stage(0, words(32))])).python);
});

for (const [name, bytes, message] of [
	['no stage', authority([]), 'Invalid failure-stage authority.'],
	['thirty-three stages', authority(many(33)), 'Invalid failure-stage authority.'],
	['no reason', authority([stage(0, [])]), 'Invalid closed failure-stage row.'],
	['thirty-three reasons', authority([stage(0, words(33))]), 'Invalid closed failure-stage row.'],
	[
		'a field written twice',
		Buffer.from(
			'{"schema_version":1,"stages":[{"symbol":"a","code":"native_a","reasons":["x"],"code" :"native_a"}]}'
		),
		'Duplicate or escaped failure-stage field.'
	]
]) {
	test(`an authority with ${name} is refused`, () => {
		assert.throws(() => render(bytes), { message });
	});
}

const BEGIN = '// BEGIN GENERATED NATIVE HTTP FAILURE STAGES\n';
const END = '// END GENERATED NATIVE HTTP FAILURE STAGES\n';

test('only the span between the two markers is replaced', () => {
	const next = rewrite(`before\n${BEGIN}stale\n${END}after\n`, 'go', 'fresh\n');
	assert.ok(next.startsWith(`before\n${BEGIN}// Generated from `), next);
	assert.ok(next.endsWith(`do not edit this span.\nfresh\n${END}after\n`), next);
});

test('reversed or repeated markers are refused', () => {
	assert.throws(() => rewrite(`${END}${BEGIN}`, 'go', ''), {
		message: 'Failure-stage generation markers are reversed.'
	});
	assert.throws(() => rewrite(`${BEGIN}${BEGIN}${END}`, 'go', ''), {
		message: 'Failure-stage generation markers are missing or repeated.'
	});
});

test('a reason spelled like a field name is not read as a repeated field', () => {
	const reasons = ['code', 'reasons', 'symbol', 'stages'];
	assert.ok(render(authority([stage(0, reasons)])).swift);
});

test('two adjacent markers are an empty span to fill', () => {
	assert.match(rewrite(`${BEGIN}${END}`, 'go', 'fresh\n'), /do not edit this span\.\nfresh\n/);
});
