// tools/test/test-mutation-redact-paths.cjs

/**
 * ==============================================================================
 * MODULE: Diagnostics Redaction of Folders and Names
 * DESCRIPTION:
 * Pins what the page-side redactor makes of the home folder, the account name,
 * other accounts' profile folders and the names below the configuration
 * directory: every spelling, where a name ends, and the lookalikes it keeps.
 *
 * FEATURES & RATIONALE:
 * 1. Small synthetic rules: each rule is exercised alone, so a neighbour rule
 *    cannot hide what it missed. The shipped rules stay pinned by the vectors
 *    the three language ports replay.
 * 2. Character classes are swept over every ASCII character and over the
 *    boundaries of the non-ASCII range.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const paths = require('../lib/repo-paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const SOURCE = path.join(paths.REPO_ROOT, paths.rel('lab.ui'), 'redact.js');
const sandbox = withMutant({ window: {} });
vm.runInContext(fs.readFileSync(SOURCE, 'utf8'), vm.createContext(sandbox), { filename: SOURCE });
const { apply } = sandbox.window.ErgoptiRedact;

const ASCII = Array.from({ length: 0x80 }, (_, code) => String.fromCharCode(code));
const ALNUM = ASCII.filter((ch) => /[A-Za-z0-9]/.test(ch));

/**
 * Rules where only the named keys are active.
 * @param {object} [changes] Keys to set.
 * @returns {object}
 */
function rules(changes = {}) {
	return {
		home_placeholder: '~',
		account_placeholder: '<user>',
		secret_placeholder: '<secret>',
		email_placeholder: '<email>',
		foreign_home_markers: [],
		shared_profile_names: [],
		path_name_max_words: 3,
		config_placeholder: '<config>',
		config_name_placeholder: '<name>',
		config_known_names: [],
		min_account_name_length: 3,
		token_prefixes: [],
		bearer_min_length: 8,
		secret_keys: [],
		secret_value_min_length: 6,
		...changes
	};
}

/**
 * Asserts the redaction of each input.
 * @param {object} active Rules in force.
 * @param {object} context Home, user, configuration directory and folding.
 * @param {Array<[string, string]>} cases Input and expected output.
 */
function redacts(active, context, cases) {
	for (const [input, expected] of cases) {
		assert.equal(apply(input, active, context), expected, JSON.stringify(input));
	}
}

/**
 * The ASCII characters for which a text stays exactly as it was.
 * @param {object} active Rules in force.
 * @param {object} context
 * @param {function(string): string} input Text holding the character.
 * @returns {string[]}
 */
function keptWith(active, context, input) {
	return ASCII.filter((ch) => apply(input(ch), active, context) === input(ch));
}

// ==============================
// ==============================
// ======= 1/ Home Folder =======
// ==============================
// ==============================

redacts(rules(), { home: '/u/bob' }, [
	['/u/bob', '~'],
	['/u/bob/x and /u/bob', '~/x and ~'],
	['\\u\\bob\\x', '~\\x'],
	['/U/bob', '/U/bob'],
	['/u/BOB', '/u/BOB'],
	['/u/bobby /u/bob', '/u/bobby ~']
]);
redacts(rules(), { home: 'C:\\u\\bob' }, [
	['C:\\u\\bob\\x C:/u/bob/x', '~\\x ~/x'],
	['c:\\u\\bob', 'c:\\u\\bob']
]);
// Any number of trailing separators in the context, of either style
for (const home of ['/u/bob/', '/u/bob//', '/u/bob\\', '/u/bob/\\/']) {
	redacts(rules(), { home }, [['at /u/bob/x', 'at ~/x']]);
}
// A context that mixes both styles is found as it is spelled and in each style
redacts(rules(), { home: 'C:\\u/bob' }, [['C:\\u/bob C:/u/bob C:\\u\\bob', '~ ~ ~']]);
redacts(rules(), { home: 'C:\\U\\Bob', case_insensitive: true }, [
	['c:/u/BOB/x C:\\u\\bOb', '~/x ~'],
	['İ c:\\u\\bob\\É', 'İ ~\\É']
]);
// Only the exact flag folds the case
for (const flag of ['true', 1, {}]) {
	redacts(rules(), { home: '/u/bob', case_insensitive: flag }, [['/U/BOB', '/U/BOB']]);
}
// The folding covers A to Z whole and nothing else
redacts(rules(), { home: '/AZ@[', case_insensitive: true }, [
	['/az@[ /az`[ /az@{', '~ /az`[ /az@{']
]);
assert.deepEqual(
	keptWith(rules(), { home: '/u/bob' }, (ch) => `/u/bob${ch}`).sort(),
	[...ALNUM, '_', '.', '-'].sort(),
	'the characters that make a longer folder name'
);
// A replacement is never read again, even where it spells the folder anew
redacts(rules({ home_placeholder: '/u' }), { home: '/u/v' }, [['/u/v/v/x', '/u/v/x']]);
for (const home of [undefined, null, 5, '', '/', '\\/']) {
	redacts(rules(), { home }, [['a / b \\ 5', 'a / b \\ 5']]);
}

// ===============================
// ===============================
// ======= 2/ Account Name =======
// ===============================
// ===============================

redacts(rules(), { user: 'ann' }, [
	['ann', '<user>'],
	['ann, (ann) ann', '<user>, (<user>) <user>'],
	['Ann ANN', 'Ann ANN'],
	['joann anna', 'joann anna']
]);
redacts(rules(), { user: 'Ann', case_insensitive: true }, [
	['ann ANN joANN', '<user> <user> joANN']
]);
for (const input of [(ch) => `${ch}ann`, (ch) => `ann${ch}`]) {
	assert.deepEqual(
		keptWith(rules(), { user: 'ann' }, input).sort(),
		[...ALNUM, '_'].sort(),
		'the characters that make a longer word'
	);
}
redacts(rules(), { user: 'an' }, [['an', 'an']]);
// The length counts characters, so an emoji is one
redacts(rules(), { user: '😀😀' }, [['😀😀', '😀😀']]);
redacts(rules(), { user: '😀😀😀' }, [['😀😀😀', '<user>']]);
redacts(rules({ min_account_name_length: 1 }), { user: undefined }, [['undefined', 'undefined']]);
redacts(rules({ min_account_name_length: 1 }), { user: ['a'] }, [['a', 'a']]);

// ========================================
// ========================================
// ======= 3/ Other Profile Folders =======
// ========================================
// ========================================

const profiles = rules({
	foreign_home_markers: ['/home/', '\\Users\\'],
	shared_profile_names: ['public', 'shared']
});
redacts(profiles, {}, [
	['/home/bob', '/home/<user>'],
	['/home/b/x', '/home/<user>/x'],
	['/HOME/Bob/x C:\\users\\Eve\\y', '/HOME/<user>/x C:\\users\\<user>\\y'],
	['/home/', '/home/'],
	['/home/ bob', '/home/ bob'],
	['/home//x', '/home//x'],
	['/home/Public/x /home/SHARED', '/home/Public/x /home/SHARED'],
	['/home/publicly', '/home/<user>'],
	// A name of several words counts whole only when it ends like a name
	['/home/John Smith/x', '/home/<user>/x'],
	['/home/John Smith', '/home/<user>'],
	['/home/John Smith went', '/home/<user>'],
	['/home/John Smith went home', '/home/<user> Smith went home'],
	['/home/John Q Smith/x', '/home/<user>/x'],
	['/home/John Q R Smith/x', '/home/<user> Q R Smith/x'],
	['/home/John  Smith/x', '/home/<user>  Smith/x'],
	['/home/John, Smith/x', '/home/<user>, Smith/x'],
	['/home/John,Smith/x', '/home/<user>,Smith/x'],
	['/home/John (x)/y', '/home/<user> (x)/y'],
	['/home/John ', '/home/<user> '],
	['/home/John /x', '/home/<user> /x'],
	['/home/John S (x)/y', '/home/<user> S (x)/y']
]);
redacts(rules({ foreign_home_markers: ['/home/'], path_name_max_words: 1 }), {}, [
	['/home/John Smith/x', '/home/<user> Smith/x'],
	['/home/John/x', '/home/<user>/x']
]);
redacts(rules({ foreign_home_markers: ['/home/'], path_name_max_words: 2 }), {}, [
	['/home/John Smith/x', '/home/<user>/x'],
	['/home/John Q Smith/x', '/home/<user> Q Smith/x']
]);
// The characters a name ends at, seen after its second word
assert.deepEqual(
	ASCII.filter((ch) => apply(`/home/a b${ch}!`, profiles, {}) === `/home/<user>${ch}!`),
	['\n', '\r', '"', "'", '/', '\\'],
	'the characters that end a name of several words'
);
// The characters of a name, ASCII then the edges of the rest
const nameCharacters = [...ALNUM, '_', '.', '-'];
assert.deepEqual(
	ASCII.filter((ch) => apply(`/home/a${ch}b!`, profiles, {}) === '/home/<user>!').sort(),
	nameCharacters.sort(),
	'the ASCII characters of a name'
);
for (const ch of ['\u0080', 'é', '\u2025', '\u2027', '\uffff', '😀']) {
	redacts(profiles, {}, [[`/home/a${ch}b!`, '/home/<user>!']]);
}
redacts(profiles, {}, [['/home/a…b!', '/home/<user>…b!']]);

// ==========================================
// ==========================================
// ======= 4/ Configuration Directory =======
// ==========================================
// ==========================================

const config = rules({ config_known_names: ['Logs', 'config.toml'] });
const posix = { config_dir: '/c/erg' };
redacts(config, posix, [
	['/c/erg', '<config>'],
	['/c/erg/', '<config>/'],
	['/c/erg//x', '<config>//<name>'],
	['/c/erg/mine', '<config>/<name>'],
	['/c/erg/Logs/config.toml', '<config>/Logs/config.toml'],
	['/c/erg/LOGS/mine/CONFIG.TOML', '<config>/LOGS/<name>/CONFIG.TOML'],
	['/c/erg/logs2', '<config>/<name>'],
	['\\c\\erg\\logs\\x y\\z', '<config>\\logs\\<name>\\<name>'],
	['/c/erg/a b/c d', '<config>/<name>/<name>'],
	['/c/erg/a b, c', '<config>/<name> b, c'],
	['/c/erg, /c/erg/x; /c/erg/y', '<config>, <config>/<name>; <config>/<name>'],
	['/c/erg2/x /C/erg/x', '/c/erg2/x /C/erg/x'],
	['/c/ergé/x', '/c/ergé/x'],
	['/c/erg…', '<config>…'],
	['/c/erg:/x', '<config>:/x']
]);
redacts(rules({ path_name_max_words: 1 }), posix, [['/c/erg/a b/c', '<config>/<name> b/c']]);
assert.deepEqual(
	keptWith(config, posix, (ch) => `/c/erg${ch}`).sort(),
	nameCharacters.sort(),
	'the characters that make another folder of the configuration directory'
);

// A quoted path ends at its own quote, whatever the names hold
redacts(config, posix, [
	["'/c/erg/a b, (c) d'/e", "'<config>/<name>'/e"],
	['"/c/erg/it\'s mine/x!y" z', '"<config>/<name>/<name>" z'],
	['\'/c/erg/say "hi" (x)\' z', "'<config>/<name>' z"],
	["'/c/erg/a (b)\\c' z", "'<config>/<name>\\<name>' z"],
	["'/c/erg/logs/open (x)", "'<config>/logs/<name>"],
	["'/c/erg/open (x)\nnext/y", "'<config>/<name>\nnext/y"],
	["'/c/erg/open (x)\rnext/y", "'<config>/<name>\rnext/y"],
	["'/c/erg//x (y)'", "'<config>//<name>'"],
	["'/c/erg/'", "'<config>/'"],
	["'/c/erg'", "'<config>'"],
	['(/c/erg/a (b)', '(<config>/<name> (b)'],
	['`/c/erg/a (b)`', '`<config>/<name> (b)`']
]);

// Spellings, trailing separators and folding of the directory itself
redacts(config, { config_dir: 'C:\\c\\erg' }, [
	['C:\\c\\erg\\x C:/c/erg/x c:\\c\\erg', '<config>\\<name> <config>/<name> c:\\c\\erg']
]);
redacts(config, { config_dir: 'C:\\c/erg' }, [
	['C:\\c/erg C:/c/erg C:\\c\\erg', '<config> <config> <config>']
]);
for (const config_dir of ['/c/erg/', '/c/erg//', '/c/erg\\/']) {
	redacts(config, { config_dir }, [['/c/erg/x', '<config>/<name>']]);
}
redacts(config, { config_dir: '/C/Erg', case_insensitive: true }, [
	['/c/ERG/Mine', '<config>/<name>']
]);
for (const config_dir of [undefined, null, 5, '', '/', '\\']) {
	redacts(config, { config_dir }, [['a / b \\x 5/y', 'a / b \\x 5/y']]);
}

// Below the home folder it is found raw and as the home pass left it
const below = { home: '/u/bob', config_dir: '/u/bob/.erg' };
redacts(config, below, [
	['/u/bob/.erg/x ~/.erg/y ~/z', '<config>/<name> <config>/<name> ~/z'],
	["'~/.erg/a (b)'", "'<config>/<name>'"]
]);
redacts(config, { home: '/U/Bob', config_dir: '/u/bob/.Erg', case_insensitive: true }, [
	['~/.eRG/y', '<config>/<name>']
]);
redacts(config, { home: '/U/Bob', config_dir: '/u/bob/.erg' }, [['~/.erg/y', '~/.erg/y']]);
redacts(config, { ...below, case_insensitive: false }, [['~/.ERG/y', '~/.ERG/y']]);

// ===============================
// ===============================
// ======= 5/ All Together =======
// ===============================
// ===============================

// A context that is no object carries nothing
for (const context of [undefined, null, 'home', 5]) {
	assert.equal(apply('at home', rules(), context), 'at home');
}
assert.equal(
	apply(
		'/u/bob',
		rules(),
		Object.assign(() => {}, { home: '/u/bob' })
	),
	'/u/bob'
);
// Nothing but the folders of the context is searched for
for (const text of ['Stryker was here', 'Stryker was here!']) {
	assert.equal(apply(text, rules(), { home: '/u/bob', config_dir: '/c/erg' }), text);
}
// Secrets go first, then folders, addresses and the account name
assert.equal(
	apply(
		'key=bob-secret /u/bob/.erg/x /u/bob/y /home/eve bob@host.fr bob x://bob:p@h bearer bob-abcd pk_bob1',
		rules({
			secret_keys: ['key'],
			foreign_home_markers: ['/home/'],
			token_prefixes: [{ prefix: 'pk_', charset: 'alnum', min_length: 4 }]
		}),
		{ ...below, user: 'bob' }
	),
	'key=<secret> <config>/<name> ~/y /home/<user> <email> <user> x://<secret>@h bearer <secret> <secret>'
);

console.log('[OK] diagnostics redaction of folders and names');
