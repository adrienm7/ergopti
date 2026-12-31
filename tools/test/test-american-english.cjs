// tools/test/test-american-english.cjs

/**
 * Tests the American English check on planted texts: a British form in a
 * sentence is refused in every kind of file and rewritten in the same letter
 * case, while names, other languages and texts the user types stay as they are.
 * The texts for users are checked by the check itself, a suite entry of its own.
 */

'use strict';

const assert = require('node:assert/strict');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const {
	addedLines,
	americanized,
	britishOf,
	isForUsers,
	isLeftOut,
	isWhole,
	pathPattern
} = require('../lint/check-american-english.cjs');
const { buildPairs, pairs } = require('../lib/american-english.cjs');
const { rel } = require('../lib/repo-paths.cjs');

/** The text of a file once corrected. */
const corrected = (file, text) => americanized(text, britishOf(file, text));
const JOINED = (...lines) => lines.join('\n');

// A planted British word is refused wherever a reader meets it.
const PLANTED = {
	'b/a.md': ['The colour of the keys.', 'The color of the keys.'],
	'a/locales/en.json': ['{ "k": "Optimised" }', '{ "k": "Optimized" }'],
	'a/competitors.json': ['{ "n": "Palette behaviour" }', '{ "n": "Palette behavior" }'],
	'b/locales/en.json': [
		'{ "k": "They stay greyed.\\nThe two" }',
		'{ "k": "They stay grayed.\\nThe two" }'
	],
	'a.json': ['{ "why": "The licence is free." }', '{ "why": "The license is free." }'],
	'a.js': ['// The behaviour of a key.', '// The behavior of a key.'],
	'a.cjs': ["log('the colour is not read');", "log('the color is not read');"],
	'b.cjs': ["out.push('; Colours of keys');", "out.push('; Colors of keys');"],
	'a.lua': ['--- The neighbours of a key.', '--- The neighbors of a key.'],
	'b.lua': ['--[[ It is\nlabelled. ]]', '--[[ It is\nlabeled. ]]'],
	'a.ahk': ['x := 1 ; the centre of the screen', 'x := 1 ; the center of the screen'],
	'b.ahk': ['LogInfo("The download was cancelled.")', 'LogInfo("The download was canceled.")'],
	'c.ahk': [
		'x := "It is on.`nColour of it is the first."',
		'x := "It is on.`nColor of it is the first."'
	],
	'a.py': ['"""The analyser of the logs."""', '"""The analyzer of the logs."""'],
	'a.sh': ['# It normalises the path.', '# It normalizes the path.'],
	'a.yml': ['# The artefacts of the job.', '# The artifacts of the job.'],
	'a.css': ['/* The grey of the page. */', '/* The gray of the page. */'],
	'a.svelte': ['<!-- The colour of it. -->', '<!-- The color of it. -->'],
	'b.svelte': [
		'<p>x</p>\n<script>\n// The colour of it.\n</script>\n',
		'<p>x</p>\n<script>\n// The color of it.\n</script>\n'
	],
	'c.svelte': [
		'<script lang="ts">\nlet a: string; // The colour of it.\n</script>\n<b>',
		'<script lang="ts">\nlet a: string; // The color of it.\n</script>\n<b>'
	],
	'd.html': [
		'<style>\n/* The grey of the page. */\n</style>\n<b>',
		'<style>\n/* The gray of the page. */\n</style>\n<b>'
	],
	// A template, and a script no module could hold.
	'c.js': ['f(`The colour of ${key} is not read`);', 'f(`The color of ${key} is not read`);'],
	'd.js': ['with (a) b(); // The colour of it.', 'with (a) b(); // The color of it.'],
	'.gitignore': ['# The artefacts of a build.', '# The artifacts of a build.']
};
for (const [file, [british, american]] of Object.entries(PLANTED)) {
	assert.equal(britishOf(file, british).length, 1, `${file}: the planted word is not refused`);
	assert.equal(corrected(file, british), american, file);
	assert.deepEqual(britishOf(file, american), [], `${file}: the American form is refused`);
}

// « Catalogue » is American too: only a text for a user takes the shorter form.
assert.deepEqual(britishOf('a.md', 'The catalogue of the keys.'), []);
assert.equal(corrected('README.md', 'The catalogue of the keys.'), 'The catalog of the keys.');
for (const file of [
	rel('i18n.package', 'locales/en.json'),
	rel('packages', 'services/ai/README.md')
])
	assert.equal(isForUsers(file), true, `${file} is read by users`);
assert.equal(isForUsers(rel('packages', 'services/ai/docs/README.md')), false);
assert.equal(
	isLeftOut(rel('docs', 'WHERE.md')),
	true,
	'a generated file is corrected in its source'
);
assert.equal(isLeftOut(rel('docs', 'README.md')), false);
assert.equal(isWhole(rel('docs', 'development.md')), true, 'a document is checked whole');
assert.equal(isWhole(rel('tools.lint', 'check-american-english.cjs')), false);
assert.equal(pathPattern('a/**/b.md').test('a/c/d/b.md'), true);
assert.equal(pathPattern('a/*.md').test('a/b/c.md'), false, 'one star stays in one folder');

// The letter case and every ending follow.
assert.equal(
	corrected('a.md', 'COLOUR, Centred and unrecognised: the honourable practice of it.'),
	'COLOR, Centered and unrecognized: the honorable practice of it.'
);
assert.equal(
	corrected('a.md', 'It opens a dialogue box in a colour-blind mode.'),
	'It opens a dialog box in a color-blind mode.'
);

assert.equal(
	corrected('a.md', 'The page analyses\nagain, up to the full\nstop.'),
	'The page analyzes\nagain, up to the period.'
);

assert.equal(
	corrected('a.md', 'A Defence-in-depth of the site.'),
	'A Defense-in-depth of the site.',
	'a phrase without a blank'
);
// A text without a listed word is not parsed: a script nobody can read is no error.
assert.deepEqual(britishOf('a.js', 'let = = ;\n'), []);

// What is not an English sentence stays: a name, a state, a key, a path, an
// address, another language, a quotation in another language, a typed word.
const KEPT = {
	'a.md': JOINED(
		'The `colour` of a key, its card_colour, nav.colour and --colour: see Colour().',
		'The reColour of a key is a name.',
		'It is in the a/lint/colours.cjs file and at https://a.test/colour of the site.',
		'The {licence} of it is filled in.',
		'The label « Analyse » and the text "analyse le rapport" are on the screen.',
		'',
		'```js',
		'const colour = 1; // the colour of it',
		'```',
		'',
		'Utiliser le catalogue pour optimiser la licence.'
	),
	'a.js': "const colour = 'cancelled'; state('grey'); // see card-colour-2 of the page",
	'a.lua': 'local licence = catalogue.colour',
	'a.json': '{ "colour": "grey", "id": "card-colour" }',
	'b/competitors.json': '{ "key": "open-licence", "id": "colour-tool" }',
	'c.md':
		'It concludes: "insufficient evidence from randomised\ncontrolled trials was found", in 2012.',
	'a/learn/fr/b.md': '## Quelle touche utiliser ?',
	'README.fr.md': '## Licence',
	'b.js': '// La licence du catalogue des couleurs de la page.',
	'a.xyz': 'The colour of a kind of file with no known comment.',
	'a/locales/no.json': '{ "k": "Kontroller ruten for modeller" }',
	'a/locales/en.json': '{ "k": "leave words such as “theatre” unchanged" }'
};
for (const [file, text] of Object.entries(KEPT)) assert.deepEqual(britishOf(file, text), [], file);

// A moved file adds only the lines the move changes, not every line at its new path.
withScratchRepository(({ root, git, write, commit }) => {
	write('old/a.md', 'the colour of one\ntwo\nthree\nfour\nfive\n');
	commit('start');
	git('mv', 'old', 'new');
	write('new/a.md', 'the colour of one\ntwo\nthree\nfour\nfive, moved\n');
	git('add', '-A');
	assert.deepEqual([...addedLines('new/a.md', root)], [5], 'a moved line is not added');
});

// A quoted name keeps its form, and only it: the words before and after are read.
assert.deepEqual(britishOf('a.md', 'The Notarise layout is one of them.'), []);
assert.deepEqual(
	britishOf('a.md', 'The colour of the Notarise layout.').map(({ british }) => british),
	['colour']
);
assert.deepEqual(
	britishOf('a.md', 'It logs [Updater] Cancelled colour of the page.').map(
		({ british }) => british
	),
	['colour']
);
assert.equal(britishOf('a.md', '\nThe colour of it.')[0].line, 2);
// A phrase may stand on two lines, whatever else its text holds.
assert.equal(
	corrected('a.md', 'It is ten per\ncent of the keys.'),
	'It is ten percent of the keys.'
);
assert.equal(pathPattern('a.md').test('axmd'), false, 'a dot is a dot');

// A merge adds the lines neither side holds: those the merged branch wrote are its own.
withScratchRepository(({ root, git, write, commit }) => {
	const plant = (...lines) => write('a.md', `${lines.join('\n')}\n`);
	const added = () => {
		git('add', '-A');
		return [...addedLines('a.md', root)];
	};
	git('checkout', '-q', '-b', 'dev');
	plant('one', 'two', 'three', 'four');
	commit('start');
	git('checkout', '-q', '-b', 'lot');
	plant('one', 'two', 'three', 'four', 'of the lot');
	commit('the lot');
	git('checkout', '-q', 'dev');
	plant('of dev', 'one', 'two', 'three', 'four');
	commit('dev moves');
	git('checkout', '-q', 'lot');
	git('merge', '-q', '--no-commit', '--no-ff', 'dev');
	assert.deepEqual(added(), [], 'a line of either side is refused');
	plant('of dev', 'one', 'by the merge', 'two', 'three', 'four', 'of the lot');
	assert.deepEqual(added(), [3], 'a line the merge writes is not read');
	commit('merge');
	plant('of dev', 'one', 'by the merge', 'two', 'three', 'four', 'of the lot', 'after');
	assert.deepEqual(added(), [8], 'a line an ordinary commit adds is not read');
});

// A file moved keeps the lines it had, whatever they say: only the changed one is read.
withScratchRepository(({ root, git, write, commit }) => {
	const lines = ['one', 'the colour', 'three', 'four', 'five'];
	write('old.md', `${lines.join('\n')}\n`);
	commit('start');
	git('mv', 'old.md', 'new.md');
	assert.deepEqual([...addedLines('new.md', root)], [], 'a moved line is read as an added one');
	write('new.md', `${lines.with(3, 'changed').join('\n')}\n`);
	git('add', '-A');
	assert.deepEqual([...addedLines('new.md', root)], [4], 'the line a move changes is not read');
});

// The list holds words both spellings share for neither.
for (const word of ['analyses', 'exercise', 'four', 'controlled', 'promise', 'dialogue', 'your'])
	assert.equal(pairs.has(word), false, `${word} is American too`);
assert.throws(
	() => buildPairs({ prefixes: [''], families: {}, words: { color: 'color' } }),
	/changes nothing/
);
console.log(`american-english: ${pairs.size} British forms refused in English texts, names kept.`);
