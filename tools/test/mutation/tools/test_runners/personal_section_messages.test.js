// tools/test/mutation/tools/test_runners/personal_section_messages.test.js

/**
 * ==============================================================================
 * MODULE: Why A Personal Section Is Not Removed
 * DESCRIPTION:
 * Each refusal names the banner and its line, a section without its directive
 * publishes nothing, and the comments that stay public are numbered.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { refusal, stripPersonalSection } from '../../../../dev/ahk/personal-section.js';

const BAR = '; =====';
const PERSONAL = '2/ PERSONAL SHORTCUTS';
const LAYOUT = '3/ LAYOUT MODIFICATION';
const banner = (title) => `${BAR}\n${BAR}\n; === ${title} ===\n${BAR}\n${BAR}\n`;
const refused = (content) => {
	const answer = stripPersonalSection(content);
	assert.equal(answer.content, null);
	return answer.problems;
};

test('a banner that is missing, there twice or damaged is named with its lines', () => {
	assert.deepEqual(refused(''), [
		`the « ${PERSONAL} » banner is missing`,
		`the « ${LAYOUT} » banner is missing`
	]);
	const twice = `x\n${banner(PERSONAL)}${banner(PERSONAL)}${banner(LAYOUT)}`;
	assert.deepEqual(refused(twice), [`the « ${PERSONAL} » title appears 2 times (lines 4, 9)`]);
	const damaged = `x\n; == ${PERSONAL} ==\n${banner(LAYOUT)}`;
	assert.deepEqual(refused(damaged), [`the « ${PERSONAL} » banner is damaged (line 2)`]);
	assert.deepEqual(refused(`${banner(LAYOUT)}${banner(PERSONAL)}`), [
		`« ${LAYOUT} » comes before « ${PERSONAL} »`
	]);
});

test('a section without its directive publishes nothing and is no problem', () => {
	const content = `${banner(PERSONAL)}secret := 1\nmore := 2\n${banner(LAYOUT)}after\n`;
	assert.deepEqual(stripPersonalSection(content), {
		content: `${banner(PERSONAL)}${banner(LAYOUT)}after\n`,
		problems: [],
		reread: []
	});
});

test('what stays public ends at the directive, and its comments are numbered', () => {
	const section = '; note\n\n#InputLevel 2\n\nsecret := 1\n';
	const content = `\n${banner(PERSONAL)}${section}${banner(LAYOUT)}`;
	assert.deepEqual(stripPersonalSection(content), {
		content: `\n${banner(PERSONAL)}; note\n\n#InputLevel 2\n\n${banner(LAYOUT)}`,
		problems: [],
		reread: [7]
	});
	const code = `\n${banner(PERSONAL)}secret := 1\n#InputLevel 2\n${banner(LAYOUT)}`;
	assert.deepEqual(refused(code), [
		'line 7 is code above the first #InputLevel of the personal section'
	]);
});

test('a refusal says what is wrong and what to write', () => {
	assert.equal(
		refusal('a.ahk', ['one', 'two']),
		[
			'❌ The personal section of a.ahk cannot be delimited for certain, so it could be published. Nothing was written.',
			'   - one',
			'   - two',
			`   Put in the file, once each and in this order: the « ${PERSONAL} » banner, then`,
			`   « #InputLevel » and your personal code, then the « ${LAYOUT} » banner.`,
			'   A banner is two lines « ; ===== » or more, the line « ; === <title> === », and two',
			'   such lines again. Only comments may stand above the first « #InputLevel » line.'
		].join('\n')
	);
});
