// tools/test/test-mutation-template-engine-render.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine, Operations and Limits of a Render
 * DESCRIPTION:
 * The operation list a render answers for each key, flow and action, the cursor,
 * the blocks and conditions, the chord spelled per system, and every limit of a
 * render on both sides of its bound.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const {
	page,
	engine,
	engineWith,
	env,
	host,
	render,
	renders,
	types,
	refusesRender
} = require('./lib/mutation-template-engine-harness.cjs');

const key = (name) => ({ key: name });
const ENTER = { key: 'enter', line_break: true };

function operations() {
	renders('', []);
	renders('{type:}', []);
	renders('a{type:b}{space}c{enter}d', [{ text: 'ab c' }, ENTER, { text: 'd' }]);
	renders('{tab}{paste:x\\ny}{notify:n}{beep}', [
		key('tab'),
		{ paste: 'x\ny' },
		{ notify: 'n' },
		{ beep: true }
	]);
	renders('{paste:}', [{ paste: '' }]);
	renders('{open:https://a.io}{workflow:w1}', [{ open: 'https://a.io' }, { workflow: 'w1' }]);
	renders('{wait:5}{sleep:2}', [{ wait: 5 }, { wait: 2000 }]);
	renders('a{set:v=1}b', [{ text: 'ab' }]);
	renders('{key:ctrl+a*3}', [key('ctrl+a'), key('ctrl+a'), key('ctrl+a')]);
	refusesRender('{click}', 'provider_unavailable', 'click');
	refusesRender('{ask:x}', 'provider_unavailable', 'ask');
}

function chordsPerSystem() {
	const chord = (keys, os, expected) => renders(`{key:${keys}}`, [key(expected)], { os });
	chord('mod+a', 'windows', 'ctrl+a');
	chord('mod+a', 'linux', 'ctrl+a');
	chord('mod+a', 'macos', 'cmd+a');
	chord('cmd+a', 'windows', 'super+a');
	chord('cmd+a', 'linux', 'super+a');
	chord('cmd+a', 'macos', 'cmd+a');
	chord('win+a', 'windows', 'super+a');
	chord('super+a', 'macos', 'cmd+a');
	chord('ctrl+mod+a', 'linux', 'ctrl+a');
	chord('super+shift+alt+ctrl+f1', 'windows', 'ctrl+alt+shift+super+f1');
	chord('super+shift+option+control+f1', 'macos', 'ctrl+alt+shift+cmd+f1');
}

function actionsOnValues() {
	const clip = (value) => ({ values: { 'clipboard:': value } });
	renders('a{clipboard|paste}b', [{ text: 'a' }, { paste: 'x' }, { text: 'b' }], clip('x'));
	renders('{clipboard|trim|default:|paste}', [], clip(' '));
	// The default of an emptied value is what gets pasted.
	renders('{clipboard|trim|default:d|paste}', [{ paste: 'd' }], clip(' '));
}

function addressesOpened() {
	const clip = (value) => ({ values: { 'clipboard:': value } });
	renders('{clipboard|open}', [{ open: 'http://a.io/x' }], clip('http://a.io/x'));
	renders('{clipboard|open}', [{ open: 'https://a' }], clip('https://a'));
	for (const bad of ['ftp://a', 'https://', 'a.io', 'see http://a', 'http://a b'])
		refusesRender('{clipboard|open}', 'bad_url', 'clipboard', clip(bad));
	refusesRender('{clipboard|trim|default:|open}', 'bad_url', 'clipboard', clip(' '));
}

function blocksAndConditions() {
	types('{repeat:3}ab{/repeat}', 'ababab');
	types('{repeat:2}<{repeat:2}-{/repeat}>{/repeat}', '<--><-->');
	const when = (test, value, holds) =>
		types(`{if:clipboard${test}}y{else}n{/if}`, holds ? 'y' : 'n', {
			values: { 'clipboard:': value }
		});
	when('', 'a', true);
	when('', '', false);
	when('=a', 'a', true);
	when('=a', 'ab', false);
	when('=', '', true);
	when('!=a', 'a', false);
	when('!=a', 'b', true);
	when('~b', 'abc', true);
	when('~z', 'abc', false);
	when('~', '', true);
	when('|upper=A', 'a', true);
	when('|trim', ' ', false);
	types('{if:clipboard}y{/if}z', 'z', { values: { 'clipboard:': '' } });
}

function cursor() {
	renders('{cursor}', [{ cursor: true, after: '' }]);
	renders('ab{cursor}cd{type:e}', [{ text: 'abcde' }, { cursor: true, after: 'cde' }]);
	renders('{if:user}{cursor}{else}x{/if}z', [{ text: 'z' }, { cursor: true, after: 'z' }], {
		values: { 'user:': 'a' }
	});
}

function environmentChecks() {
	const compiled = engine.compile('a');
	const message = /template env needs os and provider/;
	assert.throws(() => engine.render(compiled), message);
	assert.throws(() => engine.render(compiled, { provider: () => '' }), message);
	assert.throws(() => engine.render(compiled, { os: 'linux' }), message);
	assert.deepStrictEqual(host(engine.render(compiled, { os: 'linux', provider: () => '' })), {
		ok: true,
		ops: [{ text: 'a' }],
		commits: []
	});
	// A failure of the host is not turned into a refusal.
	const failing = env({
		provider: () => {
			throw new Error('disk gone');
		}
	});
	assert.throws(() => engine.render(engine.compile('{user}'), failing), /disk gone/);
}

function operationLimit() {
	const two = engineWith({ limits: { max_operations: 2 } });
	renders('{enter}{enter}', [ENTER, ENTER], {}, two);
	renders('a{enter}', [{ text: 'a' }, ENTER], {}, two);
	renders('{enter}a', [ENTER, { text: 'a' }], {}, two);
	for (const template of ['{enter}{enter}{enter}', '{enter}{enter}a', 'a{enter}b{enter}'])
		refusesRender(template, 'too_many_operations', undefined, {}, two);
	refusesRender('{enter}{enter}{cursor}', 'too_many_operations', undefined, {}, two);
	refusesRender('a{enter}b{cursor}', 'too_many_operations', undefined, {}, two);
	const max = page.registry.limits.max_operations;
	assert.strictEqual(max, 200);
	const full = '{repeat:50}{key:a*4}{/repeat}';
	assert.strictEqual(render(full).ops.length, max);
	refusesRender(`${full}{tab}`, 'too_many_operations', undefined);
}

function outputLimit() {
	const four = engineWith({ limits: { output_max_chars: 4 } });
	types('ab{type:cd}', 'abcd', {}, four);
	types('😀😀😀😀', '😀😀😀😀', {}, four);
	refusesRender('ab{type:cde}', 'output_too_long', undefined, {}, four);
	refusesRender('{repeat:5}a{/repeat}', 'output_too_long', undefined, {}, four);
	assert.strictEqual(page.registry.limits.output_max_chars, 20000);
}

function waitLimit() {
	assert.strictEqual(page.registry.limits.max_wait_total_ms, 10000);
	renders('{wait:4000}{wait:6000}', [{ wait: 4000 }, { wait: 6000 }]);
	refusesRender('{wait:4000}{wait:6001}', 'wait_too_long', undefined);
	refusesRender('{sleep:10}{wait:1}', 'wait_too_long', undefined);
}

operations();
chordsPerSystem();
actionsOnValues();
addressesOpened();
blocksAndConditions();
cursor();
environmentChecks();
operationLimit();
outputLimit();
waitLimit();
console.log('template engine render operations: ok');
