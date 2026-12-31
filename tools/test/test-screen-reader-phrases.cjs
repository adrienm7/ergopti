// tools/test/test-screen-reader-phrases.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Phrase Matching Tests
 * DESCRIPTION:
 * Proves, without a screen reader, that the judge of the real NVDA, VoiceOver
 * and Orca walks (tools/test/screen-reader/phrases.cjs) accepts each reader's
 * own wording of a heading, a landmark, a control and a live region, and
 * refuses a wrong name, a wrong level, a missing role or state, an order
 * the reader did not follow and a live region it did not say.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const sr = require('./screen-reader/phrases.cjs');
const { DRY_ROLE_SPEECH } = require('./screen-reader/dry-reader.cjs');

let checks = 0;
const check = (condition, label) => {
	checks++;
	assert.ok(condition, label);
};

// The three readers' wording of one heading.
const heading = { name: 'Métriques de frappe', level: 1 };
for (const spoken of [
	'Métriques de frappe, heading, level 1',
	'heading level 1, Métriques de frappe',
	'Métriques de frappe heading level 1'
])
	check(sr.headingMismatch(spoken, heading) === null, 'heading accepted: ' + spoken);
check(sr.headingMismatch('Métriques de frappe, heading, level 2', heading) !== null, 'wrong level');
check(sr.headingMismatch('Métriques, heading, level 1', heading) !== null, 'wrong name');
check(sr.headingMismatch('Métriques de frappe, level 1', heading) !== null, 'no heading word');
check(
	sr.headingMismatch('heading level 11, Métriques de frappe', heading) !== null,
	'level 11 is not 1'
);

// A long name cut by the reader still matches on its prefix.
const long = {
	name: 'Une phrase très longue qui décrit en détail ce que fait ce réglage précis',
	level: 2
};
check(
	sr.headingMismatch(
		'heading level 2, Une phrase très longue qui décrit en détail ce que…',
		long
	) === null,
	'a long name cut by the reader matches'
);

// The walk order: an extra phrase is allowed, a missing or swapped heading is not.
const headings = [
	{ name: 'One', level: 1 },
	{ name: 'Two', level: 2 }
];
check(
	sr.headingProblems(
		['One, heading, level 1', 'Frame, heading, level 1', 'Two, heading, level 2'],
		headings
	).length === 0,
	'an extra heading in a frame is allowed'
);
check(
	sr.headingProblems(['Two, heading, level 2', 'One, heading, level 1'], headings).length === 1,
	'a heading said out of order is refused'
);
check(
	sr.headingProblems(['One, heading, level 1'], headings).length === 1,
	'a silent heading is refused'
);

// Landmarks.
check(
	sr.landmarkMismatch('navigation landmark, Menu principal', {
		role: 'navigation',
		name: 'Menu principal'
	}) === null,
	'a named navigation landmark'
);
check(
	sr.landmarkMismatch('main landmark', { role: 'main', name: '' }) === null,
	'the main landmark'
);
check(
	sr.landmarkMismatch('content info landmark', { role: 'contentinfo', name: '' }) === null,
	'NVDA footer'
);
check(
	sr.landmarkMismatch('footer', { role: 'contentinfo', name: '' }) === null,
	'VoiceOver footer'
);
check(
	sr.landmarkMismatch('Browse mode, leaving main content., information, Close, button', {
		role: 'contentinfo',
		name: ''
	}) === null,
	'Orca footer'
);
check(
	sr.landmarkMismatch('main content, More information about hotstrings', {
		role: 'contentinfo',
		name: ''
	}) !== null,
	'the word « information » in a text is no footer'
);
check(
	sr.landmarkMismatch('navigation landmark', { role: 'navigation', name: 'Menu principal' }) !==
		null,
	'a landmark without its name is refused'
);
check(
	sr.landmarkMismatch('Menu principal', { role: 'navigation', name: 'Menu principal' }) !== null,
	'no role'
);
check(
	sr.landmarkProblems(
		['banner landmark', 'main landmark'],
		[
			{ role: 'banner', name: '' },
			{ role: 'navigation', name: 'Pages' },
			{ role: 'main', name: '' }
		]
	).length === 1,
	'a landmark the walk skipped is refused'
);
// NVDA says a landmark and the one that starts inside it in one move.
const footer = [
	{ role: 'contentinfo', name: '' },
	{ role: 'navigation', name: 'Site map' }
];
const nested = 'content info landmark, Site map, navigation landmark, list, with 12 items';
check(sr.landmarkProblems([nested], footer).length === 0, 'two nested landmarks in one phrase');
check(
	sr.landmarkProblems([nested], [...footer, footer[1]]).length === 1,
	'a landmark said once announces one landmark'
);
check(
	sr.landmarkProblems([nested], [footer[1], footer[0]]).length === 1,
	'nested landmarks keep their order'
);
// Orca leaves the role of a region its own heading names to that heading.
const region = [{ role: 'region', name: 'Settings' }];
const orcaSays = (phrase, reader = 'orca') => sr.landmarkProblems([phrase], region, reader).length;
check(orcaSays('leaving region., Settings, heading 2') === 0, 'a region said by its heading');
check(
	sr.landmarkProblems(['Its main role, region'], [{ role: 'main', name: '' }], 'orca').length === 1,
	'the word main of a name is no main landmark'
);
check(
	sr.landmarkProblems(['main content, Title, heading 1'], [{ role: 'main', name: '' }], 'orca')
		.length === 0,
	'the main landmark as Orca says it'
);
check(orcaSays('Settings, heading 2', 'nvda') === 1, 'NVDA always says the region');
check(orcaSays('Names, heading 2, Settings, button') === 1, 'only its first content names it');
check(orcaSays('Settings by area, heading 2') === 1, 'a longer name is another one');
check(orcaSays('main content, panel, Settings, combo box') === 0, 'a region said by its group');
check(
	sr.landmarkProblems(
		['main content, Settings, heading 2, a box'],
		[{ role: 'main', name: '' }, ...region],
		'orca'
	).length === 0,
	'a region that starts its page is said with it'
);
check(
	sr.headingProblems(['One, heading, level 1, Two, heading, level 2'], headings).length === 1,
	'a heading move announces one heading'
);
assert.throws(() => sr.landmarkMismatch('x', { role: 'article', name: '' }), /No reader words/);
checks++;

// Controls: name, role and state.
const layouts = { role: 'listbox', name: 'Layout to emulate' };
check(
	sr.controlMismatch(
		'main landmark | Layout to emulate, list | Ergopti plus in use, 2 of 5',
		layouts
	) === null,
	'NVDA says a listbox as a list'
);
check(sr.controlMismatch('Layout to emulate, list box', layouts) === null, 'Orca list box');
check(
	sr.controlMismatch('Layout to emulate, Ergopti plus in use', layouts) !== null,
	'a listbox said with no role word'
);
const box = { role: 'checkbox', name: 'Lire les aperçus', checked: true };
check(sr.controlMismatch('Lire les aperçus, check box, checked', box) === null, 'NVDA checked box');
check(
	sr.controlMismatch('Lire les aperçus, checked, checkbox', box) === null,
	'VoiceOver checked box'
);
check(
	sr.controlMismatch('Lire les aperçus, check box, not checked', box) !== null,
	'checked said unchecked'
);
check(
	sr.controlMismatch('Lire les aperçus, unchecked, checkbox', box) !== null,
	'VoiceOver unchecked'
);
check(
	sr.controlMismatch('Lire les aperçus, check box, not checked', { ...box, checked: false }) ===
		null,
	'an unchecked box'
);
check(sr.controlMismatch('Lire les aperçus, button', box) !== null, 'wrong role word');
check(
	sr.controlMismatch('Copier, button', { role: 'button', name: 'Enregistrer' }) !== null,
	'wrong name'
);
check(
	sr.controlMismatch('button', { role: 'button', name: '' }) !== null,
	'a nameless control is refused'
);
check(
	sr.controlMismatch('Plus, button, collapsed', {
		role: 'button',
		name: 'Plus',
		expanded: false
	}) === null,
	'a collapsed button'
);
check(
	sr.controlMismatch('Plus, button', { role: 'button', name: 'Plus', expanded: true }) !== null,
	'an expanded state not said'
);
// A combo box, as each reader said it in CI (run 52931072987).
const search = { role: 'combobox', name: 'Search for a layout', expanded: true, value: '' };
const NVDA_SEARCH =
	'banner landmark, Search for a layout, combo box, expanded, has auto complete, editable, blank';
const ORCA_SEARCH = 'tab, banner, Search for a layout, editable combo box, opens popup';
check(sr.controlMismatch(NVDA_SEARCH, search, 'nvda') === null, 'NVDA open combo box');
check(
	sr.controlMismatch(NVDA_SEARCH.replace('expanded, ', ''), search, 'nvda') === 'not said expanded',
	'NVDA still owes « expanded »'
);
check(sr.controlMismatch(ORCA_SEARCH, search, 'orca') === null, 'Orca open combo box');
check(
	sr.controlMismatch(ORCA_SEARCH.replace(', opens popup', ''), search, 'orca') ===
		'not said to open a list',
	'Orca owes that a list opens'
);
const backend = { role: 'combobox', name: 'Backend', value: 'All backends' };
check(
	sr.controlMismatch('Backend, combo box, All backends, opens popup', backend, 'orca') === null,
	'Orca native combo box'
);
check(
	sr.controlMismatch('Backend, combo box, opens popup', backend, 'orca') ===
		'not its value « All backends »',
	'Orca owes what is chosen'
);
check(
	sr.controlMismatch('Plus, button', { role: 'button', name: 'Plus', expanded: true }, 'orca') ===
		'not said expanded',
	'Orca says « expanded » of a button'
);
check(sr.chosenValue('- combobox "Q" [expanded]: v 1') === 'v 1', 'the text of a field');
check(sr.chosenValue('- combobox "Q" [expanded]') === '', 'an empty field');
check(
	sr.chosenValue('- combobox "A":\n  - option "x"\n  - option "y" [selected]') === 'y',
	'the option of a native box'
);

// Playwright quotes a line whose name holds a sign of YAML (« : », « # »).
const quoted = sr.parseSnapshotLine('- \'combobox "Trigger, text or #category" [expanded]\'');
check(quoted?.name === 'Trigger, text or #category' && quoted.expanded, 'a quoted control');
check(
	sr.parseSnapshotLine("- 'heading \"L''aide : quoi: ?\" [level=2]'")?.name === "L'aide : quoi: ?",
	'a quoted name with an apostrophe'
);
check(
	sr.chosenValue('- \'combobox "A: b"\':\n  - option "x"\n  - \'option "y: z" [selected]\'') ===
		'y: z',
	'a quoted option'
);

// The choice an arrow moves to, in the list a field drives.
check(
	sr.choiceMismatch('Actions, List with 2 items, Copy', 'combobox', 'Copy') === null,
	'the choice is said'
);
check(sr.choiceMismatch('Copy, 1 of 2', 'combobox', 'Cut') !== null, 'another choice is said');
check(sr.choiceMismatch('', 'combobox', 'Cut') !== null, 'nothing is said');
check(sr.choiceMismatch('Cut', 'combobox', null) !== null, 'the field points at no choice');
check(sr.choiceMismatch('Cut', 'combobox', ' ') !== null, 'a choice with no name');
check(sr.choiceMismatch('Cut', 'textbox', 'Cut') === null, 'a text box may drive a list');
check(sr.choiceMismatch('Cut', 'searchbox', 'Cut') !== null, 'a search field may not');

check(
	sr.controlMismatch('Nom, edit, blank', { role: 'textbox', name: 'Nom' }) === null,
	'NVDA edit field'
);
check(
	sr.controlMismatch('Nom, edit text', { role: 'textbox', name: 'Nom' }) === null,
	'VoiceOver edit text'
);
check(
	sr.controlMismatch('Envoyer, button, unavailable', {
		role: 'button',
		name: 'Envoyer',
		disabled: true
	}) === null,
	'a disabled control said unavailable'
);
check(
	sr.controlMismatch('Envoyer, button', { role: 'button', name: 'Envoyer', disabled: true }) !==
		null,
	'a disabled state not said'
);
for (const spoken of [
	'Chercher, search edit, blank',
	'Chercher, search text field',
	'Chercher, entry'
])
	check(
		sr.controlMismatch(spoken, { role: 'searchbox', name: 'Chercher' }) === null,
		'search field accepted: ' + spoken
	);
check(
	sr.controlMismatch('Chercher, button', { role: 'searchbox', name: 'Chercher' }) !== null,
	'a search field said as a button refused'
);
// The dry reader says each role in words a real reader uses, or a page with
// that role (a search field) fails the walk for a word no reader says.
for (const [role, words] of Object.entries(sr.ROLE_WORDS))
	check(words.test(DRY_ROLE_SPEECH[role] || role), 'the dry reader names the role ' + role);

// Live regions.
check(
	sr.liveRegionProblems('Lecture de la période choisie…', ['Lecture de la période choisie…'])
		.length === 0,
	'said'
);
check(
	sr.liveRegionProblems('Copier, button', ['Rapport copié']).length === 1,
	'a silent live region'
);
check(sr.liveRegionProblems('', ['  ']).length === 0, 'an emptied live region asks nothing');

// Aria snapshot parsing.
check(
	JSON.stringify(sr.parseSnapshotLine('- checkbox "Lire \\"tout\\"" [checked]')) ===
		JSON.stringify({ role: 'checkbox', name: 'Lire "tout"', checked: true }),
	'a checked box with a quoted name'
);
check(sr.parseSnapshotLine('- checkbox "A"').checked === false, 'an unchecked box');
check(sr.parseSnapshotLine('- button "Plus" [expanded=false]').expanded === false, 'collapsed');
check(sr.parseSnapshotLine('- heading "T" [level=3]').level === 3, 'heading level');
check(sr.parseSnapshotLine('text') === null, 'not an item');
const outline = sr.outlineOfSnapshot(
	[
		'- banner:',
		'  - navigation "Pages":',
		'    - link "Accueil"',
		'- main:',
		'  - heading "Titre" [level=1]',
		'  - region:',
		'  - region "Résultats":',
		'    - heading "Résultats" [level=2]',
		'- contentinfo:'
	].join('\n')
);
check(
	outline.headings.length === 2 && outline.headings[1].level === 2,
	'the headings of a snapshot'
);
check(
	outline.landmarks.map((landmark) => landmark.role).join(',') ===
		'banner,navigation,main,region,contentinfo',
	'the landmarks of a snapshot, an unnamed region left out'
);

// NVDA's voice splits a camel-case word: « Repo GitHub » is said « Repo Git Hub »
// (run 49034142545 failed the site's link on it); another name is still refused.
const repo = { role: 'link', name: 'Repo GitHub' };
check(sr.controlMismatch('Repo Git Hub, link', repo) === null, 'a camel-case name said split');
check(sr.controlMismatch('Repo GitHub, link', repo) === null, 'a camel-case name said whole');
check(sr.controlMismatch('Repo Git Lab, link', repo) !== null, 'another split name refused');
check(sr.controlMismatch('Repo Git, link', repo) !== null, 'a split name cut short refused');

// NVDA says a symbol by its name (run 49051796138): « 🛑 Cancel » is « stop sign
// Cancel », « Suivant → » « Suivant flèche droite », « (%) » « ( pour cent ) ».
// The name's words must still all be said, whole and in order.
for (const [name, spoken] of [
	['🛑 Cancel', 'stop sign Cancel, button'],
	['Suivant →', 'Suivant flèche droite, button'],
	['👉 Click here to create one', 'backhand index pointing right Click here to create one, link'],
	['Charge des doigts (%)', 'Charge des doigts ( pour cent ), heading, level 3'],
	['Ergo‑L', 'Ergo L, heading, level 3'],
	['🔐 HuggingFace Login', 'locked with key Hugging Face Login, heading, level 1']
])
	check(
		sr.controlMismatch(spoken, { role: 'button', name }) !== 'not its name « ' + name + ' »',
		'symbol said as words: ' + name
	);
for (const [name, spoken] of [
	['Ergopti+ pages', 'Ergopti plus pages, navigation landmark'],
	['Comment bien utiliser KLAnext', 'Comment bien utiliser KL Anext, heading, level 2'],
	['v0.0.0-dev.150 Nov 17, 2026', 'v 0.0.0-dev dot 150, Nov 17, 2026, PRE-RELEASE, button'],
	['1 Letter repeater', 'list, with 2 items, 1Letter repeater, heading, level 3']
])
	check(
		sr.controlMismatch(spoken, { role: 'button', name }) === null ||
			!sr.controlMismatch(spoken, { role: 'button', name }).startsWith('not its name'),
		'reader word joins: ' + name
	);
check(
	sr.controlMismatch('Save the file, button', { role: 'button', name: 'Save file' }) !== null,
	'a word added where the name has no symbol refused'
);
check(
	sr.controlMismatch('stop sign Close, button', { role: 'button', name: '🛑 Cancel' }) !== null,
	'another word beside the symbol refused'
);
check(
	sr.controlMismatch('Cancel stop, button', { role: 'button', name: 'Stop 🛑 Cancel' }) !== null,
	'words out of order refused'
);
check(
	sr.controlMismatch('Suivant, button', { role: 'button', name: 'Suivant → étape' }) !== null,
	'a word after the symbol missing refused'
);
check(
	sr.controlMismatch('anticlockwise open circle arrow, button', { role: 'button', name: '↺' }) !==
		null,
	'a name made of a glyph alone has no word to hear'
);
check(
	sr.controlMismatch('Sui vant, button', { role: 'button', name: 'Suivant →' }) !== null,
	'a word cut in two refused'
);

// VoiceOver says the depth of a heading's parts between them (run 51742288564).
const parts = [{ name: '247 actions to assign. To any key or gesture.', level: 3 }];
const partsSaid =
	'heading level 3 247 level 2 actions to assign. To any key or gesture. level 2 2 items';
const voiceOverSays = (phrase, reader = 'voiceover') =>
	sr.headingProblems([phrase], parts, reader).length;
check(voiceOverSays(partsSaid) === 0, 'a heading said in parts');
check(voiceOverSays(partsSaid, 'nvda') === 1, 'only VoiceOver says the depth');
check(voiceOverSays(partsSaid.replace('247', '246')) === 1, 'another number refused');
check(voiceOverSays(partsSaid.replace('to assign', '')) === 1, 'a missing part refused');
check(voiceOverSays(partsSaid.replace('level 3', 'level 2')) === 1, 'another level refused');
check(
	sr.headingProblems(
		['heading level 3 Navigation layer level 2 (hold level 2 LAlt level 2 ) level 2 4 items'],
		[{ name: 'Navigation layer (hold LAlt )', level: 3 }],
		'voiceover'
	).length === 0,
	'a key in a heading'
);

const cutHeading = [{ name: 'Conservation des raccourcis Ctrl + X, C, V et Z', level: 3 }];
const longSaid =
	'heading level 3 Conservation des raccourcis level 2 Ctrl level 2 + level 2 X level 2 , level 2 level 2 C level 2 , level 2 level 2 V level 2 2 more items 12 items';
const longProblems = (phrase) => sr.headingProblems([phrase], cutHeading, 'voiceover').length;
check(longProblems(longSaid) === 0, 'a heading cut after ten parts');
check(longProblems(longSaid.replace('level 2 C ', 'level 2 D ')) === 1, 'another key refused');
check(longProblems(longSaid.replace('2 more items ', '')) === 1, 'a cut nobody says refused');
check(longProblems(longSaid.replace('heading level 3', 'heading level 4')) === 1, 'its level kept');

// A control named by a glyph alone (the hotstring settings' « ↺ » reset buttons,
// NVDA run 49051796138) is refused even when the reader says the glyph.
check(
	sr.controlMismatch('↺, button', { role: 'button', name: '↺' }) === 'its name « ↺ » has no word',
	'a glyph-only name refused'
);
check(
	sr.controlMismatch('Restore default, button', { role: 'button', name: 'Restore default' }) ===
		null,
	'a worded name accepted'
);

console.log(`test-screen-reader-phrases: ${checks} checks passed.`);
