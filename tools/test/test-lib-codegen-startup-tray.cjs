// tools/test/test-lib-codegen-startup-tray.cjs

/**
 * ==============================================================================
 * MODULE: Startup Tray Projection Test
 * DESCRIPTION:
 * Renders the recovery tray from a planted menu in 21 planted languages, and refuses
 * each planted row, policy or language it cannot carry whole.
 *
 * ROOT CAUSE ENCODED:
 * This tray is what a user has left when the configuration does not load. A row that
 * needs that configuration, or one without its words, leaves no way to quit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const tray = require('../lib/menu/codegen-startup-tray.cjs');

const REFUSED = { message: 'Canonical startup projection refused.' };
const command = (id, extra) => ({ type: 'command', id, i18n: `k.${id}`, ...extra });
const menu = () => ({
	system: [
		command('reload', { platforms: ['ahk', 'hs'] }),
		command('quit', { platforms: ['hs'], command: 'other' }),
		command('quit', { command: 'quit' }),
		command('pause', { command: 'suspend', platforms: ['ahk'], unavailable: 'hide' })
	],
	head: [{ type: 'label', id: 'title', i18n: 'k.title' }]
});
const policy = () => ({
	commands: {
		rows: [
			{ section: 'system', id: 'pause' },
			{ section: 'system', id: 'reload' },
			{ section: 'system', id: 'quit' }
		]
	},
	inert: { rows: [{ section: 'head', id: 'title' }] },
	captions: { fallback_locale: 'en' }
});
const [placeholder, product] = Object.entries(products.textPlaceholders())[0];
const codes = [...'abcdefghijklmnopqrst'.split('').map((letter) => `z${letter}`), 'en'];
const locales = () =>
	Object.fromEntries(
		codes.map((code) => [
			code,
			{
				'k.pause': `Pause "${code}"`,
				'k.reload': 'Re`load',
				'k.quit': `Quit {@${placeholder}}`,
				'k.title': 'Quit'
			}
		])
	);

const text = tray.render(menu(), policy(), locales());
assert.equal(text[0], '\ufeff');
const lines = text.slice(1).split('\n');
assert.equal(lines.at(-1), '');
assert.ok(lines.includes('#Requires AutoHotkey v2.0'));
assert.ok(fs.statSync(path.join(REPO_ROOT, tray.SOURCE)).isFile());
assert.ok(fs.statSync(path.join(REPO_ROOT, tray.OUTPUT)).isFile());
const committed = fs.readFileSync(path.join(REPO_ROOT, tray.OUTPUT), 'utf8').slice(1).split('\n');
assert.deepEqual(
	lines.slice(0, 3),
	committed.slice(0, 3),
	'the header names the file and says it is generated'
);
const start = lines.indexOf('SharedStartupTrayProjection(Locale) {');
assert.ok(lines.slice(0, start).every((line) => line === '' || /^[;#]/.test(line)));
assert.deepEqual(lines.slice(start + 1, start + 5), [
	'\tif Type(Locale) != "String"',
	'\t\tthrow TypeError("Startup locale must be a string")',
	'\tswitch Locale {',
	'\t\tcase "en":'
]);
assert.deepEqual(
	lines.filter((line) => line.startsWith('\t\tcase ')),
	[...codes].sort().map((code) => `\t\tcase "${code}":`)
);
assert.deepEqual(lines.slice(-5), [
	'\t\tdefault:',
	'\t\t\treturn SharedStartupTrayProjection("en")',
	'\t}',
	'}',
	''
]);
const row = (type, id, name, label, section) =>
	`Map("type", "${type}", "id", "${id}", "command", "${name}", "label", "${label}", "section", "${section}", "source_id", "${id}")`;
const returned = lines[start + 5];
const hash = /"source_sha256", "([0-9a-f]{64})"/.exec(returned)[1];
assert.equal(
	returned,
	`\t\t\treturn Map("authority", "compiled-startup", "source_sha256", "${hash}", "locale", "en", "commands", [` +
		[
			row('command', 'pause', 'suspend', 'Pause `"en`"', 'system'),
			row('command', 'reload', 'reload', 'Re``load', 'system'),
			row('command', 'quit', 'quit', `Quit ${product}`, 'system')
		].join(', ') +
		`], "inert", [${row('label', 'title', '', 'Quit', 'head')}])`
);
const resolved = {
	commands: tray.resolveRows(menu(), policy().commands, 'command'),
	inert: tray.resolveRows(menu(), policy().inert, 'label')
};
assert.deepEqual(resolved.inert, [
	{ type: 'label', id: 'title', command: '', key: 'k.title', section: 'head', sourceId: 'title' }
]);
const data = {};
for (const code of [...codes].sort()) {
	data[code] = {};
	for (const name of ['commands', 'inert'])
		data[code][name] = resolved[name].map((entry) => ({
			...entry,
			label: products.fillText(locales()[code][entry.key])
		}));
}
const authority = JSON.stringify({ policy: policy(), ...resolved, data });
assert.equal(hash, createHash('sha256').update(authority).digest('hex'), 'the hash covers it all');
assert.equal(text.split(hash).length - 1, 21);

/** Renders after one change to the menu, the policy and the languages. */
const after = (change) => () => {
	const input = { menu: menu(), policy: policy(), locales: locales() };
	change(input);
	return tray.render(input.menu, input.policy, input.locales);
};
assert.doesNotThrow(after(() => {}));
for (const [name, change] of Object.entries({
	'no policy': (p) => (p.policy = null),
	'a list as policy': (p) => (p.policy = []),
	'a word as policy': (p) => (p.policy = 'x'),
	'a policy of a class': (p) => (p.policy = Object.assign(new Map(), p.policy)),
	'a field too many': (p) => (p.policy.extra = 1),
	'a caption too many': (p) => (p.policy.captions.extra = 1),
	'no fallback': (p) => (p.policy.captions.fallback_locale = ''),
	'an unknown fallback': (p) => (p.policy.captions.fallback_locale = 'fr'),
	'no rows': (p) => (p.policy.commands.rows = []),
	'rows that are no list': (p) => (p.policy.commands.rows = {}),
	'a list too many': (p) => (p.policy.commands.more = []),
	'a reference with a field too many': (p) => (p.policy.commands.rows[0].x = 1),
	'an unknown section': (p) => (p.policy.commands.rows[0].section = 'none'),
	'an empty section name': (p) => (p.policy.commands.rows[0].section = ''),
	'an unknown row': (p) => (p.policy.commands.rows[0].id = 'none'),
	'a row named twice': (p) => (p.policy.commands.rows[1] = p.policy.commands.rows[0]),
	'a row twice in its section': (p) => p.menu.system.push(command('reload')),
	'a row of another system': (p) => (p.menu.system[0].platforms = ['hs']),
	'a missing command': (p) => p.policy.commands.rows.pop(),
	'an unsupported command': (p) => (p.menu.system[3].command = 'open'),
	'one command twice': (p) => (p.menu.system[3].command = 'quit'),
	'a label as command': (p) => (p.menu.system[0].type = 'label'),
	'a command as label': (p) => (p.menu.head[0].type = 'command'),
	'a row with children': (p) => (p.menu.system[0].rows = []),
	'a row without a key': (p) => delete p.menu.system[0].i18n,
	'two inert rows': (p) => {
		p.menu.head.push({ type: 'label', id: 'more', i18n: 'k.title' });
		p.policy.inert.rows.push({ section: 'head', id: 'more' });
	},
	'a language missing': (p) => delete p.locales.za,
	'a language too many': (p) => (p.locales.zz = p.locales.za),
	'a language with a region': (p) => {
		p.locales['z-a'] = p.locales.za;
		delete p.locales.za;
	},
	'a language of three letters': (p) => {
		p.locales.zab = p.locales.za;
		delete p.locales.za;
	},
	'a language after a sign': (p) => {
		p.locales['-za'] = p.locales.za;
		delete p.locales.za;
	},
	'a language in capitals': (p) => {
		p.locales.ZA = p.locales.za;
		delete p.locales.za;
	},
	'no policy': (p) => (p.policy = null),
	'no captions': (p) => (p.policy.captions = null),
	'an empty language': (p) => (p.locales.zb = null),
	'a list as language': (p) => (p.locales.zb = Object.assign([], p.locales.zb)),
	'a caption missing': (p) => delete p.locales.zb['k.quit'],
	'an empty caption': (p) => (p.locales.zb['k.quit'] = ''),
	'a caption on two lines': (p) => (p.locales.zb['k.quit'] = 'a\nb'),
	'half a character': (p) => (p.locales.zb['k.quit'] = '\ud800'),
	'one caption for two commands': (p) => (p.locales.zb['k.quit'] = p.locales.zb['k.reload'])
}))
	assert.throws(after(change), REFUSED, name);
assert.doesNotThrow(
	after((p) => (p.locales.zb['k.title'] = p.locales.zb['k.quit'])),
	'the title may read as a command'
);
assert.doesNotThrow(after((p) => (p.policy = Object.assign(Object.create(null), p.policy))));
assert.throws(
	() =>
		tray.resolveRows(
			{ a: [{ ...command('x'), unavailable: 'grey' }] },
			{ rows: [{ section: 'a', id: 'x' }] },
			'command'
		),
	REFUSED,
	'a recovery row is never greyed'
);
assert.throws(
	() => tray.resolveRows({ a: [null] }, { rows: [{ section: 'a', id: 'x' }] }, 'command'),
	REFUSED
);

assert.throws(
	() =>
		tray.resolveRows(
			{ a: [{ type: 'label', id: 'x', i18n: 'k', command: 'quit' }] },
			{ rows: [{ section: 'a', id: 'x' }] },
			'label'
		),
	REFUSED,
	'a title runs nothing'
);

// The English caption of a counted row elsewhere in the menu still needs its slot.
const counted = (caption) =>
	after((p) => {
		p.menu.other = [{ type: 'label', id: 'count', i18n: 'k.count', caption_getter: 'count' }];
		p.locales.en['k.count'] = caption;
	});
assert.doesNotThrow(counted('Rows: %s'));
assert.throws(counted('Rows'));

for (const reference of [
	{ section: ['a'], id: 'x' },
	{ section: 'a', id: '' },
	{ section: 'a', id: 5 }
])
	assert.throws(
		() =>
			tray.resolveRows(
				{ a: ['x', '', 5].map((id) => command(id, { i18n: 'k', command: 'quit' })) },
				{ rows: [reference] },
				'command'
			),
		REFUSED,
		`${JSON.stringify(reference)} is no name`
	);
assert.throws(
	() =>
		tray.resolveRows(
			{ a: [command('x', { i18n: '' })] },
			{ rows: [{ section: 'a', id: 'x' }] },
			'command'
		),
	REFUSED,
	'a row has a caption'
);
assert.throws(
	after((p) => (p.menu.other = [{ type: 'dynamic', id: 'old', i18n: 'k.quit' }])),
	/rows are retired/,
	'the whole menu is checked, not only the rows of the tray'
);

const twice = { section: 'head', id: 'title' };
assert.throws(() => tray.resolveRows(menu(), { rows: [twice, twice] }, 'label'), REFUSED);

const rows = (...commands) => commands.map((name) => ({ command: name }));
assert.doesNotThrow(() => tray.validateCommandCapabilities(rows('quit', 'suspend', 'reload')));
for (const wrong of [
	undefined,
	[],
	rows('quit', 'suspend'),
	rows('quit', 'suspend', 'open'),
	rows('quit', 'suspend', 'suspend'),
	rows('quit', 'suspend', 'reload', 'quit')
])
	assert.throws(() => tray.validateCommandCapabilities(wrong), REFUSED);
console.log(
	'[OK] startup tray projection: three commands, one title, in every language or not at all.'
);
