// tools/test/test-mutation-redact-secrets.cjs

/**
 * ==============================================================================
 * MODULE: Diagnostics Redaction of Secrets and Addresses
 * DESCRIPTION:
 * Pins, character by character, what the page-side redactor removes as a token,
 * a URL credential, a bearer credential, a key=value secret or an e-mail
 * address, and what it must leave readable next to one.
 *
 * FEATURES & RATIONALE:
 * 1. Small synthetic rules: each rule is exercised alone, so a neighbour rule
 *    cannot hide what it missed. The shipped rules stay pinned by the vectors
 *    the three language ports replay.
 * 2. Character classes are swept over every ASCII character, both as the
 *    character that extends a match and as the one that ends it.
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
 * @param {Array<[string, string]>} cases Input and expected output.
 */
function redacts(active, cases) {
	for (const [input, expected] of cases) {
		assert.equal(apply(input, active), expected, JSON.stringify(input));
	}
}

/**
 * Asserts which ASCII characters continue a run, by putting each one between
 * two halves of a match.
 * @param {object} active Rules in force.
 * @param {string[]} members The characters of the class.
 * @param {function(string): string} input Text holding the character.
 * @param {string} whole Output when the character belongs to the run.
 * @param {string} label
 */
function sweepsClass(active, members, input, whole, label) {
	const found = ASCII.filter((ch) => apply(input(ch), active) === whole);
	assert.deepEqual(found.sort(), [...members].sort(), label);
}

// =========================
// =========================
// ======= 1/ Tokens =======
// =========================
// =========================

const token = (charset, min = 4) =>
	rules({ token_prefixes: [{ prefix: 'pk_', charset, min_length: min }] });

for (const [charset, extra] of [
	['alnum', ''],
	['word', '_'],
	['word_dash', '_-'],
	['jwt', '_-.']
]) {
	sweepsClass(
		token(charset),
		[...ALNUM, ...extra],
		(ch) => `pk_abcd${ch}efgh`,
		'<secret>',
		`the ${charset} charset`
	);
}
redacts(token('alnum'), [
	['pk_abcd', '<secret>'],
	['pk_abc', 'pk_abc'],
	['pk_', 'pk_'],
	['a pk_abcd, pk_efgh.', 'a <secret>, <secret>.'],
	['PK_abcd', 'PK_abcd'],
	['pk_ab pk_abcd', 'pk_ab <secret>'],
	['éabcd pk_abcd', 'éabcd <secret>']
]);
// A prefix inside a longer word starts nothing; any other neighbour does
sweepsClass(
	token('alnum'),
	[...ALNUM, '_'],
	(ch) => (apply(`${ch}pk_abcd`, token('alnum')) === `${ch}pk_abcd` ? 'kept' : 'removed'),
	'kept',
	'the characters that make a prefix part of a word'
);
redacts(
	rules({
		token_prefixes: [
			{ prefix: 'aa-', charset: 'alnum', min_length: 2 },
			{ prefix: 'bb-', charset: 'word', min_length: 3 }
		]
	}),
	[['aa-xy bb-x_y bb-xy', '<secret> <secret> bb-xy']]
);
assert.throws(
	() => apply('text', token('nope')),
	(error) => error.message === 'redact: unknown charset nope'
);

// ==================================
// ==================================
// ======= 2/ URL Credentials =======
// ==================================
// ==================================

sweepsClass(
	rules(),
	// Any character but the ones that end the authority part of a URL.
	ASCII.filter((ch) => !' \t\n\v\f\r"/\\?#'.includes(ch)),
	(ch) => `x://ab${ch}cd@h`,
	'x://<secret>@h',
	'the characters of a URL credential'
);
redacts(rules(), [
	['x://a@h', 'x://<secret>@h'],
	['x://@h', 'x://@h'],
	['x://h/p', 'x://h/p'],
	['x://user', 'x://user'],
	['://a@h and y://b:c@h', '://<secret>@h and y://<secret>@h']
]);

// ====================================
// ====================================
// ======= 3/ Bearer Credential =======
// ====================================
// ====================================

sweepsClass(
	rules(),
	[...ALNUM, ...'._~+/=-'],
	(ch) => `bearer abcd${ch}efgh`,
	'bearer <secret>',
	'the characters of a bearer token'
);
sweepsClass(
	rules(),
	[' ', '\t'],
	(ch) => apply(`Bearer${ch}abcdefgh`, rules()).replace(ch, '-'),
	'Bearer-<secret>',
	'the blanks before a bearer token'
);
redacts(rules(), [
	['BEARER \t abcdefgh, end', 'BEARER \t <secret>, end'],
	['bearer abcdefg', 'bearer abcdefg'],
	['bearer', 'bearer'],
	['bearerabcdefgh', 'bearerabcdefgh'],
	['xbearer abcdefgh', 'xbearer abcdefgh'],
	['_bearer abcdefgh', '_bearer abcdefgh'],
	['(bearer abcdefgh)', '(bearer <secret>)']
]);

// ====================================
// ====================================
// ======= 4/ Key=Value Secrets =======
// ====================================
// ====================================

const keyed = rules({ secret_keys: ['key', 'pass'] });
const stops = ' \t\n\v\f\r"\',;)}&';
sweepsClass(
	keyed,
	ASCII.filter((ch) => !stops.includes(ch)),
	(ch) => `key=abcdef${ch}ghijkl`,
	'key=<secret>',
	'the characters of an unquoted value'
);
sweepsClass(
	keyed,
	['=', ':'],
	(ch) => apply(`key${ch}abcdef`, keyed).replace(ch, '-'),
	'key-<secret>',
	'the separators of a key and its value'
);
redacts(keyed, [
	['key=abcdef', 'key=<secret>'],
	['key=abcde', 'key=abcde'],
	['key=', 'key='],
	['key', 'key'],
	['KEY \t: \tabcdef next', 'KEY \t: \t<secret> next'],
	['"key": "abcdef"', '"key": "<secret>"'],
	["'key' = 'abcdef'", "'key' = '<secret>'"],
	['`key`=abcdef', '`key`=abcdef'],
	['key abcdef', 'key abcdef'],
	['key\n=abcdef', 'key\n=abcdef'],
	['akey=abcdef', 'akey=abcdef'],
	['_key=abcdef', '_key=<secret>'],
	['keys=abcdef', 'keys=abcdef'],
	['key_=abcdef', 'key_=abcdef'],
	['-key=abcdef', '-key=<secret>'],
	['key=abcdef&pass=ghijkl;x', 'key=<secret>&pass=<secret>;x'],
	['key=short pass=ghijkl', 'key=short pass=<secret>'],
	// The length counts characters, so an emoji is one
	['key=😀😀😀😀😀', 'key=😀😀😀😀😀'],
	['key=😀😀😀😀😀😀', 'key=<secret>'],
	['key=abc\u00a0def', 'key=<secret>']
]);

// ==========================
// ==========================
// ======= 5/ E-mails =======
// ==========================
// ==========================

sweepsClass(
	rules(),
	[...ALNUM, ...'._%+-'],
	(ch) => `ab${ch}cd@host.fr`,
	'<email>',
	'the characters of a local part'
);
sweepsClass(
	rules(),
	[...ALNUM, '.', '-'],
	(ch) => `me@ab${ch}cd.fr`,
	'<email>',
	'the characters of a domain'
);
sweepsClass(
	rules(),
	ASCII.filter((ch) => /[A-Za-z]/.test(ch)),
	(ch) => `me@host.a${ch}b`,
	'<email>',
	'the characters of a top-level domain'
);
redacts(rules(), [
	['a@b.fr', '<email>'],
	['a@b.f', 'a@b.f'],
	['a@b', 'a@b'],
	['a@.fr', 'a@.fr'],
	['a@..fr', '<email>'],
	['@b.fr', '@b.fr'],
	[' @b.fr', ' @b.fr'],
	['a@', 'a@'],
	['a@-.', 'a@-.'],
	['a@b.1a', 'a@b.1a'],
	['a@b.a1', 'a@b.a1'],
	['a@b.fr.', '<email>.'],
	['a@b.fr-.-', '<email>-.-'],
	['x a@b.fr, c@d.com!', 'x <email>, <email>!'],
	// An address that shares its start with the previous one begins after it
	['a@b.fr@c.fr', '<email><email>'],
	['a@b@c.fr', 'a@<email>'],
	['a@b.fr:7', 'a@b.fr:7'],
	['a@b.fr:', '<email>:'],
	['a@b.fr:x', '<email>:x'],
	['a@b.fr;7', '<email>;7'],
	['a@b.fr :7', '<email> :7'],
	['a@b.fr::7', '<email>::7']
]);

// ===============================
// ===============================
// ======= 6/ The Refusals =======
// ===============================
// ===============================

/**
 * Asserts that apply() throws exactly this message.
 * @param {string} message
 * @param {...*} args Arguments of apply.
 */
function refuses(message, ...args) {
	assert.throws(
		() => apply(...args),
		(error) => error.message === message,
		message
	);
}

for (const text of [undefined, null, 5, ['a']]) {
	refuses('redact: text must be a string', text, rules());
}
for (const missing of [undefined, null, 'rules', 7]) {
	refuses('redact: rules must be the decoded redaction.json', 'text', missing);
}
for (const change of [
	{ path_name_max_words: '3' },
	{ path_name_max_words: undefined },
	{ path_name_max_words: 0 },
	{ config_placeholder: null },
	{ config_name_placeholder: 1 },
	{ config_known_names: 'logs' }
]) {
	refuses(
		'redact: the rules lack the path name and configuration directory settings',
		'text',
		rules(change)
	);
}
assert.equal(apply('text', rules({ path_name_max_words: 1 })), 'text');
assert.equal(apply('', rules()), '');

console.log('[OK] diagnostics redaction of secrets and addresses');
