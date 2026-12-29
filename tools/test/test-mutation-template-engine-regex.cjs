// tools/test/test-mutation-template-engine-regex.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine, the Portable Regular Expressions
 * DESCRIPTION:
 * What `{value|regex:…}` accepts and refuses, and which text each accepted
 * construct returns: classes, escapes, quantifiers, groups, anchors, the back
 * off after a failed path and the step and depth budgets, each pinned to the
 * last step that fits.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const {
	page,
	engine,
	engineWith,
	refusesParse,
	render,
	types,
	refusesRender
} = require('./lib/mutation-template-engine-harness.cjs');

const NONE = '<none>';

// Inside a tag a brace or a pipe is written behind a backslash, which the engine
// takes off before the pattern is read.
const tag = (pattern) => `{clipboard|regex:${pattern.replace(/[{}|]/g, '\\$&')}|default:${NONE}}`;
const clip = (text) => ({ values: { 'clipboard:': text } });

/** The text the first match of `pattern` gives on `text`; NONE without one. */
const finds = (pattern, text, expected) => types(tag(pattern), expected, clip(text));

function refused(...patterns) {
	for (const pattern of patterns) refusesParse(tag(pattern), 'bad_regex', 1, 'regex');
}

/** Which of `candidates` one character of the pattern matches. */
function matches(pattern, inside, outside) {
	for (const character of inside) finds(`x(${pattern})y`, `x${character}y`, character);
	for (const character of outside) finds(`x(${pattern})y`, `x${character}y`, NONE);
}

function literalsAndDot() {
	finds('b', 'abc', 'b');
	finds('z', 'abc', NONE);
	finds('a.c', 'abc', 'abc');
	finds('a.c', 'a\nc', NONE);
	finds('a.', 'a', NONE);
	finds(']a}', 'x]a}', ']a}');
	finds('😀.', 'a😀é', '😀é');
	refused('');
}

function shorthands() {
	matches('\\d', ['0', '9'], ['/', ':', 'a']);
	matches('\\w', ['0', '9', 'A', 'Z', 'a', 'z', '_'], ['/', ':', '@', '[', '^', '`', '{']);
	matches('\\s', [' ', '\t', '\n', '\v', '\f', '\r'], ['\b', '\x0e', '\x1f', '!', 'a']);
	matches('\\D', ['/', ':', 'a'], ['0', '9']);
	matches('\\W', ['-', ' '], ['a', '_', '5']);
	matches('\\S', ['a', '!'], [' ', '\t']);
	matches('[\\d]', ['0', '9'], ['a']);
	matches('[\\w\\s]', ['a', ' '], ['-']);
	matches('[^\\d]', ['a'], ['5']);
	refused('[\\D]', '[\\W]', '[\\S]');
}

function escapes() {
	matches('\\n', ['\n'], ['n']);
	matches('\\t', ['\t'], ['t']);
	matches('\\r', ['\r'], ['r']);
	matches('[\\n]', ['\n'], ['n']);
	// Every punctuation and the space may be escaped; no letter or digit may.
	for (const mark of ['!', '/', '@', '[', '`', ' ', ']', '*', '+', '?', '.', '(', ')', '^', '$']) {
		matches(`\\${mark}`, [mark], ['a']);
		matches(`[\\${mark}]`, [mark], ['a']);
	}
	for (const mark of ['"', '#', '-', ';', '<', '_']) matches(`\\${mark}`, [mark], ['a']);
	matches('[\\\\]', ['\\'], ['a']);
	refused('\\a', '\\b', '\\A', '\\z', '\\0', '\\9', '\\é', '[\\b]', '[\\1]');
	// A backslash before a protected character stays a literal backslash.
	const raw = `{clipboard|regex:a\\\\\\{|default:${NONE}}`;
	types(raw, 'a\\{', clip('a\\{'));
	finds('\\\\n', 'a\\nb', '\\n');
	finds('a|b', 'b', 'b');
}

function classes() {
	matches('[abc]', ['a', 'c'], ['d']);
	matches('[^abc]', ['d'], ['a', 'c']);
	matches('[]a]', [']', 'a'], ['b']);
	matches('[^]a]', ['b'], [']', 'a']);
	matches('[b-d]', ['b', 'c', 'd'], ['a', 'e']);
	matches('[a-a]', ['a'], ['b', '-']);
	matches('[a-]', ['a', '-'], ['b']);
	matches('[-a]', ['a', '-'], ['b']);
	matches('[a-c-e]', ['a', 'b', 'c', '-', 'e'], ['d']);
	matches('[\\d-z]', ['0', '-', 'z'], ['a', 'y']);
	matches('[\\.-0]', ['.', '/', '0'], ['-', '1']);
	matches('[+-\\-]', ['+', ',', '-'], ['.', '*']);
	matches('[+-\\-x]', ['x', '+'], ['y']);
	matches('[\\n-\\r]', ['\n', '\v', '\r'], ['\t', '\x0e']);
	matches('[a\\]b]', ['a', ']', 'b'], ['\\']);
	refused('[', '[a', '[a-', '[]', '[^]', '[z-a]', '[a-\\d]', '[a-\\q]', '[\\q]', '[a\\\\');
}

function quantifiers() {
	finds('a*', 'aaab', 'aaa');
	finds('ba*', 'bc', 'b');
	finds('a+', 'baa', 'aa');
	finds('ba+', 'bc', NONE);
	finds('ba?', 'baa', 'ba');
	finds('ba?c', 'bc', 'bc');
	finds('ba?c', 'baac', NONE);
	finds('a{3}', 'aaaa', 'aaa');
	finds('a{3}', 'aa', NONE);
	finds('a{2,3}', 'aaaaa', 'aaa');
	finds('a{2,}', 'aaaaa', 'aaaaa');
	finds('a{2,}', 'a', NONE);
	finds('a{0}b', 'ab', 'b');
	finds('a{12}', 'a'.repeat(13), 'a'.repeat(12));
	finds('a*ab', 'aaab', 'aaab');
	finds('a{2}a', 'aa', NONE);
	finds('a{,2}', 'xa{,2}', 'a{,2}');
	finds('a{x}', 'a{x}', 'a{x}');
	finds('a{2x', 'a{2x', 'a{2x');
	finds('a{2,x}', 'a{2,x}', 'a{2,x}');
	finds('a{', 'a{', 'a{');
	finds('a*{x', 'aa{x', 'aa{x');
	finds('{2}', '{2}', '{2}');
	refused('*a', '+a', '?a', 'a**', 'a*?', 'a*+', 'a+?', 'a??', 'a{2}*', 'a{2}{3}', 'a+{2,}');
	const max = page.registry.limits.regex_quantifier_max;
	assert.strictEqual(max, 1000);
	for (const good of [`a{${max}}`, `a{1,${max}}`, `a{${max},}`, 'a{2,2}']) {
		assert.ok(engine.compile(tag(good)).ok, good);
	}
	refused(`a{${max + 1}}`, `a{1,${max + 1}}`, `a{${max + 1},}`, 'a{3,2}');
}

function anchors() {
	finds('^a', 'ab', 'a');
	finds('^b', 'ab', NONE);
	finds('b$', 'ab', 'b');
	finds('a$', 'ab', NONE);
	finds('^ab$', 'ab', 'ab');
	finds('a^b', 'ab', NONE);
	finds('a$b', 'ab', NONE);
	finds('(a|$)', 'b', NONE);
	finds('^{x', '{x', '{x');
	refused('^*', '^+', '^?', '$*', '$+', '^{2}', '${2}');
}

function groups() {
	finds('a(b+)c', 'abbc', 'bb');
	finds('(a)(b)', 'ab', 'a');
	finds('((a)b)', 'ab', 'ab');
	finds('a|b', 'xb', 'b');
	finds('abc|abd', 'abd', 'abd');
	finds('x|y|z', 'z', 'z');
	finds('a(b|c)d', 'acd', 'c');
	// A group a match did not go through gives nothing.
	finds('a|(b)', 'a', NONE);
	finds('(a)x|a', 'ay', NONE);
	finds('a()', 'a', NONE);
	finds('(x)?y', 'y', NONE);
	refused('(', '(a', 'a)', '(?a)', '(?:a)', '(a|*)', '(*)', 'a|*', '*|a', 'a|b|+', '((a)');
}

function repeatedGroups() {
	finds('((ab)+)c', 'ababc', 'abab');
	finds('(a|b)+c', 'abac', 'a');
	finds('((a){1,2})', 'aaaa', 'aa');
	finds('((ab){2})', 'ababab', 'abab');
	finds('((ab){2,})', 'ababab', 'ababab');
	finds('((ab){2})', 'abx', NONE);
	finds('x((ab)*)ab', 'xababab', 'abab');
	finds('((a?){3})b', 'b', NONE);
	finds('(a?){3}b', 'ab', NONE);
	finds('x((a|){3})b', 'xab', 'a');
	finds('(a*)*b', 'aab', 'aa');
	finds('(a*)+b', 'aab', 'aa');
	finds('x()*y', 'xy', NONE);
	finds('x(a*)*y', 'xay', 'a');
}

/** The smallest budget a match fits in gives it; one less refuses. */
function budget(limit, pattern, text, last, expected) {
	const template = tag(pattern);
	types(template, expected, clip(text), engineWith({ limits: { [limit]: last } }));
	refusesRender(
		template,
		'regex_too_complex',
		'clipboard',
		clip(text),
		engineWith({ limits: { [limit]: last - 1 } })
	);
}

function budgets() {
	const steps = (...rest) => budget('regex_max_steps', ...rest);
	// The match itself, then the taken characters, then the back off.
	steps('a', 'a', 2, 'a');
	steps('a*', 'aaa', 5, 'aaa');
	steps('a*b', '', 4, NONE);
	steps('b', 'aab', 6, 'b');
	steps('a*b', 'aaac', 38, NONE);
	const depth = (...rest) => budget('regex_max_depth', ...rest);
	depth('a', 'a', 2, 'a');
	depth('b', 'aaaab', 2, 'b');
	depth('((b))', 'aab', 6, 'b');
	const { limits } = page.registry;
	assert.strictEqual(limits.regex_max_steps, 20000);
	assert.strictEqual(limits.regex_max_depth, 1000);
}

function hostFailure() {
	// Past the stack of the host, its own error comes out, not an empty result.
	const huge = engineWith({ limits: { regex_max_steps: 1e9, regex_max_depth: 1e9 } });
	assert.throws(() => render(tag('(a)*'), clip('a'.repeat(90000)), huge), {
		name: 'RangeError'
	});
}

literalsAndDot();
shorthands();
escapes();
classes();
quantifiers();
anchors();
groups();
repeatedGroups();
budgets();
hostFailure();
console.log('template engine regular expressions: ok');
