// tools/test/test-lib-config-key-tokens.cjs

/**
 * ==============================================================================
 * MODULE: Config-Key Reference Shapes Test
 * DESCRIPTION:
 * Takes every spelling of a constant reference and breaks it one token at a time:
 * only the whole reference reads as its literal, and the rest of the source is
 * left exactly as written.
 *
 * ROOT CAUSE ENCODED:
 * The gates pin literals through this view. A reference collapsed from a wrong
 * shape would satisfy a pin the driver breaks.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	resolve,
	collapseConfigKeys,
	expandConfigKeys,
	expandAhkConfigKeys
} = require('../lib/drivers/config-key-tokens.cjs');
const { scriptTokens } = require('../lib/drivers/script-source.cjs');

const REQUIRE = 'require("settings._generated.keys")';
const tokens = (source) => scriptTokens(source, '.lua');
const strings = (code) =>
	collapseConfigKeys(code)
		.filter(({ kind, value }) => kind === 'string' && value !== 'settings._generated.keys')
		.map(({ value }) => value);

assert.equal(resolve('KEY', 'LLM_ENABLED'), 'llm.enabled');
assert.equal(resolve('LEAF', 'MAX_WORDS'), 'max_words');
assert.equal(resolve('KEY', 'NOT_A_KEY'), undefined);
assert.equal(resolve('TABLE', 'LLM_ENABLED'), undefined);

/** The same token as another kind: a string where code is, code where a string is. */
const otherKind = (token) => ({
	...token,
	kind: token.kind === 'string' ? 'identifier' : 'string'
});

/** The changes of one token; Lua has no string as a field name, so a table is only renamed. */
const changes = (token) => [
	{ ...token, value: 'other' },
	...(['KEY', 'LEAF'].includes(token.value) ? [] : [otherKind(token)])
];

/** Requires that no token of the reference can be cut off, renamed or be of another kind. */
function whole(source, from = 0) {
	const code = tokens(source);
	assert.deepEqual(strings(code), ['llm.enabled'], source);
	for (let i = from; i < code.length; i++) {
		const cut = code.slice(0, i);
		assert.deepEqual(collapseConfigKeys(cut), cut, `${source} cut at ${i}`);
		for (const changed of changes(code[i])) {
			const edited = code.with(i, changed);
			assert.ok(
				!strings(edited).includes('llm.enabled'),
				`${source} with ${changed.kind} ${changed.value} at ${i}`
			);
		}
	}
}
whole('ConfigKeys.KEY.LLM_ENABLED');
whole(`${REQUIRE}.KEY.LLM_ENABLED`);

// An alias counts only when its whole declaration names the module.
for (const declaration of [
	`local CK = ${REQUIRE}`,
	'local CK = ConfigKeys',
	`local A, CK = ${REQUIRE}, ConfigKeys`,
	`local A, CK = ConfigKeys, ${REQUIRE}`,
	`local A, B, CK = ConfigKeys.KEY, ${REQUIRE}.LEAF, ConfigKeys`
]) {
	const use = tokens('f(CK.KEY.LLM_ENABLED)');
	const code = tokens(declaration);
	assert.deepEqual(strings([...code, ...use]), ['llm.enabled'], declaration);
	for (let i = 0; i < code.length; i++) {
		const { value } = code[i];
		// A field name after the module names one of its tables or nothing at all.
		if (value === 'A' || value === 'B') continue;
		for (const changed of changes(code[i]))
			assert.deepEqual(
				strings([...code.with(i, changed), ...use]).filter((text) => text === 'llm.enabled'),
				[],
				`${declaration} with ${changed.kind} ${changed.value} at ${i}`
			);
		collapseConfigKeys(code.slice(0, i));
	}
}
for (const [source, expected] of [
	['local CK = ConfigKeys local DK = CK f(DK.KEY.LLM_ENABLED)', ['llm.enabled']],
	['local K = ConfigKeys.KEY f(K.KEY.LLM_ENABLED)', []],
	['local CK = other, ConfigKeys f(CK.KEY.LLM_ENABLED)', []],
	['local X, CK = other, ConfigKeys f(CK.KEY.LLM_ENABLED)', []],
	['local X, CK = ConfigKeys f(CK.KEY.LLM_ENABLED)', []],
	['CK = ConfigKeys f(CK.KEY.LLM_ENABLED)', []],
	['local CK; ConfigKeys.load() f(CK.KEY.LLM_ENABLED)', []],
	['local CK f(CK.KEY.LLM_ENABLED)', []],
	['local function CK() end f(CK.KEY.LLM_ENABLED)', []],
	['x.ConfigKeys.KEY.LLM_ENABLED', []],
	['x:ConfigKeys.KEY.LLM_ENABLED', []],
	[`x.${REQUIRE}.KEY.LLM_ENABLED`, []],
	[`x:${REQUIRE}.KEY.LLM_ENABLED`, []],
	['x = ConfigKeys.KEY.LLM_ENABLED', ['llm.enabled']],
	['"." ConfigKeys.KEY.LLM_ENABLED', ['.', 'llm.enabled']],
	[`x + ${REQUIRE}.KEY.LLM_ENABLED`, ['llm.enabled']],
	['f(ConfigKeys.KEY.LLM_ENABLED, ConfigKeys.LEAF.MAX_WORDS)', ['llm.enabled', 'max_words']],
	[`f(${REQUIRE}.LEAF.MAX_WORDS, ${REQUIRE}.KEY.LLM_ENABLED)`, ['max_words', 'llm.enabled']]
])
	assert.deepEqual(strings(tokens(source)), expected, source);

for (const reference of ['ConfigKeys', REQUIRE]) {
	const unknown = tokens(`f(${reference}.KEY.NOT_A_KEY)`);
	assert.deepEqual(collapseConfigKeys(unknown), unknown, 'an unknown constant stays as written');
}

// What follows a reference is still there, at its own place.
for (const source of ['f(ConfigKeys.KEY.LLM_ENABLED, y)', `f(${REQUIRE}.KEY.LLM_ENABLED, y)`]) {
	const seen = collapseConfigKeys(tokens(source));
	assert.deepEqual(
		seen.map(({ value }) => value),
		['f', '(', 'llm.enabled', ',', 'y', ')']
	);
	const { start, end } = seen[2];
	assert.ok(source.slice(start, end).endsWith('KEY.LLM_ENABLED'));
	assert.equal(source.slice(0, start) + source.slice(end), 'f(, y)');
}

for (const [source, expected] of [
	['f("a", ConfigKeys.KEY.LLM_ENABLED)', 'f("a", "llm.enabled")'],
	["f('a', [[b]], ConfigKeys.KEY.LLM_ENABLED) -- end", 'f(\'a\', [[b]], "llm.enabled") -- end'],
	[`${REQUIRE}.LEAF.MAX_WORDS`, '"max_words"'],
	['no reference', 'no reference'],
	['f("a\\065", \'b\')', 'f("a\\065", \'b\')'],
	["-- it's\nf(ConfigKeys.KEY.LLM_ENABLED)", '-- it\'s\nf("llm.enabled")'],
	['', '']
])
	assert.equal(expandConfigKeys(source), expected);

for (const [source, expected] of [
	['x := ConfigLeaf.MAX_WORDS', 'x := "max_words"'],
	[
		'x := ConfigKey.LLM_ENABLED ; ConfigKey.LLM_ENABLED',
		'x := "llm.enabled" ; ConfigKey.LLM_ENABLED'
	],
	['x := MenuCommand.SCOPE_RESTORE', 'x := "scope_restore"'],
	['a["ConfigLeaf.MAX_WORDS"] ConfigLeaf.MAX_WORDS', 'a["ConfigLeaf.MAX_WORDS"] "max_words"'],
	["'`'' ConfigLeaf.MAX_WORDS ''", "'`'' \"max_words\" ''"],
	['"unclosed\nConfigLeaf.MAX_WORDS "', '"unclosed\n"max_words" "'],
	["'unclosed\nConfigLeaf.MAX_WORDS '", '\'unclosed\n"max_words" \''],
	["x := 'ConfigLeaf.MAX_WORDS'", "x := 'ConfigLeaf.MAX_WORDS'"],
	[';ConfigLeaf.MAX_WORDS', ';ConfigLeaf.MAX_WORDS'],
	['x;ConfigLeaf.MAX_WORDS', 'x;"max_words"'],
	['; one\nConfigLeaf.MAX_WORDS', '; one\n"max_words"'],
	['MyConfigLeaf.MAX_WORDS', 'MyConfigLeaf.MAX_WORDS'],
	['ConfigLeaf.max_words', 'ConfigLeaf.max_words'],
	['ConfigLeaf.MAX_WORDSx', 'ConfigLeaf.MAX_WORDSx'],
	['ConfigLeaf.LLM_ENABLED', 'ConfigLeaf.LLM_ENABLED']
])
	assert.equal(expandAhkConfigKeys(source), expected);
console.log('[OK] config-key references: only a whole reference reads as its literal.');
