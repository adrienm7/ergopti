// tools/test/test-americanize.cjs

/**
 * Tests the American English codemod on a planted tree: each class of British
 * spelling is rewritten, what something outside the code reads stays, a test that
 * quotes a line follows it, and a second run finds nothing. The first version of
 * its rules renamed the uses of an AutoHotkey method's parameter and not the
 * parameter: a rename that does half of a file breaks it without a word.
 */

'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { CLASSES, decide, parseArgs } = require('../maintainer/americanize.cjs');
const { readFacts } = require('../lib/americanize/facts.cjs');
const { americanName, britishVariables } = require('../lib/english-names.cjs');
const { rel } = require('../lib/repo-paths.cjs');

/** The tree once rewritten: its texts under their new paths. */
function rewritten(tree, { compared, ...options } = {}) {
	const texts = new Map(Object.entries(tree));
	const facts = new Map(
		[...texts]
			.map(([file, text]) => [file, readFacts(file, text)])
			.filter(([, fact]) => fact !== null)
	);
	const planned = decide(
		{ classes: CLASSES, area: '', ...options },
		{ files: [...texts.keys()], texts, facts, compared: new Map(Object.entries(compared ?? {})) }
	);
	const result = {};
	for (const [file, text] of texts)
		result[planned.moves.get(file)?.to ?? file] = planned.texts.get(file) ?? text;
	return { result, planned };
}

/** The variables of one file, respelled. */
function variablesOf(file, text) {
	let out = '';
	let at = 0;
	for (const { index, name, american, shorthand } of britishVariables(file, text)) {
		out += text.slice(at, index) + (shorthand ? `${name}: ` : '') + american;
		at = index + name.length;
	}
	return out + text.slice(at);
}

// Every British piece of a name is respelled, in its own letter case.
for (const [british, american] of Object.entries({
	_MenuItemRefGreyedReasons: '_MenuItemRefGrayedReasons',
	EXIT_CANCELLED: 'EXIT_CANCELED',
	'test-app-colour-contrast': 'test-app-color-contrast',
	HTTPCancelled: 'HTTPCanceled',
	catalogue_of_keys: 'catalogue_of_keys'
}))
	assert.equal(americanName(british), american);

// A variable is told from the field of the same word, all of its uses together.
const VARIABLES = {
	'a.lua': [
		'local cancelled = t.cancelled\nreturn { cancelled = cancelled, f = function() cancelled = 1 end }',
		'local canceled = t.cancelled\nreturn { cancelled = canceled, f = function() canceled = 1 end }'
	],
	'a.ahk': [
		'class A {\n\tstatic Cancelled := 1\n\tF(Cancelled) {\n\t\tx := y ? Cancelled : 0\n\t\treturn {Cancelled: Cancelled, b: this.Cancelled}\n\t}\n}',
		'class A {\n\tstatic Cancelled := 1\n\tF(Canceled) {\n\t\tx := y ? Canceled : 0\n\t\treturn {Cancelled: Canceled, b: this.Cancelled}\n\t}\n}'
	],
	'b.ahk': ['F := (Grey) => A . Grey . B.Grey', 'F := (Gray) => A . Gray . B.Grey'],
	'a.cjs': [
		'const { colour, grey = 1 } = o; f({ colour }, o.colour, `${grey}`);',
		'const { colour: color, grey: gray = 1 } = o; f({ colour: color }, o.colour, `${gray}`);'
	],
	// What a module exports or a page shares belongs to its readers too.
	'a.mjs': [
		'import { colour } from "b"; export function analyse() { const grey = colour; return grey; }',
		'import { colour } from "b"; export function analyse() { const gray = colour; return gray; }'
	],
	'a.js': ['var colour = 1; (function () { var grey = 2; })();', null]
};
VARIABLES['a.js'][1] = 'var colour = 1; (function () { var gray = 2; })();';
for (const [file, [british, american]] of Object.entries(VARIABLES))
	assert.equal(variablesOf(file, british), american, file);
// A name the file already gives to something else is not taken.
const TWICE = 'local colour = 1\nlocal color = 2';
assert.equal(variablesOf('a.lua', TWICE), TWICE);

// A tree: a source, its test, its data, a document.
const SOURCE = 'apps/x/badge_centre.lua';
const TEST = 'apps/x/tests/test_badge_behaviour.lua';
const TREE = {
	[SOURCE]: [
		'-- The colour of the badge.',
		'local M = {}',
		'function M.set_colour(state, neighbours)',
		'	if state.is_greyed and not state.user_cancelled and state.cancelled then',
		'		fail(ERRORS.USER_CANCELLED)',
		'		log("The badge is greyed.")',
		'		log("Initialising badge…")',
		'		log("Badge drawing (%s) cancelled before its end (id=%d).")',
		'		send("badge cancelled", "unknown field \'colour\'")',
		'	end',
		'	return neighbours, "cancelled"',
		'end',
		'return M'
	].join('\n'),
	[TEST]: [
		'local badge = require("apps.x.badge_centre")',
		'expect(source, "if state.is_greyed and not state.user_cancelled and")',
		'expect(source, "return neighbours, ")',
		'expect(logs, "The badge is greyed.")',
		'expect(logs, "Initialising badge…")',
		'expect(logs, "cancelled before its end (id=")',
		'expect(badge.set_colour, "cancelled")'
	].join('\n'),
	'apps/x/tests/test-badge.cjs': 'assert.match(said, /drawing \\(.*\\) cancelled before its end/);',
	'apps/x/data.toml': '# The colour of it.\nuser_cancelled = "cancelled"',
	'apps/x/docs/a.md': 'The behaviour of `set_colour`, in [the file](../badge_centre.lua).'
};
const { result, planned } = rewritten(TREE);
assert.deepEqual(result, {
	'apps/x/badge_center.lua': [
		'-- The color of the badge.',
		'local M = {}',
		'function M.set_color(state, neighbors)',
		'	if state.is_grayed and not state.user_cancelled and state.cancelled then',
		'		fail(ERRORS.USER_CANCELLED)',
		'		log("The badge is grayed.")',
		'		log("Initializing badge…")',
		'		log("Badge drawing (%s) canceled before its end (id=%d).")',
		'		send("badge cancelled", "unknown field \'colour\'")',
		'	end',
		'	return neighbors, "cancelled"',
		'end',
		'return M'
	].join('\n'),
	'apps/x/tests/test_badge_behavior.lua': [
		'local badge = require("apps.x.badge_center")',
		'expect(source, "if state.is_grayed and not state.user_cancelled and")',
		'expect(source, "return neighbors, ")',
		'expect(logs, "The badge is grayed.")',
		'expect(logs, "Initializing badge…")',
		'expect(logs, "canceled before its end (id=")',
		'expect(badge.set_color, "cancelled")'
	].join('\n'),
	'apps/x/tests/test-badge.cjs': 'assert.match(said, /drawing \\(.*\\) canceled before its end/);',
	'apps/x/data.toml': '# The color of it.\nuser_cancelled = "cancelled"',
	'apps/x/docs/a.md': 'The behavior of `set_color`, in [the file](../badge_center.lua).'
});
assert.match(planned.kept.get('user_cancelled'), /data\.toml/, 'the reason names the holder');

// A second run finds nothing, and a class alone leaves the others as they are.
const again = rewritten(result);
assert.equal(again.planned.texts.size, 0, 'a second run rewrites a file');
assert.equal(again.planned.moves.size, 0, 'a second run moves a file');
const comments = rewritten(TREE, { classes: ['comments'] }).result[SOURCE];
assert.equal(comments, TREE[SOURCE].replace('The colour', 'The color'));
assert.deepEqual(
	rewritten(TREE, { classes: ['comments'], area: 'apps/x/data' }).result[SOURCE],
	TREE[SOURCE],
	'another area is touched'
);

// A regular expression holds the value another program writes.
const READER = { 'a.cjs': 'const anonymisation = /type="anonymisation"/; f(o.anonymisation);' };
assert.match(
	rewritten(READER).result['a.cjs'],
	/^const anonymization = .*"anonymisation".*o\.anonymisation/
);

// PowerShell passes `$Analyser` as `@Analyser`: both follow.
const SHELL = { 'a.ps1': '$Analyser = @(1)\n& $Python @Analyser' };
assert.deepEqual(rewritten(SHELL).result, { 'a.ps1': '$Analyzer = @(1)\n& $Python @Analyzer' });

// The variable a text takes in is out of sight of the code: it stays.
const TAKEN = { 'a/tests/b.py': 'initialised = 1\nprint(f"{initialised}")' };
assert.deepEqual(rewritten(TAKEN).result, TAKEN);

// What another program writes stays, in a string as in a regular expression.
const OUTSIDE = {
	'a/tests/b.cjs':
		"const line = 'if: !cancelled() always';\nassert.match(line, /if: !cancelled\\(\\) always/);"
};
assert.deepEqual(rewritten(OUTSIDE).result, OUTSIDE);

// A vector tests compare with the code holds the names of both.
const VECTORS = { 'a/tests/b.cjs': "expect(at.left_centre, row('grey'));" };
const NAMED = { compared: { 'vectors.json': '{"left_centre": "x"}' } };
assert.deepEqual(rewritten(VECTORS, NAMED).result, VECTORS);

// It follows the digest of a file that changed all the same.
const digest = (text) => createHash('sha256').update(text).digest('hex');
const PINNED = '-- The colour of it.';
const pins = rewritten({ 'a.lua': PINNED }, { compared: { 'pins.json': `"${digest(PINNED)}"` } });
assert.equal(pins.planned.texts.get('pins.json'), `"${digest(pins.result['a.lua'])}"`);

// A field stays where its documentation or an error names it; a key is no quoted line.
const FIELDS = {
	'a.toml': 'colour = 1',
	'a.cjs': '/** @property {string} licence The licence of it. */\nf(o.colour);',
	'a/tests/b.cjs': "assert.match(said, /unknown field colour/, 'colour.red');"
};
assert.deepEqual(rewritten(FIELDS).result, {
	...FIELDS,
	'a.cjs': FIELDS['a.cjs'].replace('The licence', 'The license')
});

// A name the code puts together from a value that stays is not in the code: it stays.
const BUILT = {
	'a.js': "document.getElementById('view_' + name);",
	'b.html': '<i data-view="analysers" id="view_analysers"></i>'
};
assert.deepEqual(rewritten(BUILT).result, BUILT);
// Unless it opens the name of a file, which moves: the code then puts that name together.
const OPENED = {
	'a.lua': 'local id = "agent_" .. kind\nlocal state = "behaviour"',
	'tests/agent_behaviour_contract.lua': 'return {}',
	'tests/b.lua': 'require("tests." .. "agent_behaviour" .. "_contract")'
};
assert.match(rewritten(OPENED).result['tests/b.lua'], /"agent_behavior"/);

// A regular expression quotes a line between its anchors, and a name by its pieces.
const EXPRESSED = {
	'a.py':
		'def live_acknowledgement():\n\traise Failure("Native fixture cancelled")\nkind = "acknowledgement"',
	'tests/b.py': 'self.assertRaisesRegex(Failure, "^Native fixture cancelled$")',
	'tests/c.cjs': 'assert.match(source, /live\\w*acknowledgement/i);'
};
const expressed = rewritten(EXPRESSED).result;
assert.match(expressed['tests/b.py'], /"\^Native fixture canceled\$"/);
assert.match(expressed['tests/c.cjs'], /\\w\*acknowledgment\//);

// Published names stay: an address of the site, a file another version wrote.
const PUBLISHED = {
	[rel('site.routes', 'utilisation/+page.svelte')]: '<p></p>',
	[rel('layouts', 'docs', 'history/old_colour.json')]: '{}',
	// The code that opens a file keeps the name of a file that keeps its own.
	'apps/x/open.lua': 'return read("history/old_colour.json")'
};
assert.deepEqual(rewritten(PUBLISHED).result, PUBLISHED);

assert.deepEqual(parseArgs(['--class=names,files', '--check']).classes, ['names', 'files']);
assert.throws(() => parseArgs(['--class=colours']), /no class/);
assert.throws(() => parseArgs(['--colour']), /no usage/);
console.log('americanize: each class respelled, held names kept, quotations follow, run twice.');
