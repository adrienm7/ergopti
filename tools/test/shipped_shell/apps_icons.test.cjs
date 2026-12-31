// tools/test/shipped_shell/apps_icons.test.cjs

/**
 * ==============================================================================
 * MODULE: Icons Of The macOS Helper Applications
 * DESCRIPTION:
 * make_icon.sh of App Cloner and of the Encryptor: the icon of each application is
 * drawn from its own image at every size, and a drawing that fails keeps the icon
 * that was there.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { icon, plantApp } = require('./lib/apps_world.cjs');

linuxOnly('Icons Of The macOS Helper Applications');

const cases = openCases('icons of the macos helper applications');
const { check, plant, finish } = cases;
const DRAWN = icon('image of drawing');

for (const app of ['App Cloner', 'Encryptor']) {
	const plantIcon = () => {
		const at = plantApp(cases, app, ['make_icon.sh']);
		at.icon = path.join(at.resources, 'AppIcon.icns');
		return at;
	};
	check(`${app}: every size is drawn, and the desktop is told`, () => {
		const at = plantIcon();
		fs.utimesSync(at.bundle, 1, 1);
		const run = at.run('make_icon.sh');
		assert.deepEqual([run.status, run.stdout, run.stderr], [0, `Icône générée : ${at.icon}\n`, '']);
		assert.equal(fs.readFileSync(at.icon, 'utf8'), DRAWN);
		assert.deepEqual(at.calls('qlmanage')[0].slice(0, 3), ['-t', '-s', '1024']);
		assert.equal(at.calls('qlmanage')[0].at(-1), path.join(at.resources, 'AppIcon.svg'));
		assert.deepEqual(at.calls('iconutil')[0].slice(0, 2), ['-c', 'icns']);
		assert.ok(fs.statSync(at.bundle).mtimeMs > 1000, 'the bundle looks new');
		assert.deepEqual(fs.readdirSync(at.temporary), []);
		const cloner = app === 'App Cloner';
		assert.deepEqual(
			at.calls('lsregister'),
			cloner
				? [
						['-u', at.bundle],
						['-f', '-r', at.bundle]
					]
				: [['-f', at.bundle]]
		);
		assert.deepEqual(at.calls('killall'), cloner ? [['Dock'], ['Finder']] : []);
	});
	check(`${app}: a desktop that does not answer is no obstacle`, () => {
		const at = plantIcon();
		at.stub('lsregister', 'exit 1');
		at.stub('killall', 'echo none >&2; exit 1');
		const run = at.run('make_icon.sh');
		assert.deepEqual([run.status, run.stderr], [0, '']);
	});
	check(`${app}: a drawing tool that complains but draws is enough`, () => {
		const at = plantIcon();
		at.hook('qlmanage', 'trap "exit 1" EXIT');
		assert.equal(at.run('make_icon.sh').status, 0);
	});
	const kept = (name, arrange, said) =>
		check(`${app}: ${name}`, () => {
			const at = plantIcon();
			plant(at.icon, 'earlier\n');
			arrange(at);
			const run = at.run('make_icon.sh');
			assert.equal(run.status, 1);
			assert.equal(run.stderr, typeof said === 'function' ? said(at) : said);
			assert.equal(fs.readFileSync(at.icon, 'utf8'), 'earlier\n');
			assert.deepEqual([fs.readdirSync(at.temporary), at.calls('lsregister')], [[], []]);
		});
	kept(
		'without its drawing nothing is made',
		(at) => fs.rmSync(path.join(at.resources, 'AppIcon.svg')),
		(at) => `Erreur : ${path.join(at.resources, 'AppIcon.svg')} introuvable.\n`
	);
	kept(
		'a tool that draws nothing is told',
		(at) => at.stub('qlmanage', 'exit 0'),
		"Erreur : qlmanage n'a produit aucun PNG.\n"
	);
	for (let size = 1; size <= 9; size++)
		kept(`size ${size} that fails stops`, (at) => at.hook('sips', 'exit 1', size), '');
	kept('an image that cannot be copied stops', (at) => at.stub('cp', 'exit 1'), '');
	kept('an icon that cannot be made stops', (at) => at.stub('iconutil', 'exit 1'), '');
}

finish();
