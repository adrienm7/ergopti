// tools/test/shipped_shell/xkb_installation.test.cjs

/**
 * ==============================================================================
 * MODULE: XKB Installation
 * DESCRIPTION:
 * The files and the session: what the XKB install.sh asks of the real installers by
 * each method, the tools it brings first, and that no step says it is done when it
 * is not.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const {
	CHOSEN,
	CLEAN,
	LEGACY,
	choose,
	files,
	from,
	plain,
	plantXkb
} = require('./lib/xkb_world.cjs');
const { PLUS } = require('./lib/product_names.cjs');

linuxOnly('XKB Installation');

const cases = openCases('xkb installation');
const { check, finish } = cases;
const REPORT = 'Relancez ce script avec --diagnose et joignez sa sortie au rapport de bug.';

/** What the user reads from the start to the end, with everything chosen before. */
function pages() {
	const log = (at) => path.join(at.temporary, 'ergopti-install.log');
	check('a legacy installation tells each of its steps', () => {
		const at = plantXkb(cases);
		const run = at.run([...CHOSEN, '--installation-method', 'legacy']);
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.equal(
			plain(run.stdout),
			`Ergopti — installeur de la disposition clavier Linux
Journal de cette exécution : ${log(at)} (à joindre à tout rapport de bug)
Commande : install.sh --installation-method legacy (branche main)

Vérification des dépendances...
   ✅ Python 3.11.2 (${at.tools}/python3)

Mode local détecté...
   Analyse des fichiers locaux dans : ${at.root}

   Sélection de la version
   ➡️  Version choisie : v2_2_1

   Configuration de l'installation
   ➡️  Variante : 1. Ergopti (standard)
   ➡️  Fichier : Ergopti_v2_2_1.xkb
   ➡️  Types : xkb_types.txt (toujours inclus, choix supprimé)
   ➡️  XCompose : inclus (automatique)

Préparation de l'installation...
   ⚠️  Méthode forcée via argument : Legacy (système) [forcée]
   ✅ xkbcli disponible : la disposition sera vérifiée par libxkbcommon
   Méthode d'installation : Legacy (système) [forcée]
   Le script va maintenant demander les droits administrateur pour copier les fichiers.

🚀 Exécution de l'installeur...
python ${LEGACY}

🖥️  Activation dans votre session de bureau...
python ${LEGACY}

✨ Installation terminée.
   Méthode      : Legacy (système) [forcée]
   Disposition  : fr+Ergopti_v2_2_1
   Fichiers     : ${at.system} (symbols/fr, types/extra, rules/evdev.*, sauvegardes .1)
   Journal      : ${log(at)}
   Déconnectez-vous puis reconnectez-vous (ou redémarrez) pour que la session recharge la disposition.
   En cas de problème : relancez ce script avec --diagnose et joignez sa sortie au rapport de bug.
`
		);
		assert.deepEqual(at.asked(), [
			[LEGACY, ...files(at, 'v2_2_1', 'Ergopti_v2_2_1'), '--skip-activation', '--force-xcompose'],
			[LEGACY, '--activate-only', '--layout-id', 'fr+Ergopti_v2_2_1']
		]);
	});
	check('a clean installation names its own files', () => {
		const at = plantXkb(cases);
		const run = at.run([...choose('v2_2_1', PLUS), '--installation-method', 'clean']);
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.ok(
			from(run, "Préparation de l'installation").startsWith(
				`Préparation de l'installation...\n   ⚠️  Méthode forcée via argument : Clean (extensions XKB) [forcée]\n   ✅ xkbcli`
			)
		);
		assert.ok(
			from(run, '✨').startsWith(
				`✨ Installation terminée.\n   Méthode      : Clean (extensions XKB) [forcée]\n   Disposition  : ergopti\n   Fichiers     : ${at.extensions}/ergopti\n`
			)
		);
		assert.deepEqual(at.asked(), [
			[
				CLEAN,
				...files(at, 'v2_2_1', 'Ergopti_v2_2_1_plus'),
				...['--variant', PLUS, '--skip-activation']
			],
			[CLEAN, '--activate-only', '--variant', PLUS]
		]);
	});
}

function partialPages() {
	check('the system folders are named when no other is given', () => {
		for (const [method, folder] of [
			['legacy', '/usr/share/X11/xkb (symbols/fr, types/extra, rules/evdev.*, sauvegardes .1)'],
			['clean', '/usr/share/xkeyboard-config.d/ergopti']
		]) {
			const at = plantXkb(cases);
			const none = { ERGOPTI_XKB_SYSTEM_ROOT: undefined, ERGOPTI_XKB_EXTENSIONS_ROOT: undefined };
			const run = at.run([...CHOSEN, '--installation-method', method], none);
			assert.ok(run.stdout.includes(`   Fichiers     : ${folder}\n`));
		}
	});
	check('--skip-activation writes the files and leaves the session alone', () => {
		const at = plantXkb(cases);
		const run = at.run([
			...CHOSEN,
			'--skip-activation',
			'--installation-method',
			'clean',
			'--offline'
		]);
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.equal(
			from(run, '✨'),
			`✨ Fichiers installés, activation non demandée.\n   Méthode      : Clean (extensions XKB) [forcée]\n   Disposition  : ergopti\n   Fichiers     : ${at.extensions}/ergopti\n`
		);
		assert.equal(at.asked().length, 1);
		assert.equal(at.elevated().length, 1);
	});
	check('--activate-only changes the session and asks for no right', () => {
		const at = plantXkb(cases);
		fs.rmSync(path.join(at.tools, 'xkbcli'));
		const run = at.run([
			...CHOSEN,
			'--activate-only',
			'--installation-method',
			'clean',
			'--offline'
		]);
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.deepEqual(at.asked(), [[CLEAN, '--activate-only', '--variant', 'ergopti']]);
		assert.deepEqual(at.elevated(), []);
		assert.ok(!run.stdout.includes('droits administrateur') && !run.stdout.includes('compilateur'));
	});
}

/** The two steps that may fail, each with its own words and status. */
function failures() {
	for (const [name, script, message, hint, asked] of [
		[
			'files that are refused stop before the session',
			'case "$*" in *--xkb*) exit 7 ;; esac',
			"L'installation des fichiers a échoué (voir les messages ci-dessus).",
			REPORT,
			1
		],
		[
			'an activation that fails is no success',
			'case "$*" in *--activate-only*) exit 7 ;; esac',
			"La vérification ou l'activation de la disposition a échoué (voir les messages ci-dessus).",
			`Les fichiers restent installés pour analyse. ${REPORT}`,
			2
		]
	])
		check(name, () => {
			const at = plantXkb(cases);
			at.hook('python3', script);
			const run = at.run(CHOSEN);
			assert.equal(run.status, 4);
			const log = path.join(at.temporary, 'ergopti-install.log');
			assert.equal(from(run, '❌'), `❌ ${message}\n   ${hint}\n   Journal complet : ${log}\n`);
			assert.equal(at.asked().length, asked);
			assert.deepEqual(
				fs.readdirSync(at.temporary),
				['ergopti-install.log'],
				'the rest is cleaned'
			);
		});
	check('a missing installer of the files is told', () => {
		const at = plantXkb(cases);
		fs.rmSync(path.join(at.folder, LEGACY));
		const run = at.run([...CHOSEN, '--installation-method', 'legacy']);
		assert.equal(run.status, 1);
		assert.ok(
			from(run, '❌').startsWith(
				`❌ Script d'installation introuvable : ${path.join(at.folder, LEGACY)}\n`
			)
		);
	});
	check('a layout without a name is refused by the legacy method', () => {
		const at = plantXkb(cases);
		const file = path.join(at.version('v2_2_1'), 'Ergopti_v2_2_1.xkb');
		fs.writeFileSync(file, 'xkb_symbols "" {};\n');
		const run = at.run([...CHOSEN, '--installation-method', 'legacy']);
		assert.equal(run.status, 1);
		assert.ok(
			from(run, '❌').startsWith(`❌ Erreur interne : section xkb_symbols illisible dans ${file}\n`)
		);
		assert.deepEqual(at.asked(), []);
	});
}

const WARNING =
	"   ⚠️  Aucun compilateur XKB (xkbcli) n'est installé : sans lui, l'installeur ne peut pas prouver que la disposition fonctionne.\n";
/** A machine without a compiler, of one distribution. */
const plantHost = (os) => {
	const at = plantXkb(cases);
	fs.rmSync(path.join(at.tools, 'xkbcli'));
	fs.writeFileSync(at.env.ERGOPTI_OS_RELEASE_FILE, os);
	return at;
};
const managers = (at) => at.elevated().filter(([program]) => program !== 'python3');

/** Without a compiler nothing proves that the layout works. */
function compilers() {
	const PACKAGES = {
		debian: ['libxkbcommon-tools', ['apt-get', 'install', '-y']],
		ubuntu: ['libxkbcommon-tools', ['apt-get', 'install', '-y']],
		fedora: ['libxkbcommon-utils', ['dnf', 'install', '-y']],
		rhel: ['libxkbcommon-utils', ['dnf', 'install', '-y']],
		centos: ['libxkbcommon-utils', ['dnf', 'install', '-y']],
		arch: ['libxkbcommon', ['pacman', '-S', '--noconfirm', '--needed']],
		suse: ['libxkbcommon-tools', ['zypper', '--non-interactive', 'install']],
		'opensuse-leap': ['libxkbcommon-tools', ['zypper', '--non-interactive', 'install']],
		alpine: ['libxkbcommon-tools', ['apk', 'add']],
		void: ['libxkbcommon', ['xbps-install', '-y']]
	};
	for (const [id, [packageName, words]] of Object.entries(PACKAGES))
		check(`${id} installs its own compiler`, () => {
			const at = plantHost(`ID="${id}"\n`);
			at.stub(words[0], 'exit 0');
			const run = at.run(CHOSEN);
			assert.equal(run.status, 0, run.stdout);
			assert.deepEqual(managers(at), [[...words, packageName]]);
			assert.ok(plain(run.stdout).includes(`${WARNING}   ✅ ${packageName} installé\n`));
		});
	check('a distribution made from another uses its packages', () => {
		const at = plantHost('ID=mine\nID_LIKE="other arch"\n');
		at.stub('pacman', 'exit 0');
		assert.equal(at.run(CHOSEN).status, 0);
		assert.equal(managers(at)[0][0], 'pacman');
	});
	check('an old list of packages is refreshed once', () => {
		const at = plantHost('ID=debian\n');
		at.stub('apt-get', '');
		at.hook('apt-get', 'exit 100', 1);
		const run = at.run(CHOSEN);
		assert.deepEqual(managers(at), [
			['apt-get', 'install', '-y', 'libxkbcommon-tools'],
			['apt-get', 'update'],
			['apt-get', 'install', '-y', 'libxkbcommon-tools']
		]);
		assert.ok(plain(run.stdout).includes('✅ libxkbcommon-tools installé\n'));
	});
	const FAILED =
		'   ⚠️  Installation de libxkbcommon-tools échouée : la disposition sera installée sans vérification.\n';
	for (const [name, call] of [
		['a list that cannot be refreshed', 2],
		['a package that fails twice', 3]
	])
		check(`${name} is told, and the layout installed`, () => {
			const at = plantHost('ID=debian\n');
			at.stub('apt-get', '');
			at.hook('apt-get', 'exit 100', 1);
			at.hook('apt-get', 'exit 100', call);
			const run = at.run(CHOSEN);
			assert.equal(run.status, 0);
			assert.equal(managers(at).length, call);
			assert.ok(plain(run.stdout).includes(WARNING + FAILED));
		});
	check('an unknown distribution is told, and the layout installed', () => {
		const at = plantHost('ID=mine\n');
		const run = at.run(CHOSEN);
		assert.equal(run.status, 0);
		assert.ok(
			plain(run.stdout).includes(
				`${WARNING}   ℹ️  Gestionnaire de paquets inconnu : la disposition sera installée sans vérification.\n`
			)
		);
		assert.deepEqual(managers(at), []);
	});
}

function compilerQuestions() {
	check('--offline installs no package, and says which', () => {
		const at = plantHost('ID=fedora\n');
		const run = at.run([...CHOSEN, '--offline']);
		assert.equal(run.status, 0);
		assert.ok(
			plain(run.stdout).includes(
				`${WARNING}   ℹ️  Sans vérification ; installez libxkbcommon-utils pour l'obtenir (--offline n'installe aucun paquet).\n`
			)
		);
		assert.deepEqual(managers(at), []);
	});
	for (const [method, enough] of [
		['legacy', true],
		['clean', false]
	])
		check(
			`the compiler of Xorg ${enough ? 'is enough' : 'is not enough'} for the ${method} method`,
			() => {
				const at = plantHost('ID=mine\n');
				at.stub('xkbcomp', 'exit 0');
				const run = at.run([...CHOSEN, '--installation-method', method]);
				assert.equal(run.status, 0);
				const line =
					'   ✅ xkbcomp disponible : la disposition sera vérifiée par le compilateur de Xorg\n';
				assert.equal(plain(run.stdout).includes(line), enough);
				assert.equal(plain(run.stdout).includes(WARNING), !enough);
			}
		);
	const QUESTION = '   Installer le paquet libxkbcommon-tools maintenant ? [O/n] ';
	for (const [answer, yes] of [
		['', true],
		['o', true],
		['OUI', true],
		['y', true],
		['yes', true],
		['n', false],
		['other', false]
	])
		check(`« ${answer} » in the terminal is ${yes ? 'yes' : 'no'}`, () => {
			const at = plantHost('ID=debian\n');
			at.stub('apt-get', 'exit 0');
			const run = at.typed([...CHOSEN.slice(1)], {}, `${answer}\n`);
			assert.equal(run.status, 0, run.stdout);
			assert.ok(plain(run.stdout).includes(QUESTION));
			assert.equal(managers(at).length, yes ? 1 : 0);
			const said = plain(run.stdout).includes(
				"   ℹ️  Sans vérification ; installez libxkbcommon-tools pour l'obtenir.\n"
			);
			assert.equal(said, !yes);
		});
}

/** The method, when nobody forced it. */
function methods() {
	for (const [name, script, installer, label] of [
		['clean', 'echo METHOD=clean', CLEAN, 'Clean (extensions XKB)'],
		['legacy', 'echo METHOD=legacy; exit 1', LEGACY, 'Legacy (système)'],
		['a word in a line', 'echo "xMETHOD=clean"; echo "METHOD=cleaner"', LEGACY, 'Legacy (système)'],
		['nothing', 'exit 3', LEGACY, 'Legacy (système)']
	])
		check(`a detector that says ${name} is followed`, () => {
			const at = plantXkb(cases);
			fs.writeFileSync(path.join(at.folder, 'detect_installation_method.sh'), `${script}\n`);
			const run = at.run(CHOSEN);
			assert.equal(run.status, 0, run.stdout);
			assert.equal(at.asked()[0][0], installer);
			assert.ok(plain(run.stdout).includes(`   Méthode d'installation : ${label}\n`));
		});
	const X11 =
		"⚠️  Session X11 détectée : Xorg ignore les répertoires d'extensions XKB, la méthode Clean n'y sera pas visible.\n";
	for (const [method, session, warned] of [
		['clean', 'x11', true],
		['clean', 'wayland', false],
		['clean', undefined, false],
		['legacy', 'x11', false]
	])
		check(`${method} forced in a session ${session} is ${warned ? '' : 'not '}warned about`, () => {
			const at = plantXkb(cases);
			const run = at.run([...CHOSEN, '--installation-method', method], {
				XDG_SESSION_TYPE: session
			});
			assert.equal(run.status, 0);
			assert.equal(plain(run.stdout).includes(X11), warned);
		});
}

try {
	pages();
	partialPages();
	failures();
	compilers();
	compilerQuestions();
	methods();
} finally {
	finish();
}
