// tools/test/test_macos_app_icon_scripts.cjs

/**
 * ==============================================================================
 * MODULE: The Icon Builders Of App Cloner And Encryptor
 * DESCRIPTION:
 * Runs both shipped make_icon.sh over a copy of their bundle, with doubles of
 * the native drawing and registration commands.
 *
 * ROOT CAUSE ENCODED: both launchers start this script before their window and
 * ignore its result (test-encryptor-launch.cjs replaces it by an empty one), so
 * a bundle without an icon, a picture of the wrong size, or a work folder left
 * in /tmp at each start would show nowhere.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { findProgram, runScenarios } = require('./lib/macos_script_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The icon builders are macOS shell scripts; not run on Windows.');
	process.exit(0);
}

// The launchers start them with zsh; where there is none, bash reads them too.
const SHELL = findProgram('zsh') || bashExecutable();
const LAUNCH_SERVICES =
	'/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister';
const PICTURES = {
	'icon_128x128.png': 'at 128x128',
	'icon_128x128@2x.png': 'at 256x256',
	'icon_16x16.png': 'at 16x16',
	'icon_16x16@2x.png': 'at 32x32',
	'icon_256x256.png': 'at 256x256',
	'icon_256x256@2x.png': 'at 512x512',
	'icon_32x32.png': 'at 32x32',
	'icon_32x32@2x.png': 'at 64x64',
	'icon_512x512.png': 'at 512x512',
	'icon_512x512@2x.png': 'whole'
};
const BUNDLES = [
	{
		app: 'App Cloner.app',
		registered: (bundle) => [
			['lsregister', '-u', bundle],
			['lsregister', '-f', '-r', bundle],
			['killall', 'Dock'],
			['killall', 'Finder']
		]
	},
	{ app: 'Encryptor.app', registered: (bundle) => [['lsregister', '-f', bundle]] }
];

/** One bundle holding the shipped script and a drawing. */
function prepare(host, { app }) {
	host.double(
		'qlmanage',
		`[ "$1 $2 $3 $4" = '-t -s 1024 -o' ] || exit 90
[ -z "\${DRAWS_NOTHING:-}" ] || exit 0
printf 'tiny' > "$5/a.png"
printf 'whole' > "$5/$(basename "$6").png"
[ -z "\${DRAW_REFUSES:-}" ] || exit 1`
	);
	host.double(
		'sips',
		`[ "$1" = -z ] && [ "$5" = --out ] && [ "$(cat "$4")" = whole ] || exit 91
[ "\${SIPS_REFUSES:-}" != "$2" ] || exit 1
printf 'at %sx%s' "$2" "$3" > "$6"`
	);
	host.double(
		'iconutil',
		`[ "$1 $2 $4" = '-c icns -o' ] || exit 92
[ -z "\${ICNS_REFUSES:-}" ] || exit 1
cd "$3" && for file in *; do printf '%s=%s\\n' "$file" "$(cat "$file")"; done > "$5"`
	);
	host.double('killall', '[ -z "${REGISTER_REFUSES:-}" ] || exit 1');
	host.double(
		'mktemp',
		`[ "$1" = -d ] || exit 93
case "$2" in /tmp/*_icon.XXXXXX) ;; *) exit 94 ;; esac
/usr/bin/mktemp -d "$TMPDIR/work.XXXXXX"`
	);
	const register = host.double('lsregister', '[ -z "${REGISTER_REFUSES:-}" ] || exit 1');
	const resources = host.port(
		[repoPaths.abs('ergoptia.macos', `apps/${app}/Contents/Resources/make_icon.sh`)],
		path.join('Apps', app, 'Contents/Resources'),
		{ [LAUNCH_SERVICES]: register }
	);
	const bundle = path.join(host.root, 'Apps', app);
	host.write(path.join(resources, 'AppIcon.svg'), '<svg/>');
	fs.utimesSync(bundle, 1000, 1000);
	return {
		bundle,
		icon: path.join(resources, 'AppIcon.icns'),
		drawing: path.join(resources, 'AppIcon.svg'),
		build: (extra) => host.run(SHELL, [path.join(resources, 'make_icon.sh')], extra),
		left: () => fs.readdirSync(host.temporary)
	};
}

const scenarios = BUNDLES.flatMap((which) => [
	[
		`${which.app}: the icon holds every size, and macOS is told to read it again`,
		(host) => {
			const mac = prepare(host, which);
			const run = mac.build();
			assert.equal(run.status, 0, run.stderr);
			assert.equal(run.stdout, `Icône générée : ${mac.icon}\n`);
			assert.equal(run.stderr, '');
			const expected = Object.entries(PICTURES).map(([name, content]) => `${name}=${content}\n`);
			assert.equal(fs.readFileSync(mac.icon, 'utf8'), expected.join(''));
			assert.ok(fs.statSync(mac.bundle).mtimeMs > 1000000, 'the bundle is touched');
			const after = host.calls().filter(([name]) => ['lsregister', 'killall'].includes(name));
			assert.deepEqual(after, which.registered(mac.bundle));
			assert.deepEqual(mac.left(), [], 'the work folder is removed');
		}
	],
	[
		`${which.app}: no drawing, or nothing drawn, is said and changes nothing`,
		(host) => {
			const mac = prepare(host, which);
			fs.writeFileSync(mac.icon, 'former');
			const blank = mac.build({ DRAWS_NOTHING: '1' });
			assert.equal(blank.status, 1);
			assert.match(blank.stderr, /qlmanage n'a produit aucun PNG/);
			fs.rmSync(mac.drawing);
			const missing = mac.build();
			assert.equal(missing.status, 1);
			assert.equal(missing.stderr, `Erreur : ${mac.drawing} introuvable.\n`);
			assert.equal(fs.readFileSync(mac.icon, 'utf8'), 'former');
			assert.deepEqual(mac.left(), []);
		}
	],
	[
		`${which.app}: a size that fails stops before the icon is replaced`,
		(host) => {
			const mac = prepare(host, which);
			fs.writeFileSync(mac.icon, 'former');
			for (const size of ['16', '32', '64', '128', '256', '512']) {
				assert.notEqual(mac.build({ SIPS_REFUSES: size }).status, 0, `size ${size}`);
				assert.equal(fs.readFileSync(mac.icon, 'utf8'), 'former');
			}
			const refused = mac.build({ ICNS_REFUSES: '1' });
			assert.notEqual(refused.status, 0);
			assert.equal(refused.stdout, '', 'no icon is announced');
			assert.deepEqual(mac.left(), []);
		}
	],
	[
		`${which.app}: Quick Look or the registration refusing does not cost the icon`,
		(host) => {
			const mac = prepare(host, which);
			const run = mac.build({ DRAW_REFUSES: '1', REGISTER_REFUSES: '1' });
			assert.equal(run.status, 0, run.stderr);
			assert.equal(run.stdout, `Icône générée : ${mac.icon}\n`);
			const after = host.calls().filter(([name]) => ['lsregister', 'killall'].includes(name));
			assert.deepEqual(after, which.registered(mac.bundle), 'each step is still tried');
		}
	]
]);

runScenarios('app icon builder', scenarios);
