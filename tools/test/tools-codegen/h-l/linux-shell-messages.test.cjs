// tools/test/tools-codegen/h-l/linux-shell-messages.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Shell Message Catalogue Codegen Behaviour
 * DESCRIPTION:
 * bash reads these catalogues line by line. Each test runs the generator in a
 * throwaway tree on fixture locales and checks the files, or that a bad
 * translation stops it before anything is written.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { sandbox } = require('../helpers/script-tree-lua.cjs');
const products = require('../../../lib/product/products.cjs');

const SCRIPT = 'app/codegen-linux-shell-messages.cjs';
const I18N = `${repoPath('{i18n}')}/data`;
const OUT = `${repoPath('{ergoptia.linux}')}/_generated/shell_messages`;

const EN = {
	'linux_shell.z_last': 'Bye {2} then {1} and {1}',
	'linux_shell.a.first': 'Hello = {@app} #1',
	'second_launch.clone': 'Already running',
	'menu.other': 'not a shell message\nat all'
};
const FR = {
	'menu.other': 'autre',
	'second_launch.clone': 'Déjà lancé',
	'linux_shell.a.first': 'Salut = {@app} #1',
	'linux_shell.z_last': '{1} puis {2}, salut'
};

function run(t, locales, order = Object.keys(locales)) {
	const files = { [`${I18N}/locale_order.json`]: JSON.stringify({ order }) };
	for (const [code, value] of Object.entries(locales))
		files[`${I18N}/locales/${code}.json`] = JSON.stringify(value);
	const box = sandbox(t, [SCRIPT], files);
	return { box, result: box.run(SCRIPT) };
}

test('each locale becomes a sorted name=value file with product names filled', (t) => {
	const { box, result } = run(t, { en: EN, fr: FR });
	assert.equal(result.status, 0, result.stderr);
	assert.equal(result.stdout.trim(), '[OK] 2 Linux shell message catalogue(s) written.');
	const app = products.textPlaceholders().app;
	const header = (code) =>
		`# linux/_generated/shell_messages/${code}.msg\n` +
		`# AUTO-GENERATED from _shared/core/i18n/data/locales/${code}.json (linux_shell.* keys).\n` +
		'# DO NOT EDIT BY HAND: run `npm run codegen:linux-shell-messages` to refresh.\n';
	assert.equal(
		box.read(`${OUT}/en.msg`),
		header('en') +
			`a.first=Hello = ${app} #1\nlaunch.clone_running=Already running\nz_last=Bye {2} then {1} and {1}\n`
	);
	assert.equal(
		box.read(`${OUT}/fr.msg`),
		header('fr') +
			`a.first=Salut = ${app} #1\nlaunch.clone_running=Déjà lancé\nz_last={1} puis {2}, salut\n`
	);
});

test('only the locales of the order are written', (t) => {
	const { box, result } = run(t, { en: EN, fr: FR }, ['fr']);
	assert.equal(result.status, 0, result.stderr);
	assert.equal(box.exists(`${OUT}/fr.msg`), true);
	assert.equal(box.exists(`${OUT}/en.msg`), false);
});

test('a bad sentence or translation stops before any file is written', (t) => {
	const fr = (over) => ({ en: EN, fr: { ...FR, ...over } });
	const line = /fr\.json linux_shell\.a\.first: a shell message is one non-empty line/;
	const slots = /fr\.json linux_shell\.z_last: placeholders differ from en\.json/;
	const table = [
		[fr({ 'linux_shell.a.first': '' }), line],
		[fr({ 'linux_shell.a.first': 'a\nb' }), line],
		[fr({ 'linux_shell.a.first': 'a\rb' }), line],
		[fr({ 'linux_shell.a.first': 4 }), line],
		[fr({ 'linux_shell.z_last': '{1} seul' }), slots],
		[fr({ 'linux_shell.z_last': '{1} {2} {3}' }), slots],
		[fr({ 'linux_shell.z_last': '{1} {1}' }), slots],
		[
			{ en: EN, fr: { 'menu.other': 'x', 'second_launch.clone': 'y' } },
			/fr\.json lacks linux_shell\.z_last, linux_shell\.a\.first/
		],
		[{ en: { 'menu.other': 'x' }, fr: FR }, /en\.json has no linux_shell\. message/],
		[
			{ en: { ...EN, 'linux_shell.a.first': 'two\nlines' }, fr: FR },
			/en\.json linux_shell\.a\.first/
		]
	];
	for (const [locales, reason] of table) {
		const { box, result } = run(t, locales);
		assert.notEqual(result.status, 0, String(reason));
		assert.match(result.stderr, reason);
		assert.equal(box.exists(OUT), false);
	}
});
