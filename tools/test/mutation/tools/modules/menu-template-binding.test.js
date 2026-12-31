// tools/test/mutation/tools/modules/menu-template-binding.test.js

/**
 * ==============================================================================
 * MODULE: Menu Template Port Reader Tests
 * DESCRIPTION:
 * The refusals of menu-template-binding.cjs ({tools.lib}/menu) on the shortest
 * callers it accepts: a callback lost, hidden or replaced before the call, and
 * code around the call that the reader cannot delimit.
 *
 * ROOT CAUSE ENCODED:
 * The reader proves that a command of the menu has a function behind it. A name
 * assigned again between its function and the call is another value.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import Template from '../../../../lib/menu/menu-template-binding.cjs';

const LUA = [
	'local function act() run() end',
	'ManifestMenu.template_rows("s", { go = act }, {})'
].join('\n');
const AHK = ['Act() {', '\tRun()', '}', 'Own() {', '\treturn %1', '}'].join('\n');
const CALL = 'MenuRenderer_TemplateRows("s", Map("go", Act), Map())';

const lua = (source) => Template.nativeTemplateBinding(source, '.lua', 's', 'go', 1);
const ahk = (source, others = []) =>
	Template.nativeTemplateBinding(source, '.ahk', 's', 'go', 1, [
		{ src: source },
		...others.map((src) => ({ src }))
	]);

test('a Lua callback assigned again before the call is refused', () => {
	assert.equal(lua(LUA), true);
	const between = (statement) => lua(LUA.replace('\n', `\n${statement}\n`));
	for (const statement of ['act = nil', 'act, other = nil, nil', 'local act', 'local other, act'])
		assert.equal(between(statement), false, statement);
	for (const statement of ['other = act', 'other.act = nil', 'local other', 'act()'])
		assert.equal(between(statement), true, statement);
});

test('a Lua function that cannot be delimited is no callback', () => {
	const inline = (value) => lua(`ManifestMenu.template_rows("s", { go = ${value} }, {})`);
	assert.equal(inline('function() run() end'), true);
	for (const value of ['function', 'function name', 'function( run() end', 'function() run()'])
		assert.equal(inline(value), false, value);
});

test('a Windows callback is the one function of its name', () => {
	const source = AHK.replace('%1', CALL);
	assert.equal(ahk(source), true);
	assert.equal(ahk(source, ['Other() {\n\tRun()\n}']), true);
	assert.equal(ahk(source, ['Act() {\n\tRun()\n}']), false, 'a second one in another file');
	assert.equal(ahk(source, ['Act() {\n\tRun()\n']), true, 'one that never ends is none');
	assert.equal(ahk(source.replace('return', 'Act := 0\n\treturn')), false, 'assigned again');
	assert.equal(ahk(source.replace('Own()', 'Own(Act)')), false, 'hidden by a parameter');
	const apart = (statement) => {
		const [declared, caller] = source.split('\nOwn() {');
		return Template.nativeTemplateBinding(
			`Own() {\n\t${statement}${caller}`,
			'.ahk',
			's',
			'go',
			1,
			[{ src: declared }]
		);
	};
	for (const statement of ['Act()', 'Other := Act', 'Other.Act := 0'])
		assert.equal(apart(statement), true, statement);
	assert.equal(apart('Act := 0'), false, 'assigned again beside the call only');
});

test('the innermost Windows function around the call decides', () => {
	const nested = (inner, outer) =>
		ahk(`Act() {\n\tRun()\n}\nOwn(${outer}) {\n\tInner(${inner}) {\n\t\treturn ${CALL}\n\t}\n}`);
	assert.equal(nested('', ''), true);
	assert.equal(nested('Act', ''), false);
	assert.equal(nested('', 'Act'), true);
});

test('a Windows block that never closes gives no owner', () => {
	const build = (source) =>
		Template.nativeBuildCommandBinding(source, 'Own', 's', 'go', 1, [{ src: source }], {
			s: [{ type: 'command', id: 'go' }]
		});
	const source =
		'Own() {\n\treturn MenuRenderer_Build("s", 1, 2, 3, 4, Map("go", (*) => Run()), Map())\n}';
	const renderer = 'MenuRenderer_Build(Rows*) {\n\treturn Rows\n}\n';
	assert.equal(build(renderer + source), true);
	assert.equal(build(renderer + source.replace(/\}$/, '')), false, 'the owner is open');
	assert.equal(build(`${renderer}Other(\n${source}`), true, 'an open call before it is none');
});
