// tools/test/shipped_shell/lib/clone_world.cjs

/**
 * ==============================================================================
 * MODULE: Clone World
 * DESCRIPTION:
 * An application, a home and the played tools of a Mac around the real
 * clone_app.sh and its real helpers. It is a zsh script: its suite entry declares
 * that the host needs one.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { abs } = require('../../../lib/repo-paths.cjs');
const { IDENTIFIER, plantApp } = require('./apps_world.cjs');
const { REVERSE_DNS } = require('./product_names.cjs');

const ZSH = '/usr/bin/zsh';
const IDENTITY = `${REVERSE_DNS}.clone.${IDENTIFIER}`;

/** The managed Python: its helper is real, what draws and what touches the Dock is played. */
const PYTHON = [
	'case "$1" in',
	'	*quote_launcher_values.py) exec /usr/bin/python3 "$@" ;;',
	'	-c) exit 0 ;;',
	'esac',
	'script="$(cat)"',
	'case "$script" in',
	'	*initWithContentsOfFile*) name=custom; echo "white $(cat "$2")" > "$3" ;;',
	'	*iconForFile*) name=finder; [ -n "${FINDER:-}" ] && echo "finder icon of ${2##*/}" > "$3" ;;',
	'	*rgb_to_hsv*) name=tint; echo "$7 $4,$5,$6 of $(cat "$2")" > "$3" ;;',
	'	*dock_update_lock*) name=dock ;;',
	'	*) name=unknown ;;',
	'esac',
	'shift; printf "%s|" "$name" "$@" >> "$PYTHON_LOG"; echo >> "$PYTHON_LOG"',
	'echo noise of python'
].join('\n');
const ICONUTIL = [
	'if [ "$2" = iconset ]; then',
	'	mkdir -p "$5"; for size in ${SIZES-icon_512x512@2x}; do echo "$size of $(cat "$3")" > "$5/$size.png"; done; echo noise >&2',
	'else (cd "$3" && for file in *; do echo "$file: $(cat "$file")"; done) > "$5"; fi'
].join('\n');

/**
 * Plants an application to clone, and a home where its clones go.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 * @param {{executable?: string}} [options] The program of the application.
 */
function plantClone(cases, { executable = 'Tool' } = {}) {
	const { plant } = cases;
	const at = plantApp(cases, 'App Cloner', ['clone_app.sh', 'reserve_bundle.sh']);
	fs.copyFileSync(
		abs(
			'apps.package',
			'src',
			'macos',
			'App Cloner.app',
			'Contents',
			'Resources',
			'quote_launcher_values.py'
		),
		path.join(at.resources, 'quote_launcher_values.py')
	);
	at.stub('python3', PYTHON);
	const python = path.join(at.base, 'managed', 'python3');
	fs.mkdirSync(path.dirname(python));
	fs.renameSync(path.join(at.tools, 'python3'), python);
	at.stub('iconutil', ICONUTIL);
	at.stub('PlistBuddy', `case "$2" in Print*) echo "$EXECUTABLE" ;; esac; echo noise >&2`);
	at.stub('defaults', 'echo "$ICON_FILE"; echo noise >&2');
	at.stub('plutil', 'echo noise');
	at.stub('codesign', 'echo "codesign $1"');
	at.source = path.join(at.base, 'Tool.app');
	plant(path.join(at.source, 'Contents', 'MacOS', executable), 'program\n');
	plant(path.join(at.source, 'Contents', 'Resources', 'Own.icns'), 'own\n');
	at.applications = path.join(at.home, 'Applications');
	at.profiles = path.join(at.home, 'Library', 'Application Support', 'AppCloner');
	at.log = path.join(at.base, 'log.txt');
	fs.writeFileSync(at.log, '');
	Object.assign(at.env, {
		ERGOPTI_CLONER_PYTHON: python,
		PYTHON_LOG: path.join(at.base, 'python.log'),
		EXECUTABLE: executable,
		ICON_FILE: 'Own'
	});
	/** Clones it; the arguments are named as the script names them. */
	at.clone = (
		{
			source = at.source,
			name = 'My clone',
			color = '#0A1fff',
			open = '',
			mode,
			image,
			web,
			log = at.log
		} = {},
		env = {}
	) => {
		const args = [source, name, color, open, mode ?? 'tint', image ?? '', web ? '1' : '0', log];
		const run = at.run('clone_app.sh', args, { env, shell: ZSH });
		return { ...run, last: run.stdout.trimEnd().split('\n').at(-1) };
	};
	at.made = (name = 'My clone') => path.join(at.applications, `${name}.app`);
	at.played = () =>
		fs.existsSync(at.env.PYTHON_LOG)
			? fs.readFileSync(at.env.PYTHON_LOG, 'utf8').trim().split('\n')
			: [];
	/** One assignment of the program of the clone. */
	at.assigned = (key, name) =>
		new RegExp(`^${key}=(.*)$`, 'm').exec(
			fs.readFileSync(path.join(at.made(name), 'Contents', 'MacOS', 'launcher'), 'utf8')
		)[1];
	at.icon = (name) =>
		fs.readFileSync(path.join(at.made(name), 'Contents', 'Resources', 'AppIcon.icns'), 'utf8');
	at.logged = () => fs.readFileSync(at.log, 'utf8').split('\n');
	return at;
}

module.exports = { ICONUTIL, IDENTITY, ZSH, plantClone };
