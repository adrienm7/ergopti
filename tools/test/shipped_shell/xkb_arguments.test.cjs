// tools/test/shipped_shell/xkb_arguments.test.cjs

/**
 * ==============================================================================
 * MODULE: XKB Installer Arguments
 * DESCRIPTION:
 * What the XKB install.sh accepts before it does anything, on which machine and
 * with which Python it works, and how it gets the rights of root: for the files
 * alone, never for the session.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { plain, plantXkb } = require('./lib/xkb_world.cjs');
const { PLUS } = require('./lib/product_names.cjs');

linuxOnly('XKB Installer Arguments');

const cases = openCases('xkb installer arguments');
const { check, finish } = cases;
const CHOSEN = ['--yes', '--version', 'v2_2_1', '--variant', 'ergopti'];
const USAGE = `Usage : bash install.sh [options]

  --installation-method clean|legacy   force la méthode (sinon détection)
  --version vX_Y_Z                     version de la disposition (ex. v2_2_1)
  --variant ergopti|${PLUS}       variante
  --ansi                               clavier physique ANSI
  --yes                                aucune question (requiert --version et --variant)
  --offline                            fichiers locaux uniquement : aucun téléchargement ni paquet
  --python CHEMIN                      interpréteur Python (chemin absolu, >= 3.8)
  --skip-activation                    installe les fichiers sans activer la disposition
  --activate-only                      active la disposition déjà installée (sans droits root)
  --uninstall                          retire une installation existante
  --diagnose                           rapport de diagnostic (sans droits root)
  --help                               cette aide

Variables : BRANCH=dev (branche du dépôt), PYTHON=python3.11 (interpréteur >= 3.8),
            ERGOPTI_INSTALL_LOG=/chemin/journal.log
`;

/** Nothing was asked of Python, of root or of the disk. */
function assertUntouched(at) {
	assert.deepEqual([at.asked(), at.elevated()], [[], []]);
	assert.deepEqual(fs.readdirSync(at.temporary), []);
}

function usage() {
	for (const option of ['-h', '--help'])
		check(`${option} explains the options and does nothing`, () => {
			const at = plantXkb(cases);
			const run = at.run([option, '--unknown']);
			assert.deepEqual([run.status, run.stdout, run.stderr], [0, USAGE, '']);
			assertUntouched(at);
		});
	const refused = (args, message, env) =>
		check(`« ${args.join(' ')} »${env ? ` with ${JSON.stringify(env)}` : ''} is refused`, () => {
			const at = plantXkb(cases);
			const run = at.run(args, env);
			assert.deepEqual([run.status, run.stdout], [1, '']);
			assert.equal(plain(run.stderr), `❌ ${message}\n${USAGE}`);
			assertUntouched(at);
		});
	refused(['--more'], 'Option inconnue : --more');
	const METHOD = "--installation-method doit être 'clean' ou 'legacy'";
	refused(['--installation-method'], METHOD);
	refused(['--installation-method', 'other'], METHOD);
	refused(['--version'], '--version requiert une valeur (ex. v2_2_1)');
	refused(['--version', ''], '--version requiert une valeur (ex. v2_2_1)');
	refused(['--variant'], '--variant requiert une valeur');
	refused(['--version', '2_2_1'], 'Version invalide : 2_2_1');
	refused(['--version', 'v2/../x'], 'Version invalide : v2/../x');
	refused(['--variant', 'other'], `Variante invalide : other (ergopti|${PLUS})`);
	refused(['--python'], "--python requiert le chemin absolu d'un exécutable : ");
	refused(['--python', 'python3'], "--python requiert le chemin absolu d'un exécutable : python3");
	refused(['--python', '/absent'], "--python requiert le chemin absolu d'un exécutable : /absent");
	refused(
		['--skip-activation', '--activate-only'],
		'--skip-activation est incompatible avec --activate-only'
	);
	const APART =
		'--skip-activation et --activate-only sont incompatibles avec --uninstall et --diagnose';
	for (const one of ['--skip-activation', '--activate-only'])
		for (const other of ['--uninstall', '--diagnose']) refused([one, other], APART);
	refused(
		['--activate-only'],
		"--activate-only s'exécute sans droits root, en tant qu'utilisateur du bureau",
		{ TEST_UID: '0' }
	);
	const BOTH = '--yes requiert --version et --variant';
	refused(['--yes'], BOTH);
	refused(['--yes', '--version', 'v2_2_1'], BOTH);
	refused(['--yes', '--variant', 'ergopti'], BOTH);
	for (const branch of ['-x', 'a b', '/a', 'a/', 'a//b', 'a..b', 'é'])
		refused(CHOSEN, `Branche invalide : ${branch}`, { BRANCH: branch });
	for (const branch of ['feature/a-b_c.1', 'I18n'])
		check(`the branch ${branch} is accepted`, () => {
			const at = plantXkb(cases);
			const run = at.run(CHOSEN, { BRANCH: branch });
			assert.equal(run.status, 0, run.stderr);
			assert.ok(run.stdout.includes(`Commande : install.sh (branche ${branch})\n`));
		});
	check('without a terminal the choices must be given', () => {
		const at = plantXkb(cases);
		const run = at.run(CHOSEN.slice(1));
		assert.deepEqual([run.status, run.stdout], [1, '']);
		assert.equal(
			plain(run.stderr),
			"❌ Erreur : terminal interactif requis.\n(Si vous voyez ce message mais aucun bandeau d'accueil, le téléchargement du script a probablement échoué.)\n"
		);
		assertUntouched(at);
	});
	check('a version may be written with dots', () => {
		const at = plantXkb(cases);
		const run = at.run(['--yes', '--version', 'v2.2.1', '--variant', 'ergopti']);
		assert.equal(run.status, 0, run.stderr);
		assert.ok(plain(run.stdout).includes('Version choisie : v2_2_1\n'));
	});
}

function offlineUsage() {
	check('--offline refuses to download', () => {
		const at = plantXkb(cases, { remote: true });
		const run = at.run([...CHOSEN, '--offline']);
		assert.deepEqual([run.status, run.stdout], [1, '']);
		assert.equal(
			plain(run.stderr),
			'❌ --offline : aucun fichier de disposition local à côté de ce script.\n'
		);
		assert.deepEqual(at.calls('git'), []);
		assertUntouched(at);
	});
}

/** The options told back at the start. */
function commands() {
	const first = (run) => run.stdout.split('\n').find((line) => line.startsWith('Commande'));
	for (const [args, line] of [
		[CHOSEN, 'Commande : install.sh (branche main)'],
		[
			[...CHOSEN, '--installation-method', 'legacy'],
			'Commande : install.sh --installation-method legacy (branche main)'
		],
		[['--diagnose'], 'Commande : install.sh --diagnose (branche main)'],
		[
			['--uninstall', '--yes', '--installation-method', 'clean'],
			'Commande : install.sh --uninstall --installation-method clean (branche main)'
		]
	])
		check(`« ${args.join(' ')} » is told back`, () => {
			const at = plantXkb(cases);
			const run = at.run(args);
			assert.equal(run.status, 0, run.stderr);
			assert.equal(first(run), line);
		});
}

function hosts() {
	const stopped = (name, arrange, message, hint, args = CHOSEN) =>
		check(name, () => {
			const at = plantXkb(cases);
			const env = arrange(at);
			const run = at.run(args, env);
			assert.equal(run.status, 1);
			const log = path.join(at.temporary, 'ergopti-install.log');
			const said = `❌ ${typeof message === 'function' ? message(at) : message}\n${hint ? `   ${hint}\n` : ''}   Journal complet : ${log}\n`;
			// The failure is in the copy of the run and in what the caller reads.
			assert.ok(plain(run.stdout).endsWith(said), run.stdout);
			assert.deepEqual([at.asked(), at.elevated()], [[], []]);
		});
	const os = (text) => (at) => {
		fs.writeFileSync(at.env.ERGOPTI_OS_RELEASE_FILE, text);
	};
	stopped(
		'NixOS is told how to do it',
		os('ID=nixos\n'),
		"NixOS détecté : /usr/share n'y est pas modifiable, cet installeur ne s'applique pas.",
		'Déclarez la disposition dans votre configuration NixOS (services.xserver.xkb.extraLayouts) à partir des fichiers .xkb et xkb_types.txt du dépôt.'
	);
	stopped(
		'Guix is told how to do it',
		os('ID=guix\n'),
		"Guix System détecté : /usr/share n'y est pas modifiable, cet installeur ne s'applique pas.",
		'Déclarez la disposition dans votre configuration Guix à partir des fichiers .xkb et xkb_types.txt du dépôt.'
	);
	stopped(
		'without Python the user is told what to install',
		() => ({ PYTHON: 'python9' }),
		'Interpréteur Python introuvable : python9',
		'Installez python3 (apt/dnf/pacman/zypper/apk), ou indiquez-en un : PYTHON=python3.11 bash install.sh'
	);
	const python = (at) => path.join(at.tools, 'python3');
	stopped(
		'a Python that answers nothing is refused',
		() => ({ PYTHON_SAYS: '' }),
		(at) => `Impossible d'interroger python3 (${python(at)}).`
	);
	stopped(
		'a Python too old is refused',
		() => ({ PYTHON_SAYS: '3.6.8', PYTHON_OLD: '1' }),
		(at) => `Python 3.6.8 trouvé (${python(at)}) : l'installeur requiert Python >= 3.8.`,
		'Installez une version plus récente (paquet python3.11 ou python311 selon la distribution) puis relancez avec PYTHON=python3.11.'
	);
	check('a Python that fails while it tells its version is refused', () => {
		const at = plantXkb(cases);
		at.stub('python3', 'exit 3');
		const run = at.run(CHOSEN);
		assert.equal(run.status, 1);
		assert.ok(run.stdout.includes("Impossible d'interroger python3"));
	});
	for (const [name, args, env] of [
		['of the variable', [], (other) => ({ PYTHON: other })],
		['of the option', 'option', () => ({ PYTHON: 'absent' })]
	])
		check(`the Python ${name} is the one that runs everything`, () => {
			const at = plantXkb(cases);
			const other = path.join(at.tools, 'other-python');
			fs.renameSync(path.join(at.tools, 'python3'), other);
			const run = at.run(
				[...CHOSEN, ...(args === 'option' ? ['--python', other] : [])],
				env(other)
			);
			assert.equal(run.status, 0, run.stderr);
			assert.ok(plain(run.stdout).includes(`   ✅ Python 3.11.2 (${other})\n`));
			assert.equal(at.elevated()[0][0], other);
		});
}

function unusualHosts() {
	const READ_ONLY =
		"   ⚠️  /usr semble monté en lecture seule (distribution immuable ?) : l'installation échouera probablement.\n";
	for (const [name, mounts, warned] of [
		['/usr is read-only', '/dev/a / ext4 rw 0 0\n/dev/b /usr erofs ro 0 0\n', true],
		['/ is read-only among more options', '/dev/a / ext4 noatime,ro,x 0 0\n', true],
		['another folder is read-only', '/dev/a / ext4 rw 0 0\n/dev/b /usr/x ext4 ro 0 0\n', false],
		['an option only holds these letters', '/dev/a / ext4 rw,errors=remount-ro 0 0\n', false]
	])
		check(`a system where ${name} is ${warned ? '' : 'not '}warned about`, () => {
			const at = plantXkb(cases);
			fs.writeFileSync(path.join(at.base, 'mounts'), mounts);
			const run = at.run(CHOSEN);
			assert.equal(run.status, 0);
			assert.equal(plain(run.stdout).includes(READ_ONLY), warned);
		});
	check('a system that hides its mounts is not warned about', () => {
		const at = plantXkb(cases);
		fs.rmSync(path.join(at.base, 'mounts'));
		const run = at.run(CHOSEN);
		assert.deepEqual([run.status, run.stderr], [0, '']);
	});
	check('a system without a name is installed on', () => {
		const at = plantXkb(cases);
		fs.rmSync(at.env.ERGOPTI_OS_RELEASE_FILE);
		assert.equal(at.run(CHOSEN).status, 0);
	});
}

/** The files are written as root, the session is changed as its user. */
function rights() {
	const installs = (at) => at.asked().map(([script, first]) => [script, first]);
	const LEGACY = 'xkb_files_installer_legacy.py';
	check('sudo runs the installer of the files, and nothing else', () => {
		const at = plantXkb(cases);
		assert.equal(at.run(CHOSEN).status, 0);
		const [call, ...more] = at.elevated();
		assert.deepEqual(more, []);
		assert.deepEqual(call.slice(0, 4), ['python3', '-B', path.join(at.folder, LEGACY), '--xkb']);
		assert.deepEqual(installs(at), [
			[LEGACY, '--xkb'],
			[LEGACY, '--activate-only']
		]);
	});
	check('root needs no sudo', () => {
		const at = plantXkb(cases);
		assert.equal(at.run(CHOSEN, { TEST_UID: '0' }).status, 0);
		assert.deepEqual([at.elevated(), at.asked().length], [[], 2]);
	});
	check('doas stands in for sudo', () => {
		const at = plantXkb(cases);
		fs.renameSync(path.join(at.tools, 'sudo'), path.join(at.tools, 'doas'));
		assert.equal(at.run(CHOSEN).status, 0);
		assert.equal(at.asked().length, 2);
	});
	check('sudo is preferred to doas', () => {
		const at = plantXkb(cases);
		at.stub('doas', 'exit 9');
		assert.equal(at.run(CHOSEN).status, 0);
	});
	check('without either nothing is installed', () => {
		const at = plantXkb(cases);
		fs.rmSync(path.join(at.tools, 'sudo'));
		const run = at.run(CHOSEN);
		assert.equal(run.status, 1);
		assert.ok(
			plain(run.stdout).includes(
				"❌ Ni sudo ni doas n'est disponible : relancez ce script en root.\n"
			)
		);
		assert.deepEqual(at.asked(), []);
	});
}

/** The copy of the run, for a bug report. */
function logs() {
	const file = (at) => path.join(at.temporary, 'ergopti-install.log');
	const said = (log) => `Journal de cette exécution : ${log} (à joindre à tout rapport de bug)\n`;
	check('the whole run is copied beside the temporary files, which go', () => {
		const at = plantXkb(cases);
		fs.writeFileSync(file(at), 'an earlier run\n');
		const run = at.run(CHOSEN);
		const [title, ...rest] = run.stdout.split('\n');
		assert.equal(plain(title), 'Ergopti — installeur de la disposition clavier Linux');
		assert.equal(fs.readFileSync(file(at), 'utf8'), rest.join('\n'));
		assert.ok(rest.join('\n').startsWith(said(file(at))));
		assert.ok(plain(run.stdout).includes(`   Journal      : ${file(at)}\n`));
		assert.deepEqual(fs.readdirSync(at.temporary), ['ergopti-install.log']);
	});
	check('the copy goes where the variable says', () => {
		const at = plantXkb(cases);
		const chosen = path.join(at.base, 'mine.log');
		assert.ok(at.run(CHOSEN, { ERGOPTI_INSTALL_LOG: chosen }).stdout.includes(said(chosen)));
		assert.ok(fs.readFileSync(chosen, 'utf8').includes('Installation terminée'));
		assert.ok(!fs.existsSync(file(at)));
	});
	check('a copy that cannot be written is told and does not stop', () => {
		const at = plantXkb(cases);
		const chosen = path.join(at.base, 'absent', 'mine.log');
		const run = at.run(CHOSEN, { ERGOPTI_INSTALL_LOG: chosen });
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.ok(
			plain(run.stdout).includes(`⚠️  Journal désactivé : impossible d'écrire dans ${chosen}\n`)
		);
		assert.ok(!run.stdout.includes('   Journal  '));
	});
	check('root called from the application writes no copy in the shared folder', () => {
		const at = plantXkb(cases);
		const run = at.run(CHOSEN, { TEST_UID: '0', PKEXEC_UID: '1000' });
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.ok(!run.stdout.includes('Journal'));
		assert.deepEqual(fs.readdirSync(at.temporary), []);
		const named = path.join(at.base, 'mine.log');
		assert.equal(at.run(CHOSEN, { PKEXEC_UID: '1000', ERGOPTI_INSTALL_LOG: named }).status, 0);
		assert.ok(fs.existsSync(named), 'unless the caller names it');
	});
	check('a failure in that case names no copy', () => {
		const at = plantXkb(cases);
		const run = at.run(CHOSEN, { TEST_UID: '0', PKEXEC_UID: '1000', PYTHON: 'python9' });
		assert.equal(run.status, 1);
		assert.ok(!run.stderr.includes('Journal'));
	});
	check('an unexpected stop names its line, its command and what to do', () => {
		const at = plantXkb(cases);
		fs.rmSync(path.join(at.programs, 'realpath'));
		const run = at.run(CHOSEN);
		assert.equal(run.status, 127);
		assert.match(
			plain(run.stdout),
			/\n❌ L'installeur s'est arrêté \(code 127\) à la ligne \d+ : XKB_FULL_PATH=\$\(realpath [^\n]*\n {3}Journal complet : [^\n]*\n {3}Diagnostic : relancez ce script avec --diagnose et joignez sa sortie au rapport de bug\.\n/
		);
		assert.deepEqual(at.elevated(), []);
	});
	check('the cursor is given back at the end', () => {
		const at = plantXkb(cases);
		at.stub('tput', 'echo noise; echo noise >&2');
		const run = at.run(CHOSEN);
		assert.deepEqual([run.status, run.stdout.includes('noise')], [0, false]);
		assert.deepEqual(at.calls('tput'), [['cnorm'], ['cnorm']]);
	});
}

try {
	usage();
	offlineUsage();
	commands();
	hosts();
	unusualHosts();
	rights();
	logs();
} finally {
	finish();
}
