// tools/test/shipped_shell/lib/apps_world.cjs

/**
 * ==============================================================================
 * MODULE: macOS Helper Applications World
 * DESCRIPTION:
 * Plants App Cloner and the Encryptor in a folder of their own and plays the
 * programs of macOS they call. The images are played by text: an icon says from
 * which image and at which size it was made.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO_ROOT } = require('../../../lib/repo-paths.cjs');
const { HANG_BOUND_MS } = require('../../lib/hang-bound.cjs');
const { movedText, openStandIns } = require('./moved_script.cjs');
const { filesBelow } = require('./planted_files.cjs');

process.umask(0o022);

const APPS = path.join(REPO_ROOT, 'packages', 'features', 'apps', 'src', 'macos');
const REGISTER = /\/System\/Library\/Frameworks\/CoreServices\.framework\/[\w./]*\/lsregister/g;
/** The images of an icon, and the size each is made at. */
const ICONS = {
	'icon_16x16.png': 16,
	'icon_16x16@2x.png': 32,
	'icon_32x32.png': 32,
	'icon_32x32@2x.png': 64,
	'icon_128x128.png': 128,
	'icon_128x128@2x.png': 256,
	'icon_256x256.png': 256,
	'icon_256x256@2x.png': 512,
	'icon_512x512.png': 512,
	'icon_512x512@2x.png': 1024
};
const IDENTIFIER = '01234567-89AB-CDEF-0123-456789ABCDEF';

/**
 * Plants one application.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 * @param {string} app Its name.
 * @param {string[]} scripts The scripts of its resources a case runs.
 */
function plantApp({ folder, plant }, app, scripts) {
	const base = folder();
	const standIns = openStandIns(base);
	const bundle = path.join(base, `${app}.app`);
	const resources = path.join(bundle, 'Contents', 'Resources');
	const at = {
		...standIns,
		base,
		bundle,
		resources,
		home: path.join(base, 'home'),
		temporary: path.join(base, 'temporary')
	};
	fs.mkdirSync(at.home);
	fs.mkdirSync(at.temporary);
	for (const name of scripts)
		plant(
			path.join(resources, name),
			movedText(path.join(APPS, `${app}.app`, 'Contents', 'Resources', name), standIns.tools)
				.replaceAll('"/tmp/', `"${at.temporary}/`)
				.replace(REGISTER, () => `${standIns.tools}/lsregister`)
		);
	plant(path.join(resources, 'AppIcon.svg'), 'drawing\n');
	// A thumbnail beside the image itself: the larger one is the image.
	at.stub(
		'qlmanage',
		'echo noise; echo noise >&2; echo x > "$5/a.png"; echo "image of $(cat "$6" | head -c 7)" > "$5/$(basename "$6").png"'
	);
	at.stub('sips', 'echo noise; echo "$2x$3 of $(cat "$4")" > "$6"');
	at.stub('iconutil', '(cd "$3" && for file in *; do echo "$file: $(cat "$file")"; done) > "$5"');
	at.stub('lsregister', 'echo noise; echo noise >&2');
	at.stub('killall', 'exit 0');
	at.stub('uuidgen', `echo ${IDENTIFIER}`);
	at.stub('perl');
	at.stub('cat');
	at.stub('stat', 'exec stat -c %d:%i "$3"');
	at.env = { HOME: at.home, PATH: `${at.tools}:/usr/bin:/bin`, LANG: 'C.UTF-8' };
	at.run = (script, args = [], { env = {}, shell = '/bin/bash', stdio } = {}) => {
		const given = { ...at.env, ...env };
		for (const [key, value] of Object.entries(given)) if (value === undefined) delete given[key];
		const result = spawnSync(shell, [path.join(resources, script), ...args], {
			cwd: base,
			encoding: 'utf8',
			env: given,
			stdio,
			timeout: HANG_BOUND_MS
		});
		if (result.error) throw result.error;
		return result;
	};
	at.files = (root = at.home) => filesBelow(root);
	return at;
}

/** What an icon made from one image holds. */
const icon = (image) =>
	Object.entries(ICONS)
		.map(([name, size]) => `${name}: ${size === 1024 ? image : `${size}x${size} of ${image}`}\n`)
		.sort()
		.join('');

module.exports = { ICONS, IDENTIFIER, icon, plantApp };
