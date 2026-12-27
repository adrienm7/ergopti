// tools/test/mutation/tools/mutation/ahk-continuation-section.test.js

/**
 * ==============================================================================
 * MODULE: AutoHotkey Continuation Sections
 * DESCRIPTION:
 * The lines between « ( » and « ) » are text the script holds, often a script of
 * another language: no mutant changes them as code, and nothing is written into
 * them when mutants are woven or coverage is measured.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { listFunctions } from '../../../../mutation/ahk-syntax.cjs';
import { listSlots, weave } from '../../../../mutation/ahk-weave.cjs';
import { listMutants } from '../../../../mutation/mutants.cjs';
import { tokenize } from '../../../../mutation/tokens.cjs';

const TEXT = [
	"$found = 'x'",
	'function Wait-Operation($operation) { $operation.Wait() }',
	'if ($found -eq "a(") { exit 2 }',
	'#Include nothing.ahk'
];

/** A script holding the text in a section, opened and closed as given. */
function script(opening, quote) {
	return [
		'Build(Kind) {',
		`\tScript := ${quote}`,
		opening,
		...TEXT,
		`)${quote}`,
		'\treturn StrReplace(Script, "{1}", Kind)',
		'}',
		''
	].join('\n');
}

const SHAPES = [
	['(', '"'],
	['( `', "'"],
	['(LTrim Join`n ; options (and a comment)', '"'],
	['\t(Join)', '"']
];

for (const [opening, quote] of SHAPES) {
	const source = script(opening, quote);
	const from = source.indexOf(TEXT[0]);
	const to = source.indexOf(`)${quote}`);
	const inside = ({ start, end }) => start < to && end > from;
	const shape = `${quote} then ${opening.trim()}`;

	test(`a section after ${shape} is one string`, () => {
		const literal = tokenize(source, 'ahk').find(inside);
		assert.equal(literal.type, 'string');
		assert.equal(literal.text, source.slice(source.indexOf(quote), to + 2));
	});

	test(`a section after ${shape} takes no code mutant and no switch`, () => {
		const mutants = listMutants(source, 'ahk').filter(inside);
		assert.deepEqual(
			mutants.map(({ operator, replacement }) => [operator, replacement]),
			// Both change the whole assignment or string, never a part of it.
			[
				['assignment', ''],
				['string', '""']
			]
		);
		assert.deepEqual(
			listFunctions(source).map(({ name }) => name),
			['Build']
		);
		assert.ok(listSlots(source).every((slot) => !inside(slot) || slot.start < from));
		const woven = weave(source, listMutants(source, 'ahk'), '').text;
		assert.ok(woven.includes([opening, ...TEXT, `)${quote}`].join('\n')), woven);
	});
}

test('the code after a section is still read line by line', () => {
	const source = `A() {\n\tx := "\n(\ntext\n)"\n\ty := 2\n}\n`;
	const removed = listMutants(source, 'ahk').filter(({ operator }) => operator === 'assignment');
	assert.deepEqual(
		removed.map(({ original }) => original),
		['x := "\n(\ntext\n)"', 'y := 2']
	);
});

test('a section outside quotes, a hotstring replacement, takes no mutant', () => {
	const source = '::sig::\n(\nif (a) { return 1 }\n)\n';
	assert.deepEqual(listMutants(source, 'ahk'), []);
});

test('a parenthesis opening an expression is no section', () => {
	const source = 'A() {\n\t(x => Show(\n\t\tx + 1\n\t))(2)\n}\n';
	assert.ok(listMutants(source, 'ahk').some(({ operator }) => operator === 'arithmetic'));
});
