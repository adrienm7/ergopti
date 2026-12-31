// tools/test/shipped_shell/cloner_icons.test.cjs

/**
 * ==============================================================================
 * MODULE: App Cloner Icons
 * DESCRIPTION:
 * Where the icon of a clone made by clone_app.sh comes from, and what is drawn
 * over it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { icon } = require('./lib/apps_world.cjs');
const { plantClone } = require('./lib/clone_world.cjs');

linuxOnly('App Cloner Icons');

const cases = openCases('app cloner icons');
const { check, plant, finish } = cases;
const plantCloner = (options) => plantClone(cases, options);

const drawn = (name, arrange, picture, options = {}, line = null) =>
	check(name, () => {
		const at = plantCloner();
		const { env, ...more } = arrange(at) || {};
		const run = at.clone({ ...options, ...more }, env);
		assert.equal(run.status, 0, run.stdout);
		assert.equal(at.icon(), icon(picture));
		if (line)
			assert.ok(
				at.logged().includes(typeof line === 'function' ? line(at) : line),
				at.logged().join('\n')
			);
	});
const TINT = 'tint 10,31,255 of ';
const image = (at, name) => {
	const file = path.join(at.base, name);
	plant(file, 'mine\n');
	return { mode: 'custom', image: file };
};
const without = (at) => fs.rmSync(path.join(at.source, 'Contents/Resources/Own.icns'));

/** Where the picture comes from, and what is done to it. */
function ownIcons() {
	drawn(
		'a gray icon is asked for by its mode',
		() => {},
		'bw 10,31,255 of icon_512x512@2x of own',
		{ mode: 'bw' }
	);
	for (const size of ['icon_512x512@2x', 'icon_512x512', 'icon_256x256@2x', 'icon_256x256'])
		drawn(
			`the picture ${size} is used when no larger one is there`,
			() => ({ env: { SIZES: `icon_16x16 icon_256x256 ${size}` } }),
			`${TINT}${size} of own`,
			{},
			`PNG: ${size}`
		);
	drawn(
		'the icon is named with its end too',
		() => ({ env: { ICON_FILE: 'Own.icns' } }),
		`${TINT}icon_512x512@2x of own`
	);
	const other = (at) => {
		fs.renameSync(
			path.join(at.source, 'Contents/Resources/Own.icns'),
			path.join(at.source, 'Contents/Resources/Other.icns')
		);
	};
	drawn(
		'an icon that is not the named one is found',
		other,
		`${TINT}icon_512x512@2x of own`,
		{},
		(at) => `SRC_ICNS=${at.source}/Contents/Resources/Other.icns`
	);
	drawn(
		'an application that names no icon has one all the same',
		(at) => {
			at.stub('defaults', 'exit 1');
		},
		`${TINT}icon_512x512@2x of own`
	);
	drawn(
		'an application without an icon file asks the Finder',
		(at) => {
			without(at);
			return { env: { FINDER: '1' } };
		},
		`${TINT}finder icon of Tool.app`,
		{},
		'No .icns found — falling back to NSWorkspace.iconForFile'
	);
	drawn(
		'an icon file without a picture asks the Finder too',
		() => ({ env: { FINDER: '1', SIZES: '' } }),
		`${TINT}finder icon of Tool.app`
	);
	drawn(
		'without the Finder the two first letters are drawn',
		(at) => {
			without(at);
			at.hook('qlmanage', `grep -q '>To</text>' "$6" && echo letters > "$5/fb.svg.png"; exit 0`);
		},
		`${TINT}letters`,
		{},
		'Fallback generic icon'
	);
	drawn(
		'a picture of the user is used as it is',
		(at) => image(at, 'mine.png'),
		'white mine',
		{},
		(at) => `Custom icon source: ${at.base}/mine.png`
	);
}

function userIcons() {
	drawn(
		'an icon file of the user too',
		(at) => image(at, 'mine.ICNS'),
		'icon_512x512@2x of mine',
		{},
		'Icon mode: custom (no processing)'
	);
	for (const size of ['icon_512x512', 'icon_256x256@2x', 'icon_256x256'])
		drawn(
			`its picture ${size} is used when no larger one is there`,
			(at) => ({ ...image(at, 'mine.icns'), env: { SIZES: `icon_16x16 ${size}` } }),
			`${size} of mine`
		);
	check('a picture of the user that is not drawn over keeps its colors', () => {
		const at = plantCloner();
		assert.equal(at.clone(image(at, 'mine.png')).status, 0);
		assert.deepEqual(
			at.played().map((line) => line.split('|')[0]),
			['custom', 'dock']
		);
	});
	drawn(
		'a picture that cannot be read gives way to the icon of the application',
		(at) => ({ ...image(at, 'mine.icns'), env: { SIZES: '', FINDER: '1' } }),
		'finder icon of Tool.app',
		{},
		'Custom icon conversion failed — falling back to source app icon'
	);
	drawn(
		'a picture that is not there too',
		() => ({ mode: 'custom', image: '/absent.png' }),
		'icon_512x512@2x of own'
	);
	drawn('a mode without a picture too', () => ({ mode: 'custom' }), 'icon_512x512@2x of own');
	check('a drawing tool of the user’s picture that fails is no obstacle', () => {
		const at = plantCloner();
		const python = at.env.ERGOPTI_CLONER_PYTHON;
		fs.writeFileSync(`${python}.real`, fs.readFileSync(python), { mode: 0o755 });
		fs.writeFileSync(
			python,
			`#!/bin/bash\n[ "$2" != '${at.base}/mine.png' ] || { echo refused >&2; exit 3; }\nexec '${python}.real' "$@"\n`,
			{ mode: 0o755 }
		);
		const run = at.clone(image(at, 'mine.png'));
		assert.equal(run.status, 0);
		assert.ok(!run.stdout.includes('refused'));
		assert.equal(at.icon(), icon('icon_512x512@2x of own'));
	});
	check('a color that was not applied leaves the icon as it was', () => {
		const at = plantCloner();
		const python = at.env.ERGOPTI_CLONER_PYTHON;
		fs.writeFileSync(`${python}.real`, fs.readFileSync(python), { mode: 0o755 });
		fs.writeFileSync(
			python,
			`#!/bin/bash\n[ "$7" != tint ] || { cat > /dev/null; exit 0; }\nexec '${python}.real' "$@"\n`,
			{ mode: 0o755 }
		);
		assert.equal(at.clone().status, 0);
		assert.equal(at.icon(), icon('icon_512x512@2x of own'));
		assert.ok(at.logged().includes('Tint failed — using base PNG'));
	});
}

try {
	ownIcons();
	userIcons();
} finally {
	finish();
}
