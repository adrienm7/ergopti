// tools/test/test-mutation-template-engine-parse.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine, Parsing of Text and Arguments
 * DESCRIPTION:
 * What the JavaScript template engine answers to plain text, braces, variable
 * names and each kind of argument: the whole parsed tree, or the whole refusal
 * with its reason, position and name, on both sides of every bound.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const {
	page,
	host,
	engine,
	engineWith,
	compile,
	parses,
	nodeOf,
	variable,
	refusesParse
} = require('./lib/mutation-template-engine-harness.cjs');

const ok = (nodes, secret = false, draw = null) => ({ ok: true, nodes, secret, draw });
const text = (s) => ({ t: 'text', s });

function moduleShape() {
	assert.throws(() => page.Template.create(undefined), /template registry: version 1 expected/);
	assert.throws(
		() => page.Template.create({ ...page.registry, version: 2 }),
		/template registry: version 1 expected/
	);
	assert.ok(Object.isFrozen(engine));
	assert.ok(Object.isFrozen(page.Template));
	const shipped = page.Template.create(page.registry);
	assert.strictEqual(shipped.registry, page.registry);
	assert.strictEqual(shipped.limits, page.registry.limits);
	assert.strictEqual(page.Template.providerKey('pi', 'iban'), 'pi:iban');
	assert.strictEqual(page.Template.providerKey('user'), 'user:');
	// A host with `module` receives the engine as its export.
	const node = vm.createContext({ module: { exports: {} } });
	vm.runInContext(fs.readFileSync(shared('ui/hotstring_template.js'), 'utf8'), node);
	assert.deepStrictEqual(Object.keys(node.module.exports), ['create', 'providerKey']);
	assert.throws(() => engine.compile(12), /template output must be a string/);
	// A failure that is no refusal is not turned into one.
	const broken = engineWith({ key_aliases: undefined });
	assert.throws(() => broken.compile('{key:a}'), { name: 'TypeError' });
}

function textAndBraces() {
	assert.deepStrictEqual(compile(''), ok([]));
	assert.deepStrictEqual(compile('plain text'), ok([text('plain text')]));
	assert.deepStrictEqual(compile('{{a}}b{{'), ok([text('{a}b{')]));
	assert.deepStrictEqual(compile('x{user}y'), ok([text('x'), variable('user', {}, 2), text('y')]));
	refusesParse('ab}', 'unbalanced_brace', 3);
	refusesParse('ab}c', 'unbalanced_brace', 3);
	refusesParse('ab{user', 'unbalanced_brace', 3);
	refusesParse('{user{host}', 'unbalanced_brace', 1);
	refusesParse('😀é{', 'unbalanced_brace', 3);
	refusesParse('a{}', 'empty_tag', 2);
	refusesParse('a{:x}', 'empty_tag', 2);
	refusesParse('a{|upper}', 'empty_tag', 2);
	refusesParse('{nope}', 'unknown_variable', 1, 'nope');
	refusesParse('{User}', 'unknown_variable', 1, 'User');
	// An identifier outside [a-z_] is refused even if a registry were to hold it.
	const odd = engineWith({
		variables: [...page.registry.variables, { id: 'X1', arg: 'none', os: {} }]
	});
	refusesParse('{X1}', 'unknown_variable', 1, 'X1', undefined, odd);
}

function templateLength() {
	const max = page.registry.limits.template_max_chars;
	assert.strictEqual(max, 2000);
	parses('a'.repeat(max));
	parses('😀'.repeat(max));
	refusesParse('a'.repeat(max + 1), 'template_too_long', 1);
}

function operatingSystems() {
	for (const os of ['windows', 'macos', 'linux'])
		refusesParse('{ask:x}', 'unavailable_on_os', 1, 'ask', { os });
	refusesParse('{clipboard_history:2}', 'unavailable_on_os', 1, 'clipboard_history', {
		os: 'macos'
	});
	parses('{clipboard_history:2}', { os: 'windows' });
	// `partial` is offered; without an os nothing is refused.
	parses('{url}', { os: 'linux' });
	assert.deepStrictEqual(nodeOf('{ask:x}'), variable('ask', { text: 'x' }));
}

function presenceOfArguments() {
	refusesParse('{user:x}', 'unexpected_argument', 1, 'user');
	refusesParse('{user:}', 'unexpected_argument', 1, 'user');
	refusesParse('{pi}', 'missing_argument', 1, 'pi');
	refusesParse('{pi:}', 'missing_argument', 1, 'pi');
	refusesParse('{wait}', 'missing_argument', 1, 'wait');
	refusesParse('{date:}', 'bad_argument', 1, 'date');
	refusesParse('{password:}', 'bad_argument', 1, 'password');
	assert.deepStrictEqual(nodeOf('{date}'), variable('date'));
	assert.deepStrictEqual(nodeOf('{type:}'), variable('type', { text: '' }));
	assert.deepStrictEqual(nodeOf('{notify:}'), variable('notify', { text: '' }));
	refusesParse('{type}', 'missing_argument', 1, 'type');
}

function integerArguments() {
	const bounds = [
		['clipboard_history', 1, 25],
		['short_id', 4, 64],
		['hex_id', 1, 64],
		['password', 8, 128],
		['lorem', 1, 200],
		['sleep', 1, 60]
	];
	for (const [name, low, high] of bounds) {
		assert.strictEqual(nodeOf(`{${name}:${low}}`).n, low, name);
		assert.strictEqual(nodeOf(`{${name}:${high}}`).n, high, name);
		refusesParse(`{${name}:${low - 1}}`, 'bad_argument', 1);
		refusesParse(`{${name}:${high + 1}}`, 'bad_argument', 1);
	}
	for (const bad of ['x', '1.5', '-1', '+5', ' 5', '5 '])
		refusesParse(`{hex_id:${bad}}`, 'bad_argument', 1);
	// Nine digits at most, whatever the value.
	assert.strictEqual(nodeOf('{hex_id:000000008}').n, 8);
	refusesParse('{hex_id:0000000008}', 'bad_argument', 1);
	assert.strictEqual(nodeOf('{short_id}').n, 8);
	assert.strictEqual(nodeOf('{password}').n, 20);
	assert.deepStrictEqual(nodeOf('{sleep:2}'), variable('sleep', { n: 2, ms: 2000 }));
	assert.deepStrictEqual(compile('{password}'), ok([variable('password', { n: 20 })], true));
}

function randomArguments() {
	assert.deepStrictEqual(nodeOf('{random}'), variable('random', { min: 1, max: 100 }));
	assert.deepStrictEqual(nodeOf('{random:5-5}'), variable('random', { min: 5, max: 5 }));
	assert.deepStrictEqual(
		nodeOf('{random:0-999999999}'),
		variable('random', { min: 0, max: 999999999 })
	);
	refusesParse('{random:0-1000000000}', 'bad_argument', 1);
	refusesParse('{random:5-4}', 'bad_argument', 1);
	for (const bad of ['7', 'a-9', '1-2x', 'x1-2', '-1-2', '1--2'])
		refusesParse(`{random:${bad}}`, 'bad_argument', 1, 'random');
	assert.deepStrictEqual(nodeOf('{counter:ab_1}'), variable('counter', { nameArg: 'ab_1' }));
}

function namesAndLocals() {
	const longest = 'n'.repeat(32);
	assert.strictEqual(nodeOf(`{counter:${longest}}`).nameArg, longest);
	refusesParse(`{counter:${longest}n}`, 'bad_argument', 1);
	refusesParse('{counter:a-b}', 'bad_argument', 1);
	refusesParse('{get:a b}', 'bad_argument', 1);
	assert.deepStrictEqual(nodeOf('{set:a=b=c}'), variable('set', { nameArg: 'a', text: 'b=c' }));
	assert.deepStrictEqual(nodeOf('{set:a=}'), variable('set', { nameArg: 'a', text: '' }));
	assert.strictEqual(nodeOf('{set:a=x\\ny}').text, 'x\ny');
	refusesParse('{set:a}', 'bad_argument', 1, 'set');
	refusesParse('{set:a\\=b}', 'bad_argument', 1, 'set');
	refusesParse('{set:=b}', 'bad_argument', 1);

	const max = page.registry.limits.locals_max;
	assert.strictEqual(max, 16);
	const sets = (count) => Array.from({ length: count }, (_, at) => `{set:v${at}=1}`).join('');
	parses(sets(max));
	parses(sets(max) + '{set:v0=2}{user|store:v1}');
	refusesParse(sets(max + 1), 'too_many_locals', 1);
	refusesParse(sets(max) + '{user|store:other}', 'too_many_locals', 1);
}

function escapes() {
	// Every protected character, a backslash, a new line and a tab.
	assert.strictEqual(nodeOf('{type:\\{\\}\\|\\,\\:\\=\\~}').text, '{}|,:=~');
	assert.strictEqual(nodeOf('{type:a\\\\b\\nc\\td\\qe}').text, 'a\\b\nc\td\\qe');
	assert.strictEqual(nodeOf('{type:\\\\n}').text, '\\n');
	assert.strictEqual(nodeOf('{type:\\\\t}').text, '\\t');
	assert.strictEqual(nodeOf('{type:\\{x}').text, '{x');
	assert.strictEqual(nodeOf('{type:\\nx}').text, '\nx');
	assert.strictEqual(nodeOf('{type:\\tx}').text, '\tx');
	assert.strictEqual(nodeOf('{type:\\\\x}').text, '\\x');
	assert.strictEqual(nodeOf('{type:a\\\\}').text, 'a\\');
	assert.strictEqual(nodeOf('{type:a|upper}').text, 'a|upper');
	const filters = parses('{user|replace:\\,x,y\\|z}').nodes[0].filters;
	assert.deepStrictEqual(filters, [{ name: 'replace', sink: false, first: ',x', second: 'y|z' }]);
	// The escaped character is skipped whole: the separator right after it counts.
	assert.strictEqual(parses('{user|replace:a\\|,b}').nodes[0].filters[0].second, 'b');
}

function piAndPaths() {
	assert.deepStrictEqual(nodeOf('{pi:iban}'), variable('pi', { field: 'iban' }));
	refusesParse('{pi:nope}', 'bad_argument', 1, 'pi');
	assert.deepStrictEqual(nodeOf('{file:a/b.txt}'), variable('file', { path: 'a/b.txt' }));
	for (const good of ['a..b', '...', '.hidden', 'a~', 'a/~b', 'with space', 'é', '\x80'])
		assert.strictEqual(nodeOf(`{file:${good}}`).path, good, good);
	assert.strictEqual(nodeOf('{file:a\\,b}').path, 'a,b');
	for (const bad of ['/a', '~/a', 'a\\b', 'c:a', 'a\x00', 'a\x1f', 'a\x7f', 'a\n'])
		refusesParse(`{file:${bad}}`, 'bad_argument', 1);
	for (const bad of ['.', '..', 'a/.', 'a/..', '../a', 'a//b', 'a/'])
		refusesParse(`{file:${bad}}`, 'bad_argument', 1);
	const max = page.registry.limits.relative_path_max_chars;
	assert.strictEqual(max, 120);
	parses(`{file:${'😀'.repeat(max)}}`);
	refusesParse(`{file:${'a'.repeat(max + 1)}}`, 'bad_argument', 1);
}

function addressesAndWorkflows() {
	assert.deepStrictEqual(
		nodeOf('{open:http://a.io/x|y}'),
		variable('open', { url: 'http://a.io/x|y' })
	);
	assert.strictEqual(nodeOf('{open:https\\://a.io/\\,}').url, 'https://a.io/,');
	for (const bad of [
		'ftp://a',
		'https://',
		'http:/a',
		'http://a b',
		' http://a',
		'xhttp://a',
		'a.io'
	])
		refusesParse(`{open:${bad}}`, 'bad_argument', 1);
	assert.deepStrictEqual(nodeOf('{workflow:a-B_9}'), variable('workflow', { workflow: 'a-B_9' }));
	const max = page.registry.limits.workflow_id_max_chars;
	assert.strictEqual(max, 64);
	parses(`{workflow:${'w'.repeat(max)}}`);
	refusesParse(`{workflow:${'w'.repeat(max + 1)}}`, 'bad_argument', 1, 'workflow');
	refusesParse('{workflow:a b}', 'bad_argument', 1, 'workflow');
}

function choicesAndCategories() {
	assert.deepStrictEqual(
		nodeOf('{choose:a\\|b|c\\nd|}'),
		variable('choose', { options: ['a|b', 'c\nd', ''] })
	);
	assert.deepStrictEqual(
		nodeOf('{random_choice:a\\,b,c}'),
		variable('random_choice', { options: ['a,b', 'c'] })
	);
	const drawn = (name, category, pos = 1) => variable(name, { category }, pos);
	for (const [template, name, category] of [
		['{palette:# my list }', 'palette', 'my list'],
		['{palette:##a}', 'palette', '#a'],
		['{random:#cat}', 'random', 'cat']
	]) {
		assert.deepStrictEqual(
			compile(template),
			ok([drawn(name, category)], false, { from: name, category }),
			template
		);
	}
	for (const bad of ['list', '#', '#   ', '#a\tb', '#a\x7f', '#a\x01b'])
		refusesParse(`{palette:${bad}}`, 'bad_argument', 1, 'palette');
	const max = page.registry.limits.category_max_chars;
	assert.strictEqual(max, 80);
	parses(`{palette:#${'é'.repeat(max)}}`);
	refusesParse(`{palette:#${'é'.repeat(max + 1)}}`, 'bad_argument', 1, 'palette');
	// A draw is the whole output.
	refusesParse('a{palette:#c}', 'not_whole_output', 2, 'palette');
	refusesParse('{palette:#c}a', 'not_whole_output', 1, 'palette');
	refusesParse('{palette:#c|upper}', 'not_whole_output', 1, 'palette');
	refusesParse('{palette:#a}{palette:#b}', 'not_whole_output', 1, 'palette');
	refusesParse('{repeat:2}{palette:#a}{/repeat}', 'not_whole_output', 11, 'palette');
}

function hostData() {
	assert.ok(host(new Set([1])) instanceof Set);
}

moduleShape();
textAndBraces();
templateLength();
operatingSystems();
presenceOfArguments();
integerArguments();
randomArguments();
namesAndLocals();
escapes();
piAndPaths();
addressesAndWorkflows();
choicesAndCategories();
hostData();
console.log('template engine parsing: ok');
