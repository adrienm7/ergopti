// tools/test/shipped_shell/xkb_detection.test.cjs

/**
 * ==============================================================================
 * MODULE: XKB Installation Method
 * DESCRIPTION:
 * detect_installation_method.sh chooses where the layout is written: the
 * extension folders, which only a recent Wayland session reads, or the system's
 * own files. A wrong « clean » installs a layout nobody can see.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { plain, plantXkb } = require('./lib/xkb_world.cjs');

linuxOnly('XKB Installation Method');

const cases = openCases('xkb installation method');
const { check, finish } = cases;

/** A machine that says nothing of its versions unless a case plants it. */
function plantHost() {
	const at = plantXkb(cases);
	fs.rmSync(path.join(at.tools, 'xkbcli'));
	at.detect = (env = {}) => {
		const given = { PATH: at.env.PATH, LANG: 'C.UTF-8', ...env };
		const script = path.join(at.folder, 'detect_installation_method.sh');
		const run = spawnSync('/bin/bash', [script], { encoding: 'utf8', env: given });
		return { status: run.status, said: run.stderr, lines: plain(run.stdout).trimEnd().split('\n') };
	};
	return at;
}

const WAYLAND = { XDG_SESSION_TYPE: 'wayland' };
const first = (session, library, data, from = 'paquet') => [
	`Session graphique          : ${session}`,
	`Version libxkbcommon       : ${library}`,
	`Version xkeyboard-config   : ${data} (${from})`
];
const NONE = '<introuvable>';
const VERDICT = {
	clean: [
		'✅ Prérequis Clean réunis (libxkbcommon >= 1.13.0, xkeyboard-config >= 2.45.0, session Wayland)',
		'METHOD=clean'
	],
	old: [
		'ℹ️  Prérequis Clean non réunis (il faut libxkbcommon >= 1.13.0 et xkeyboard-config >= 2.45.0) → méthode Legacy.',
		'METHOD=legacy'
	],
	unversioned: ['⚠️  Impossible de déterminer les versions → méthode Legacy.', 'METHOD=legacy'],
	x11: [
		"ℹ️  Session X11 (Xorg) : le serveur X compile les dispositions avec xkbcomp, qui ignore les répertoires d'extensions XKB → méthode Legacy.",
		'METHOD=legacy'
	],
	unknown: [
		"⚠️  Type de session indéterminé (ni Wayland ni X11 détecté) : la méthode Clean n'est visible que des sessions Wayland → méthode Legacy. Utilisez --installation-method clean si vous êtes sous Wayland.",
		'METHOD=legacy'
	]
};

/** Plants both versions through pkg-config. */
function versions(at, library, data) {
	at.stub('pkg-config', `case "$2" in xkbcommon) echo ${library} ;; *) echo ${data} ;; esac`);
}

function sessions() {
	for (const [name, env, session] of [
		['declared', { XDG_SESSION_TYPE: 'wayland' }, 'wayland'],
		['declared in capitals', { XDG_SESSION_TYPE: 'WAYLAND' }, 'wayland'],
		['declared against its displays', { XDG_SESSION_TYPE: 'x11', WAYLAND_DISPLAY: 'w' }, 'x11'],
		[
			'of a terminal with a Wayland display',
			{ XDG_SESSION_TYPE: 'tty', WAYLAND_DISPLAY: 'w', DISPLAY: ':0' },
			'wayland'
		],
		['with an X display alone', { DISPLAY: ':0' }, 'x11'],
		['without any display', {}, 'unknown']
	])
		check(`a session ${name} is ${session}`, () => {
			const at = plantHost();
			versions(at, '1.13.0', '2.45.0');
			const { status, said, lines } = at.detect(env);
			const verdict = session === 'wayland' ? 'clean' : session;
			assert.deepEqual([status, said], [session === 'wayland' ? 0 : 1, '']);
			assert.deepEqual(lines, [...first(session, '1.13.0', '2.45.0'), ...VERDICT[verdict]]);
		});
}

function thresholds() {
	for (const [library, data, clean] of [
		['1.13.0', '2.45.0', true],
		['1.13.1', '2.45', true],
		['1.13', '2.46.1', true],
		['1.9.9', '2.45.0', false],
		['1.12.9', '2.45.0', false],
		['0.99.99', '2.45.0', false],
		['2.0.0', '3.0.0', true],
		['1.14.0', '2.44.9', false],
		['1.013.008', '2.045.09', true]
	])
		check(
			`libxkbcommon ${library} with xkeyboard-config ${data} is ${clean ? 'clean' : 'legacy'}`,
			() => {
				const at = plantHost();
				versions(at, library, data);
				const { status, lines } = at.detect(WAYLAND);
				assert.deepEqual(lines, [
					...first('wayland', library, data),
					...VERDICT[clean ? 'clean' : 'old']
				]);
				assert.equal(status, clean ? 0 : 1);
			}
		);
	check('the third number decides alone', () => {
		const at = plantHost();
		versions(at, '1.13.0', '2.45.0');
		const script = path.join(at.folder, 'detect_installation_method.sh');
		fs.writeFileSync(
			script,
			fs.readFileSync(script, 'utf8').replace('MIN_XKBCOMMON="1.13.0"', 'MIN_XKBCOMMON="1.13.2"')
		);
		assert.equal(at.detect(WAYLAND).status, 1);
	});
	for (const [name, arrange, seen] of [
		['the library alone', (at) => at.stub('xkbcli', 'echo 1.13.1'), ['1.13.1', NONE]],
		[
			'the data alone',
			(at) => at.stub('pkg-config', '[ "$2" != xkbcommon ] && echo 2.45.0'),
			[NONE, '2.45.0']
		],
		['nothing', () => {}, [NONE, NONE]]
	])
		check(`a machine that tells ${name} is legacy`, () => {
			const at = plantHost();
			arrange(at);
			const { status, said, lines } = at.detect(WAYLAND);
			assert.deepEqual([status, said], [1, '']);
			assert.deepEqual(lines, [...first('wayland', ...seen), ...VERDICT.unversioned]);
		});
	check('the folder of recent data stands for its version', () => {
		const at = plantHost();
		at.stub('xkbcli', 'echo xkbcli 1.13.1');
		const folder = path.join(at.base, 'versioned');
		fs.mkdirSync(folder);
		const { status, lines } = at.detect(WAYLAND);
		assert.equal(status, 0);
		assert.deepEqual(
			lines.slice(0, 3),
			first('wayland', '1.13.1', '2.45.0', `déduit de ${folder}`)
		);
	});
	check('a version that is told is not replaced by that folder', () => {
		const at = plantHost();
		versions(at, '1.13.1', '2.41');
		fs.mkdirSync(path.join(at.base, 'versioned'));
		const { status, lines } = at.detect(WAYLAND);
		assert.equal(status, 1);
		assert.equal(lines[2], 'Version xkeyboard-config   : 2.41 (paquet)');
	});
}

/** Who is asked, in order, each with its own words. */
function probes() {
	const FORMAT = ['-q', '--queryformat', '%{VERSION}'];
	const LIBRARY = [
		['xkbcli', '--version'],
		['pkg-config', '--modversion', 'xkbcommon'],
		['pacman', '-Q', 'libxkbcommon'],
		['dpkg-query', '-W', '-f=${Version}', 'libxkbcommon0'],
		['rpm', ...FORMAT, 'libxkbcommon'],
		['rpm', ...FORMAT, 'libxkbcommon0'],
		['apk', 'list', '--installed', 'libxkbcommon'],
		['xbps-query', '-p', 'pkgver', 'libxkbcommon']
	];
	const DATA = [
		['pkg-config', '--modversion', 'xkeyboard-config'],
		['pacman', '-Q', 'xkeyboard-config'],
		['dpkg-query', '-W', '-f=${Version}', 'xkb-data'],
		['rpm', ...FORMAT, 'xkeyboard-config'],
		['apk', 'list', '--installed', 'xkeyboard-config'],
		['xbps-query', '-p', 'pkgver', 'xkeyboard-config']
	];
	const programs = [...new Set([...LIBRARY, ...DATA].map(([program]) => program))];
	/** Makes one question alone answer; the others fail, after they printed a version. */
	const answering = (at, wanted, answer) => {
		for (const program of programs)
			at.stub(
				program,
				`[ "$*" = '${program === wanted[0] ? wanted.slice(1).join(' ') : 'none'}' ] || { echo 9.9.9; exit 1; }\n${answer}`
			);
	};
	const asked = (at) =>
		programs.flatMap((program) => at.calls(program).map((call) => [program, ...call]));
	for (const [index, list] of [LIBRARY, DATA].entries())
		for (const question of list)
			check(`« ${question.join(' ')} » tells the version`, () => {
				const at = plantHost();
				answering(at, question, 'echo "name-1:1.13.4-2ubuntu1.18"; echo noise 7.7.7 >&2');
				const { said, lines } = at.detect(WAYLAND);
				assert.equal(said, '');
				const seen = index === 0 ? ['1.13.4', NONE] : [NONE, '1.13.4'];
				assert.deepEqual(lines.slice(0, 3), first('wayland', ...seen));
				const later = list.slice(list.indexOf(question) + 1);
				assert.deepEqual(
					asked(at).filter((call) => later.some((other) => other.join() === call.join())),
					[]
				);
			});
	for (const [name, answer] of [
		['nothing', ':'],
		['no version', 'echo "not here"'],
		['a number that is no version', 'echo 12']
	])
		check(`an answer that is ${name} gives way to the next question`, () => {
			const at = plantHost();
			at.stub('xkbcli', answer);
			at.stub('pkg-config', '[ "$2" = xkbcommon ] && echo 1.13.0');
			assert.equal(at.detect(WAYLAND).lines[1], 'Version libxkbcommon       : 1.13.0');
		});
}

/** Answers that are not what they look like. */
function impostors() {
	check('a verdict that cannot be written is not « clean »', () => {
		const at = plantHost();
		at.stub('xkbcli', 'echo 1.13.1');
		fs.mkdirSync(path.join(at.base, 'versioned'));
		assert.equal(at.detect(WAYLAND).status, 0);
		const full = fs.openSync('/dev/full', 'w');
		const script = path.join(at.folder, 'detect_installation_method.sh');
		const run = spawnSync('/bin/bash', [script], {
			env: { PATH: at.env.PATH, ...WAYLAND },
			stdio: ['ignore', full, 'ignore']
		});
		fs.closeSync(full);
		assert.equal(run.status, 1);
	});
	check('what the shell answers for a missing program is no version', () => {
		const at = plantHost();
		const handler = { 'BASH_FUNC_command_not_found_handle%%': '() { echo 9.9.9; }' };
		const run = at.detect({ ...WAYLAND, ...handler });
		assert.deepEqual(run.lines.slice(0, 3), first('wayland', NONE, NONE));
	});
	check('a program that answers nothing is not searched for a version', () => {
		const at = plantHost();
		at.stub('xkbcli', 'exit 0');
		for (const name of ['grep', 'head']) fs.rmSync(path.join(at.programs, name));
		assert.equal(at.detect(WAYLAND).said, '');
	});
}

try {
	sessions();
	thresholds();
	probes();
	impostors();
} finally {
	finish();
}
