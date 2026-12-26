// tools/test/test-mutation-template-engine-filters.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine, the Pipeline of a Tag
 * DESCRIPTION:
 * The exact text each filter of the engine types, on blank, accented, emoji and
 * multi-line values, and what a pipeline answers when it has nothing to type:
 * the empty value refusal, `default`, `or_raw`, `hide` and `store`.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const {
	page,
	engineWith,
	render,
	types,
	refusesRender
} = require('./lib/mutation-template-engine-harness.cjs');

const user = (value) => ({ values: { 'user:': value } });

/** `{user|pipeline}` on `value` types `expected`. */
const pipes = (pipeline, value, expected) => types(`{user|${pipeline}}`, expected, user(value));
/** The same, for a result that may be empty. */
const pipesMaybe = (pipeline, value, expected) =>
	types(`{user|${pipeline}|default:-}`, expected || '-', user(value));

function casing() {
	pipes('upper', 'aÉ b', 'AÉ B');
	pipes('lower', 'AÉ B', 'aé b');
	pipes('title', 'éRIC de-LA\tfoNTAINE\nx', 'Éric De-La\tFontaine\nX');
	for (const blank of [' ', '\t', '\r', '\n', '\f', '\v', '-'])
		pipes('title', `aB${blank}cD`, `Ab${blank}Cd`);
	pipes('title', 'a_b.c', 'A_b.c');
	pipes('title', 'a\u00a0B', 'A\u00a0b');
	pipes('capitalize', 'éRIC', 'ÉRIC');
	pipes('capitalize', 'a', 'A');
	pipesMaybe('capitalize', '', '');
}

function blanks() {
	pipes('trim', ' \t\r\n\f\va b \t\r\n\f\v', 'a b');
	pipes('trim', '\u00a0a\u00a0', '\u00a0a\u00a0');
	pipesMaybe('trim', ' \t ', '');
	pipes('squash', 'a \t\r\n\f\v b  c\u00a0\u00a0d', 'a b c\u00a0\u00a0d');
	pipes('squash', ' a ', ' a ');
}

function linesAndWords() {
	for (const end of ['\n', '\r\n', '\r']) {
		const text = ['one', 'two', 'three'].join(end);
		pipes('first_line', text, 'one');
		pipes('line:1', text, 'one');
		pipes('line:2', text, 'two');
		pipes('line:3', text, 'three');
		pipesMaybe('line:4', text, '');
		pipes('lines:1', text, 'one');
		pipes('lines:2', text, 'one\ntwo');
		pipes('lines:9', text, 'one\ntwo\nthree');
	}
	const words = ' \t\r\n\f\vun  deux\ttrois\u00a0x ';
	pipes('word:1', words, 'un');
	pipes('word:2', words, 'deux');
	pipes('word:3', words, 'trois\u00a0x');
	pipesMaybe('word:4', words, '');
	pipesMaybe('word:1', '   ', '');
}

function addresses() {
	pipes('urlencode', 'AZaz09-_.~', 'AZaz09-_.~');
	pipes('urlencode', ' !*/?&=%+\n', '%20%21%2A%2F%3F%26%3D%25%2B%0A');
	pipes('urlencode', 'é€😀\x7f\x80', '%C3%A9%E2%82%AC%F0%9F%98%80%7F%C2%80');
	pipes('urldecode', 'a%20b%c3%A9%2F+', 'a bé/+');
	pipes('urldecode', '%41%61%30%39%46%66', 'Aa09Ff');
	for (const literal of ['%', '%4', '%g1', '%1g', '100%', '%%', '%-1', ' 4', 'é%é'])
		pipes('urldecode', literal, literal);
	pipes('urldecode', '%%41', '%A');
	pipes('urldecode', '%4141', 'A41');
	pipes('urldecode', 'é%41é', 'éAé');
	pipes('slug', '  Été à Ça—Œuvre  2!  ', 'ete-a-ca-oeuvre-2');
	pipes('slug', '--a__b--', 'a-b');
	pipesMaybe('slug', ' ?! ', '');
}

function measures() {
	pipes('reverse', 'ab😀é', 'é😀ba');
	pipes('length', 'ab😀é', '4');
	pipes('replace:a,xy', 'banana', 'bxynxynxy');
	pipes('replace:a,', 'banana', 'bnn');
	pipes('replace:.,-', 'a.b.c', 'a-b-c');
	pipes('truncate:2', 'a😀bc', 'a😀');
	pipes('truncate:9', 'ab', 'ab');
	pipes('pad:4', '7', '0007');
	pipes('pad:4,.', '😀a', '..😀a');
	pipes('pad:4,😀', 'ab', '😀😀ab');
	pipes('pad:2', 'ab', 'ab');
	pipes('pad:1', 'abc', 'abc');
	pipes('prefix:> ', 'a', '> a');
	pipes('suffix:\\n', 'a', 'a\n');
	// Nothing to type: neither a prefix nor a suffix appears.
	types('{user|trim|prefix:>|default:-}', '-', user(' '));
	types('{user|trim|suffix:<|default:-}', '-', user(' '));
	pipes('regex:b+', 'abbc', 'bb');
}

function between() {
	pipes('between:[,]', 'a[b]c[d]', 'b');
	pipes('between:<<,>>', '<<xy>>', 'xy');
	pipes('between:,]', 'ab]c', 'ab');
	pipes('between:[,', 'a[bc', 'bc');
	pipes('between:,', 'abc', 'abc');
	pipes('between:[,]', 'a[bc', 'bc');
	pipes('between:ab,ab', 'abxyab', 'xy');
	pipes('between:a,a', 'xayaz', 'y');
	pipesMaybe('between:[,]', 'abc]', '');
	pipes('between:],[', '[a]b[', 'b');
}

function emptiness() {
	const empty = user('');
	refusesRender('{user}', 'empty_value', 'user', empty);
	// Neither a later function nor a hidden value excuses an empty source.
	refusesRender('{user|length}', 'empty_value', 'user', empty);
	refusesRender('{user|hide}', 'empty_value', 'user', empty);
	types('{user|default:none}', 'none', empty);
	types('{user|upper|default:none}', 'none', empty);
	types('{user|default:x|upper}', 'X', empty);
	types('{user|default:}', '', empty);
	types('{user|default:none}', 'ada', user('ada'));
	// A text a function emptied is refused, unless a default or hide says so.
	refusesRender('{user|trim}', 'empty_value', 'user', user(' '));
	types('{user|hide}', '', user('ada'));
	types('{user|trim|hide}', '', user(' '));
	types('{user|trim|or_raw}', '  ', user('  '));
	types('{user|upper|or_raw}', 'ADA', user('ada'));
	refusesRender('{user|or_raw}', 'empty_value', 'user', empty);
	// A variable that reads no text may type nothing.
	types('{date:[]}', '');
	types('{set:a=}{get:a}', '');
	types('{user|store:n|hide}[{get:n}]', '[ada]', user('ada'));
	types('{user|store:n|upper}{get:n}', 'ADAada', user('ada'));
	types('{set:a=b}{get:a|upper}', 'B');
	refusesRender('{get:a}', 'unset_variable', 'a');
}

function functionRefusals() {
	refusesRender('{user|number}', 'bad_number', 'user', user('abc'));
	refusesRender('{user|base64_decode}', 'bad_base64', 'user', user('!!'));
	types('{user|base64}', 'YWRh', user('ada'));
	types('{user|count_words}', '2', user('a b'));
	// A calculation writes a dot until a function rewrites its result.
	types('{calc:7/2|number:fr}', '3,5');
	types('{calc:2469/2|number:en}', '1,234.5');
	refusesRender('{user|number:fr}', 'ambiguous_number', 'user', user('1.234'));
	types('{calc:1234/1000|number:fr,3}', '1,234');
	refusesRender('{calc:1234/1000|trim|number:fr,3}', 'ambiguous_number', 'calc');
	types('{user|number_words}', 'vingt et un', { ...user('21'), lang: 'fr' });
	types('{user|number_words}', 'twenty-one', { ...user('21'), lang: undefined });
}

/** A filter the registry names and no engine writes is a programming error. */
function unknownImplementation() {
	const bogus = engineWith({
		filters: [...page.registry.filters, { id: 'bogus', arg: 'none', sink: false }]
	});
	assert.throws(
		() => render('{user|bogus}', user('a'), bogus),
		/template filter without implementation: bogus/
	);
}

casing();
blanks();
linesAndWords();
addresses();
measures();
between();
emptiness();
functionRefusals();
unknownImplementation();
console.log('template engine filters: ok');
