// tools/test/tools-codegen/m-s/subject-hues-boundaries.test.cjs

/**
 * ==============================================================================
 * MODULE: Subject Hues Solver And Neighbor Tests
 * DESCRIPTION:
 * Pins the precision of the contrast solver on colors where one halving more
 * or less changes the shipped hex, and the distance below which two
 * neighboring tabs are reported.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');

const CODEGEN = `${require('#paths').REPO_ROOT}/${repoPath('{tools.codegen}')}`;
const subjects = require(`${CODEGEN}/site/codegen-subject-hues.cjs`);

const look = (hue, chroma, lightness, colour = 0.15) => ({
	hue,
	chroma,
	light: [lightness, colour],
	dark: [lightness, colour],
	ink: ['plain', 'plain']
});

/** The reported neighbors among the failures of a window showing these hues in order. */
function confused(looks) {
	const tabs = Object.fromEntries(Object.keys(looks).map((name) => [name, name]));
	const { failures } = subjects.buildSubjects({ hue: looks, tabs: { win: tabs } });
	return failures.filter((failure) => failure.includes(' apart ('));
}

test('the solver halves the lightness range exactly twenty-four times', () => {
	// Each of these colors differs after one halving fewer or one more.
	const cases = [
		[look(68, 1, 0.87), 'block-edge', '#946b3f'],
		[look(89, 1.07, 0.766), 'block-line', '#866c22'],
		[look(49, 0.74, 0.595), 'block-line', '#603822']
	];
	for (const [hue, property, hex] of cases) {
		const { colours } = subjects.buildSubjects({ hue: { only: hue }, tabs: {} });
		assert.equal(colours.light.only[property], hex, `hue ${hue.hue} ${property}`);
	}
});

test('neighbors a little over eight apart are accepted', () => {
	assert.deepEqual(
		confused({ a: look(45, 1, 0.555, 0.17), b: look(158, 1, 0.555, 0.17) }),
		[],
		'these two blocks are about 8.2 apart'
	);
});

test('the first two tabs of a window are compared', () => {
	const failures = confused({ a: look(45, 1, 0.555), b: look(45, 1, 0.555) });
	assert.deepEqual(
		failures.map((failure) => failure.replace(/ \([a-z]+\)$/, '')),
		['win light: a and b are 0.0 apart', 'win dark: a and b are 0.0 apart']
	);
});

test('a color exactly on its target contrast counts as reaching it', (t) => {
	// #ff0202 on #070209 is exactly 5.15:1 in floating point, the target of a dark mark.
	const themeScale = require(`${CODEGEN}/app/codegen-web-theme-scale.cjs`);
	const flat = (grey, card, text) => ({ page: grey, card, inset: grey, text });
	t.mock.method(themeScale, 'buildScale', () => ({
		light: flat('#ffffff', '#ffffff', '#000000'),
		dark: flat('#000000', '#070209', '#ffffff')
	}));
	const { colours } = subjects.buildSubjects({
		hue: { red: look(29.18, 1.5134, 0.5) },
		tabs: {}
	});
	assert.equal(colours.dark.red.mark, '#ff0202');
});
