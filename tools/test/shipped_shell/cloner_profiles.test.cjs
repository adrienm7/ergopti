// tools/test/shipped_shell/cloner_profiles.test.cjs

/**
 * ==============================================================================
 * MODULE: App Cloner Profiles
 * DESCRIPTION:
 * Which profile clone_app.sh gives to each family of applications, and that the
 * settings of the user are linked and never copied over.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { plantClone } = require('./lib/clone_world.cjs');

linuxOnly('App Cloner Profiles');

const cases = openCases('app cloner profiles');
const { check, plant, finish } = cases;
const plantCloner = (options) => plantClone(cases, options);
const unquoted = (text) => text.replace(/^'(.*)'$/, '$1');

/** Which profile each application understands. */
function families() {
	const FRAMEWORK = 'Contents/Frameworks';
	const family = (name, options, arrange, expected) =>
		check(`${name} is of the family ${expected}`, () => {
			const at = plantCloner(options);
			arrange(at);
			const run = at.clone();
			assert.equal(run.status, 0, run.stdout);
			assert.equal(at.assigned('APP_FAMILY'), expected);
			assert.ok(at.logged().includes(`APP_FAMILY=${expected}`));
		});
	const none = () => {};
	for (const name of ['Electron Framework', 'Chromium Embedded Framework', 'Chromium Framework'])
		family(
			`an application with the ${name}`,
			{},
			(at) =>
				fs.mkdirSync(path.join(at.source, FRAMEWORK, `${name}.framework`), { recursive: true }),
			'electron'
		);
	family(
		'an application with another framework',
		{},
		(at) => fs.mkdirSync(path.join(at.source, FRAMEWORK, 'Other.framework'), { recursive: true }),
		'native'
	);
	for (const executable of ['Slack', 'Discord', 'Notion', 'Spotify', 'Figma', 'Postman'])
		family(executable, { executable }, none, 'electron');
	for (const executable of [
		'Google Chrome',
		'Chromium',
		'Microsoft Edge',
		'Brave Browser',
		'Vivaldi',
		'Opera'
	])
		family(executable, { executable }, none, 'chromium');
	for (const executable of ['firefox', 'LibreWolf', 'Waterfox', 'Thunderbird'])
		family(executable, { executable }, none, 'firefox');
	for (const executable of ['Code', 'Code - Insiders'])
		family(executable, { executable }, none, 'vscode');
	const VARIANTS = [
		['code', 'Electron', 'Code', '.vscode'],
		['code-insiders', 'Electron', 'Code - Insiders', '.vscode-insiders'],
		['codium', 'Electron', 'VSCodium', '.vscode-oss'],
		[null, 'Code', 'Code', '.vscode'],
		[null, 'Code - Insiders', 'Code - Insiders', '.vscode-insiders']
	];
	for (const [cli, executable, settings, extensions] of VARIANTS)
		check(`the variant ${cli ?? executable} keeps the settings of ${settings}`, () => {
			const at = plantCloner({ executable });
			if (cli) plant(path.join(at.source, 'Contents/Resources/app/bin', cli));
			const own = path.join(at.home, 'Library/Application Support', settings, 'User');
			plant(path.join(own, 'settings.json'));
			assert.equal(at.clone().status, 0);
			assert.equal(at.assigned('APP_FAMILY'), 'vscode');
			assert.equal(fs.readlinkSync(path.join(at.profiles, 'My clone', 'User')), own);
			assert.equal(
				unquoted(at.assigned('SHARED_EXT_DIR')),
				path.join(at.home, extensions, 'extensions')
			);
			assert.ok(at.logged().includes('Symlinked User/ → main VSCode user data'));
		});
	check('without settings to share nothing is linked', () => {
		const at = plantCloner({ executable: 'Code' });
		assert.equal(at.clone().status, 0);
		assert.deepEqual(fs.readdirSync(path.join(at.profiles, 'My clone')), []);
	});
	check('settings the clone already has are its own', () => {
		const at = plantCloner({ executable: 'Code' });
		plant(path.join(at.home, 'Library/Application Support/Code/User/settings.json'));
		plant(path.join(at.profiles, 'My clone', 'User', 'mine'));
		assert.equal(at.clone().status, 0);
		assert.deepEqual(fs.readdirSync(path.join(at.profiles, 'My clone', 'User')), ['mine']);
	});
}

function foreignSettings() {
	check('another application shares no settings of VS Code', () => {
		const at = plantCloner();
		plant(path.join(at.home, 'Library/Application Support/Code/User/settings.json'));
		assert.equal(at.clone().status, 0);
		assert.deepEqual(fs.readdirSync(path.join(at.profiles, 'My clone')), []);
	});
}

try {
	families();
	foreignSettings();
} finally {
	finish();
}
