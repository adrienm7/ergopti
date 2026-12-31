// tools/test/shipped_shell/install_gnome.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install On GNOME
 * DESCRIPTION:
 * GNOME shows no tray icon by itself: install.sh brings the extension that does,
 * turns it on now or for the next login beside those of the user, and never says it
 * did when the next login would show no icon.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { TRAY, already, plantMachine } = require('./lib/dependency_world.cjs');
const { text, title } = require('./lib/install_world.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');

linuxOnly('Linux Install On GNOME');

const cases = openCases('linux install on gnome');
const { check, finish } = cases;

const EXTENSION = 'appindicatorsupport@rgcjonas.gmail.com';
const SETTING = ['org.gnome.shell', 'enabled-extensions'];
const PAGE = 'https://extensions.gnome.org/extension/615/appindicator-support/';
/** A GNOME session with the answers of its two tools. */
const session = (name, { desktop = 'ubuntu:GNOME', arrange = () => {}, env = {} }, look) =>
	check(name, () => {
		const at = plantMachine(cases, 'apt', []);
		at.packages({ 'gnome-shell-extension-appindicator': 'other' });
		at.stub('gnome-extensions', '[ "$1" != enable ] || exit 1');
		at.data = path.join(at.base, 'share');
		arrange(at);
		const run = at.settle([], {
			XDG_CURRENT_DESKTOP: desktop ?? undefined,
			XDG_DATA_DIRS: `/nowhere::${at.data}`,
			...env
		});
		assert.ok(run.settled, run.said);
		const page = run.page.split(`${title('install.section_tray')}\n`)[1].split(already(TRAY))[0];
		look(at, page.trimEnd(), run.said);
	});
const plantExtension = (folder) =>
	cases.plant(path.join(folder, 'gnome-shell', 'extensions', EXTENSION, 'metadata.json'));
const trying = `  →  ${text('install.gnome_extension_missing', 'gnome-shell-extension-appindicator')}\nnoise of the manager`;
const tick = (name) => `  ✔  ${text(`install.${name}`)}`;
const warning = (name, ...values) => `  ⚠  ${text(`install.${name}`, ...values)}\n`;

/** GNOME shows a tray icon only through an extension. */
function extensions() {
	for (const desktop of [null, 'KDE'])
		session(`a ${desktop} session needs no extension`, { desktop }, (at, page, said) => {
			assert.deepEqual([page, said, at.calls('gnome-extensions')], ['', '', []]);
		});
	session('a session of another spelling is GNOME too', { desktop: 'gnome-classic' }, (at) =>
		assert.notDeepEqual(at.calls('gnome-extensions'), [])
	);
	session(
		'without the tool of the extensions the user is told',
		{ arrange: (at) => fs.rmSync(path.join(at.tools, 'gnome-extensions')) },
		(at, page, said) =>
			assert.deepEqual([page, said, at.asked()], ['', warning('gnome_without_extensions'), []])
	);
	session(
		'an extension already on needs nothing',
		{
			arrange: (at) =>
				at.stub(
					'gnome-extensions',
					'[ "$*" = "list --enabled" ] && echo ubuntu-AppIndicators@ubuntu.com'
				)
		},
		(at, page, said) => {
			assert.deepEqual([page, said, at.asked()], [tick('gnome_extension_active'), '', []]);
			assert.deepEqual(at.calls('gnome-extensions'), [['list', '--enabled']]);
		}
	);
	session(
		'an extension that is off is turned on, without a package',
		{
			arrange: (at) =>
				at.stub('gnome-extensions', `[ "$*" != list ] || echo ${EXTENSION}; echo noise >&2`)
		},
		(at, page, said) => {
			assert.deepEqual([page, said, at.asked()], [tick('gnome_extension_enabled'), '', []]);
			assert.deepEqual(at.calls('gnome-extensions').at(-1), ['enable', EXTENSION]);
		}
	);
	session(
		'an extension of another name is not the one',
		{ arrange: (at) => at.stub('gnome-extensions', `[ "$*" != list ] || echo x${EXTENSION}`) },
		(at) => assert.deepEqual(at.asked(), ['gnome-shell-extension-appindicator'])
	);
	session('an extension that did not come is told, with its page', {}, (at, page, said) => {
		assert.deepEqual([page, said], [trying, warning('gnome_extension_not_installed', PAGE)]);
	});
	session(
		'a package that fails is told the same way',
		{
			arrange: (at) =>
				fs.rmSync(path.join(at.base, 'packages', 'gnome-shell-extension-appindicator'))
		},
		(_at, _page, said) => assert.equal(said, warning('gnome_extension_not_installed', PAGE))
	);
}

function extensionFailures() {
	for (const [name, before, after] of [
		['an empty list', '@as []', `['${EXTENSION}']`],
		['another empty list', '[]', `['${EXTENSION}']`],
		['no list', '', `['${EXTENSION}']`],
		['the extensions of the user', "['a@b', 'c@d']", `['a@b', 'c@d', '${EXTENSION}']`],
		['the extension itself', `['a@b', '${EXTENSION}']`, `['a@b', '${EXTENSION}']`]
	])
		session(
			`an extension just installed is written after ${name} for the next login`,
			{
				arrange: (at) => {
					plantExtension(at.data);
					at.stub('gsettings', `[ "$1" != get ] || echo "${before}"; echo noise >&2`);
				}
			},
			(at, page, said) => {
				assert.deepEqual([page, said], [`${trying}\n${tick('gnome_extension_next_login')}`, '']);
				assert.deepEqual(at.calls('gsettings'), [
					['get', ...SETTING],
					['set', ...SETTING, after]
				]);
			}
		);
	for (const [name, env, where] of [
		['the folder of the user', {}, (at) => path.join(at.home, '.local', 'share')],
		['the folder the user chose', { XDG_DATA_HOME: '/own' }, (at) => path.join(at.base, 'own')]
	])
		session(
			`an extension in ${name} is found`,
			{
				env,
				arrange: (at) => {
					plantExtension(where(at));
					if (env.XDG_DATA_HOME) env.XDG_DATA_HOME = where(at);
					at.stub('gsettings', '[ "$1" = get ]');
				}
			},
			(_at, _page, said) => assert.equal(said, warning('gnome_extension_failed'))
		);
	session(
		'an unreadable list is begun again',
		{
			arrange: (at) => {
				plantExtension(at.data);
				at.stub('gsettings', '[ "$1" != get ]');
			}
		},
		(at) => assert.deepEqual(at.calls('gsettings').at(-1), ['set', ...SETTING, `['${EXTENSION}']`])
	);
	session(
		'without the tool of the settings the user is told',
		{ arrange: (at) => plantExtension(at.data) },
		(_at, page, said) => assert.deepEqual([page, said], [trying, warning('gnome_extension_failed')])
	);
	session(
		'an extension no manager can bring is not asked for',
		{ arrange: (at) => fs.rmSync(path.join(at.tools, 'apt-get')) },
		(at, page, said) => {
			assert.deepEqual([page, said], ['', warning('gnome_extension_not_installed', PAGE)]);
			assert.deepEqual(
				at.calls('sudo').filter(([program]) => program !== 'bash'),
				[]
			);
		}
	);
	for (const name of ['dnf', 'pacman'])
		check(`${name} brings the extension too`, () => {
			const at = plantMachine(cases, name, []);
			at.stub('gnome-extensions', '[ "$1" != enable ] || exit 1');
			assert.ok(at.settle([], { XDG_CURRENT_DESKTOP: 'GNOME' }).settled);
			assert.deepEqual(at.asked(), ['gnome-shell-extension-appindicator']);
		});
}

try {
	extensions();
	extensionFailures();
} finally {
	finish();
}
