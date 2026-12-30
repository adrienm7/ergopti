// tools/test/mutation/tools/test_runners/screen_reader_judgment.test.js

/**
 * ==============================================================================
 * MODULE: What Counts As Announced By A Screen Reader
 * DESCRIPTION:
 * When a phrase holds a name, a heading, a landmark or a live text, and the reason
 * given when it does not: a problem the judge misses is a page told accessible.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { load, tool } from '../lib/load-source.js';

const {
	controlMismatch,
	headingMismatch,
	headingProblems,
	holdsName,
	landmarkMismatch,
	landmarkProblems,
	liveRegionAppearedProblems,
	liveRegionProblems,
	normalize,
	orcaLandmarkMismatch,
	outlineOfSnapshot,
	parseSnapshotLine,
	voiceOverHeadingMismatch
} = load(tool('test', 'screen-reader', 'phrases.cjs'), {
	extra:
		'\nmodule.exports = { ...module.exports, holdsName, orcaLandmarkMismatch, voiceOverHeadingMismatch };'
}).exports;

test('spaces of every width and punctuation separate words', () => {
	assert.equal(normalize('A\u00a0b\u202fc\u2007d:e'), 'a b c d e');
	assert.equal(normalize(undefined), '');
	assert.equal(normalize(' É, « x » '), 'é x');
});

test('a symbol of a name may be said as four words, not five', () => {
	assert.equal(holdsName('a one two three four b', 'A + B'), true);
	assert.equal(holdsName('a one two three four five b', 'A + B'), false);
	assert.equal(holdsName('a plus b', 'A B'), false, 'no word is added without a symbol');
	assert.equal(holdsName('xa plus b', 'A + B'), false);
	assert.equal(holdsName('a plus bc', 'A + B'), false);
	assert.equal(holdsName('undefined', '🛑'), false, 'a symbol alone has no word to find');
});

test('letters and digits may be said apart', () => {
	assert.equal(holdsName('version v 0 beta', 'v0 beta'), true);
	assert.equal(holdsName('1 letter', '1Letter'), true);
	assert.equal(holdsName('kl anext', 'KLAnext'), true);
});

test('a name whose vowels are marks is found whole', () => {
	assert.equal(holdsName('सहेजें button', 'सहेजें'), true);
});

test('a name past 48 characters may be cut at a word, no shorter one', () => {
	const words = 'x'.repeat(46);
	assert.equal(holdsName(words, `${words} y and more`), true);
	assert.equal(holdsName('other', `${words} y and more`), false);
	assert.equal(holdsName(words.slice(1), `${words} y and more`), false, 'cut at its end only');
	assert.equal(holdsName(words, `${words} y`), false, 'a name of 48 characters is said whole');
	assert.equal(holdsName(words, `${'x'.repeat(47)} y and more`), false);
	const hindi = 'सहेजें '.repeat(9).trim();
	assert.equal(holdsName(hindi.slice(0, 47).replace(/\s+\S*$/, ''), hindi), true);
	const symbol = `Layouts+ ${'x'.repeat(35)} unfinished name`;
	assert.equal(holdsName(`layouts plus ${'x'.repeat(35)}`, symbol), true);
	assert.equal(holdsName(`ayouts plus ${'x'.repeat(35)}`, symbol), false);
});

test('a heading is said with its role, its level and its name', () => {
	const heading = { name: 'Settings', level: 2 };
	assert.equal(headingMismatch('Settings, heading level 2', heading), null);
	assert.equal(headingMismatch('Settings, 2', heading), 'no « heading »');
	assert.equal(headingMismatch('Settings, heading level 3', heading), 'not level 2');
	assert.equal(headingMismatch('Settings, heading level 21', heading), 'not level 2');
	assert.equal(headingMismatch('Other, heading level 2', heading), 'not its name');
});

test('VoiceOver may say the depth of the parts of a heading, and cut it', () => {
	const says = (name, spoken, level = 3) => voiceOverHeadingMismatch(spoken, { name, level });
	assert.equal(says('247 actions to do', 'heading level 3 247 level 2 actions to do'), null);
	assert.equal(says('Level 1 rules', 'heading level 2 Level 1 rules', 2), null);
	assert.equal(says('5 level 21 x', 'heading level 3 5 level 2 level 21 x'), null);
	assert.equal(says('247 actions to do', 'heading level 3 247 actions 2 more items'), null);
	assert.equal(says('247 actionsable', 'heading level 3 247 actions 2 more items'), 'not its name');
	assert.equal(says('247 actions x', 'heading level 4 247 actions 2 more items'), 'not level 3');
	assert.deepEqual(
		headingProblems(['heading level 3 a level 2 b'], [{ name: 'a b', level: 3 }], 'voiceover'),
		[]
	);
	assert.deepEqual(headingProblems(['heading level 3 a level 2 b'], [{ name: 'a b', level: 3 }]), [
		'not announced in order: heading level 3 « a b »'
	]);
});

test('a landmark is said with its role and its name', () => {
	const menu = { role: 'navigation', name: 'Menu' };
	assert.equal(landmarkMismatch('Menu, navigation', menu), null);
	assert.equal(landmarkMismatch('Menu', menu), 'no role word for navigation');
	assert.equal(landmarkMismatch('Other, navigation', menu), 'not its name');
	assert.throws(() => landmarkMismatch('x', { role: 'other' }), {
		message: 'No reader words for the landmark role other'
	});
});

test('Orca leaves the role of a region to what it begins with, of a region only', () => {
	const settings = (role, name = 'Settings') => ({ role, name });
	const region = (spoken, name) => orcaLandmarkMismatch(spoken, settings('region', name));
	assert.equal(region('Settings, heading 2'), null);
	assert.equal(region('Settings'), null);
	assert.equal(region('leaving main content, Settings, heading 2'), null);
	assert.equal(region('A, B, heading 2', 'A, B'), null);
	assert.equal(region('Settings, heading 2, x', 'Settings heading 2 y'), 'no role word for region');
	assert.equal(region('Other, Settings, heading 2'), 'no role word for region');
	assert.equal(region('x', ''), 'no role word for region');
	assert.equal(
		orcaLandmarkMismatch('Settings, heading 2', settings('navigation')),
		'no role word for navigation'
	);
	assert.equal(
		orcaLandmarkMismatch('the main role', settings('main', '')),
		'no role word for main'
	);
	assert.equal(orcaLandmarkMismatch('main content', settings('main', '')), null);
});

test('each landmark role is expected, and described by its name if it has one', () => {
	const roles = [
		'banner',
		'navigation',
		'main',
		'contentinfo',
		'region',
		'complementary',
		'search',
		'form'
	];
	assert.deepEqual(
		landmarkProblems(
			[],
			[...roles, 'article'].map((role) => ({ role, name: '' }))
		),
		roles.map((role) => `not announced in order: ${role}`)
	);
	assert.deepEqual(landmarkProblems([], [{ role: 'form', name: 'Find' }]), [
		'not announced in order: form « Find »'
	]);
});

test('one phrase may announce a landmark and the one inside it, each once', () => {
	const menu = { role: 'navigation', name: 'Menu' };
	const footer = { role: 'contentinfo', name: 'Site map' };
	assert.deepEqual(landmarkProblems(['x, Menu, navigation'], [menu, menu]), [
		'not announced in order: navigation « Menu »'
	]);
	assert.deepEqual(landmarkProblems(['Menu, navigation, Menu, navigation'], [menu, menu]), []);
	assert.deepEqual(
		landmarkProblems(['Site map,information,Menu,navigation'], [footer, menu], 'orca'),
		[]
	);
	assert.deepEqual(
		landmarkProblems(['Settings, heading 2'], [{ role: 'region', name: 'Settings' }]),
		['not announced in order: region « Settings »']
	);
});

test('a control has a name with a word, and is said with it and its role', () => {
	assert.equal(controlMismatch('x', { role: 'generic', name: '' }), null, 'nothing to compare');
	assert.equal(controlMismatch('x', { role: 'article', name: 'News' }), 'not its name « News »');
	assert.equal(controlMismatch('News', { role: 'article', name: 'News' }), null);
	const nameless = 'the control has no accessible name';
	for (const name of ['', undefined, ' : '])
		assert.equal(controlMismatch('button', { role: 'button', name }), nameless);
	assert.equal(controlMismatch('x', { role: 'button', name: '↺' }), 'its name « ↺ » has no word');
	assert.equal(
		controlMismatch('Save', { role: 'button', name: 'Save' }),
		'no role word for button'
	);
});

test('a live text is quoted by its first eighty characters', () => {
	const long = `${'a'.repeat(79)}bcd`;
	const cut = `${'a'.repeat(79)}b`;
	assert.deepEqual(liveRegionProblems('x', [long, ' ', '']), [`live region not said: « ${cut} »`]);
	assert.deepEqual(liveRegionAppearedProblems([long, ' ', '']), [
		`live region shown with its text: « ${cut} »`
	]);
	assert.deepEqual(liveRegionProblems('it was Saved', ['saved']), []);
});

test('a snapshot line gives each state it holds, and no other', () => {
	const states = (text) => parseSnapshotLine(`- button "x" ${text}`);
	const x = { role: 'button', name: 'x' };
	assert.deepEqual(states('[checked]'), { ...x, checked: true });
	assert.deepEqual(states('[checked=mixed]'), { ...x, checked: 'mixed' });
	for (const key of ['checked', 'pressed', 'expanded', 'disabled']) {
		assert.deepEqual(states(`[${key}]`), { ...x, [key]: true });
		assert.deepEqual(states(`[${key}=false]`), { ...x, [key]: false });
	}
	assert.deepEqual(states('[level=2] [active]'), { ...x, level: 2 });
	assert.deepEqual(states(''), x);
	assert.deepEqual(parseSnapshotLine('- checkbox "a \\"b\\""'), {
		role: 'checkbox',
		name: 'a "b"',
		checked: false
	});
	assert.equal(parseSnapshotLine(undefined), null);
});

test('an outline holds the headings with a level and the landmarks of the page', () => {
	const snapshot = [
		'- heading "One" [level=1]',
		'- heading "None"',
		'- treeitem "Leaf" [level=2]',
		'- form:',
		'- form "Find":',
		'- region:',
		'- region "Part":',
		'- main:'
	].join('\n');
	assert.deepEqual(outlineOfSnapshot(snapshot), {
		headings: [{ name: 'One', level: 1 }],
		landmarks: [
			{ role: 'form', name: 'Find' },
			{ role: 'region', name: 'Part' },
			{ role: 'main', name: '' }
		]
	});
	assert.deepEqual(outlineOfSnapshot(null), { headings: [], landmarks: [] });
});
