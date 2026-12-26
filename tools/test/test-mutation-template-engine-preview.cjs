// tools/test/test-mutation-template-engine-preview.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine, Previews and Requirements
 * DESCRIPTION:
 * What the editor learns of a template before it runs: the values to read, each
 * once, whether it acts beyond typing, and the line a preview shows, which names
 * what it must not read or draw.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const { page, engine, host, env } = require('./lib/mutation-template-engine-harness.cjs');

const need = (name, argument = null) => ({ name, argument });
const requirements = (template) => host(engine.requirements(engine.compile(template)));
const previewNeeds = (template) => host(engine.previewRequirements(engine.compile(template)));
const reads = (template, providers, acts = false) =>
	assert.deepStrictEqual(requirements(template), { providers, acts }, template);

function providersNeeded() {
	reads('plain {date} {calc:1} {set:a=1}{get:a}{space}{type:x}{cursor}', []);
	for (const name of [
		'clipboard',
		'selection',
		'url',
		'title',
		'app',
		'user',
		'host',
		'locale',
		'lang',
		'battery'
	])
		reads(`{${name}}{${name}}`, [need(name)]);
	reads('{url}{domain}', [need('url')]);
	reads('{domain}', [need('url')]);
	reads('{clipboard_history:2}{clipboard_history:3}{clipboard_history:2}', [
		need('clipboard_history', '2'),
		need('clipboard_history', '3')
	]);
	reads('{pi:iban}{pi:bic}{pi:iban}', [need('pi', 'iban'), need('pi', 'bic')]);
	reads('{file:a}{file:b}', [need('file', 'a'), need('file', 'b')]);
}

function blocksVisited() {
	reads('{repeat:2}{user}{/repeat}', [need('user')]);
	reads('{if:user}{host}{else}{app}{/if}', [need('user'), need('host'), need('app')]);
	reads('{repeat:2}{enter}{/repeat}', [], true);
	reads('{if:user}{else}{enter}{/if}', [need('user')], true);
	reads('{if:user}{enter}{/if}', [need('user')], true);
}

function actions() {
	for (const action of [
		'{key:a}',
		'{enter}',
		'{tab}',
		'{paste:a}',
		'{open:http://a}',
		'{workflow:a}',
		'{notify:a}',
		'{beep}'
	])
		reads(action, [], true);
	reads('{user|paste}', [need('user')], true);
	reads('{user|upper|open}', [need('user')], true);
	reads('{user|upper}', [need('user')], false);
	reads('{wait:1}{sleep:1}{click}', [], false);
}

function previews() {
	const secret = '{selection}{url}{domain}{clipboard_history:2}{pi:iban}{file:a}';
	assert.deepStrictEqual(previewNeeds(secret), []);
	assert.deepStrictEqual(previewNeeds('{clipboard}{title}'), [need('clipboard'), need('title')]);
	assert.strictEqual(requirements(secret).providers.length, 5);

	const never = () => assert.fail('a preview reads nothing private');
	const environment = env({
		provider: never,
		random: never,
		secureRandom: never,
		uuid: never,
		counter: never
	});
	const show = (template) => host(engine.preview(engine.compile(template), environment));
	for (const [template, name] of [
		['{selection}', 'selection'],
		['{url}', 'url'],
		['{domain}', 'domain'],
		['{clipboard_history:2}', 'clipboard_history'],
		['{pi:iban}', 'pi'],
		['{file:a}', 'file'],
		['{uuid}', 'uuid'],
		['{password}', 'password'],
		['{random}', 'random'],
		['{counter:a}', 'counter'],
		['{choose:a|b}', 'choose']
	])
		assert.deepStrictEqual(show(template), { ok: true, text: `‹${name}›` }, template);
	assert.deepStrictEqual(show('a{uuid|upper}b'), { ok: true, text: 'a‹uuid›b' });
	assert.deepStrictEqual(show('a{type:x\\ny}{key:mod+a}'), { ok: true, text: 'ax↵y[ctrl+a]' });
	assert.deepStrictEqual(show('{calc:1/0}'), { ok: false, reason: 'calc_error', name: 'calc' });
}

providersNeeded();
blocksVisited();
actions();
previews();
console.log('template engine previews and requirements: ok');
