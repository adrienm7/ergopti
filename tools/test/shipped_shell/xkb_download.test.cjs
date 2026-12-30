// tools/test/shipped_shell/xkb_download.test.cjs

/**
 * ==============================================================================
 * MODULE: XKB Download, Diagnostic And Removal
 * DESCRIPTION:
 * install.sh of the XKB layout run alone, as the one line of the site does: what
 * it downloads and nothing more. Then its two other uses, a diagnostic that
 * changes nothing and a removal that finds by itself how the layout was
 * installed, or refuses to guess.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { plain, plantXkb } = require('./lib/xkb_world.cjs');

linuxOnly('XKB Download');

const cases = openCases('xkb download, diagnostic and removal');
const { check, plant, finish } = cases;
const CHOSEN = ['--yes', '--version', 'v2_2_1', '--variant', 'ergopti'];
const LEGACY = 'xkb_files_installer_legacy.py';
const CLEAN = 'xkb_files_installer_clean.py';
const REMOTE = { remote: true };
const log = (at) => path.join(at.temporary, 'ergopti-install.log');

function downloads() {
	check('only the installer and the chosen files are downloaded, then removed', () => {
		const at = plantXkb(cases, REMOTE);
		at.hook(
			'python3',
			`case "$*" in *--xkb*) (cd "\${2%/*}/../.." && find . -name .git -prune -o -type f -print | sort) > '${at.base}/tree' ;; esac`
		);
		const run = at.run(CHOSEN, { BRANCH: 'dev' });
		assert.deepEqual([run.status, run.stderr], [0, '']);
		const files = fs.readFileSync(path.join(at.base, 'tree'), 'utf8').trim().split('\n');
		assert.deepEqual(files, [
			'./code/installer/detect_installation_method.sh',
			'./code/installer/install.sh',
			`./code/installer/xkb_diagnose.py`,
			`./code/installer/${CLEAN}`,
			`./code/installer/${LEGACY}`,
			'./layouts/linux/v2_2_1/Ergopti_v2_2_1.XCompose',
			'./layouts/linux/v2_2_1/Ergopti_v2_2_1.xkb',
			'./layouts/linux/v2_2_1/xkb_types.txt',
			'./tools/lib/_generated/paths.env'
		]);
		assert.deepEqual(fs.readdirSync(at.temporary), ['ergopti-install.log']);
		const page = plain(run.stdout);
		const between = (first, last) => page.slice(page.indexOf(first), page.indexOf(last));
		assert.equal(
			between('Vérification des', '\n   Sélection'),
			`Vérification des dépendances...
   Vérification de git...
      ✅ git disponible
   ✅ Python 3.11.2 (${at.tools}/python3)

Connexion au dépôt distant (dev)...
   Récupération de la liste des fichiers...
      ✅ Métadonnées synchronisées
   Lecture des chemins du dépôt...
      ✅ Chemins lus
   Téléchargement de l'installeur...
      ✅ Installeur récupéré
`
		);
		assert.equal(
			between('Téléchargement ciblé', '\nPréparation'),
			`Téléchargement ciblé...
   Téléchargement des fichiers...
      ✅ Fichiers récupérés
`
		);
	});
	check('a repository of an old Git is asked for its files the way it accepts', () => {
		const at = plantXkb(cases, REMOTE);
		assert.equal(at.run(CHOSEN).status, 0);
		const calls = at.calls('git').map((call) => call.join(' '));
		assert.deepEqual(calls.slice(1, 5), [
			'remote add origin https://github.com/adrienm7/ergopti.git',
			'config core.repositoryformatversion 1',
			'config extensions.partialClone origin',
			'fetch --depth 1 --filter=blob:none origin main'
		]);
	});
	check('a layout without its compose file is downloaded without', () => {
		const at = plantXkb(cases, REMOTE);
		at.hook('git', 'case "$*" in *v2_2_1) git "$@" | grep -v XCompose; exit 0 ;; esac');
		const run = at.run(CHOSEN);
		assert.equal(run.status, 0, run.stdout);
		assert.ok(!at.asked()[0].includes('--xcompose'));
	});
	check('the versions of the repository are listed', () => {
		const at = plantXkb(cases, REMOTE);
		const run = at.run(['--yes', '--version', 'v9', '--variant', 'ergopti']);
		assert.equal(run.status, 1);
		assert.ok(plain(run.stdout).endsWith('Versions disponibles :\n  v2_10_0\n  v2_2_1\n'));
	});
}

function downloadFailures() {
	const stopped = (name, arrange, said, status = 1) =>
		check(name, () => {
			const at = plantXkb(cases, REMOTE);
			const env = arrange(at);
			const run = at.run(CHOSEN, env);
			assert.equal(run.status, status, run.stdout);
			assert.ok(plain(run.stdout).includes(said), run.stdout);
			assert.deepEqual([at.asked(), at.elevated()], [[], []]);
		});
	stopped(
		'a branch that does not exist is told with the reason of Git',
		() => ({ BRANCH: 'absent' }),
		"   Récupération de la liste des fichiers...\n      ❌ Échec de l'opération\n      Détails de l'erreur :\n         fatal: couldn't find remote ref absent\n"
	);
	stopped(
		'a branch without the paths is told',
		(at) =>
			at.hook(
				'git',
				'case "$1" in checkout) git "$@"; echo "P_ERGOPTI_LINUX=x" > tools/lib/_generated/paths.env; exit 0 ;; esac',
				undefined
			),
		"❌ La branche main ne nomme pas les dossiers de l'installeur (tools/lib/_generated/paths.env).\n"
	);
	stopped(
		'a branch without a version is told',
		(at) => at.hook('git', 'case "$1 $2" in "ls-tree -d") echo other; exit 0 ;; esac'),
		'❌ Aucune version trouvée dans la branche main.\n'
	);
	for (const [name, call, line] of [
		['the paths', 1, 'Lecture des chemins du dépôt'],
		['the installer', 2, "Téléchargement de l'installeur"],
		['the files', 3, 'Téléchargement des fichiers']
	])
		stopped(
			`a download of ${name} that fails is told`,
			(at) =>
				at.hook(
					'git',
					`[ "$1" != checkout ] || { printf . >> '${at.base}/checkouts'; [ "$(stat -c %s '${at.base}/checkouts')" != ${call} ] || { echo lost; exit 1; }; }`
				),
			`   ${line}...\n      ❌ Échec de l'opération\n      Détails de l'erreur :\n         lost\n`
		);
	for (const step of ['init', 'remote', 'config'])
		check(`a repository that cannot be prepared (${step}) stops, and says where`, () => {
			const at = plantXkb(cases, REMOTE);
			at.hook('git', `[ "$1" != ${step} ] || { echo noise; echo noise >&2; exit 9; }`);
			const run = at.run(CHOSEN);
			assert.equal(run.status, 9);
			assert.match(
				plain(run.stdout),
				new RegExp(`arrêté \\(code 9\\) à la ligne \\d+ : git ${step}`)
			);
			assert.ok(!run.stdout.includes('noise'));
		});
	check('without Git the package manager brings it', () => {
		const at = plantXkb(cases, REMOTE);
		fs.renameSync(path.join(at.tools, 'git'), path.join(at.base, 'git'));
		at.stub('apt-get', `mv '${at.base}/git' '${at.tools}/git'`);
		const run = at.run(CHOSEN);
		assert.equal(run.status, 0, run.stdout);
		assert.deepEqual(at.elevated()[0], ['apt-get', 'install', '-y', 'git']);
		assert.ok(
			plain(run.stdout).includes("   Git non trouvé. Tentative d'installation automatique...\n")
		);
	});
}

function withoutGit() {
	check('without Git nor a package manager the user is told', () => {
		const at = plantXkb(cases, REMOTE);
		fs.rmSync(path.join(at.tools, 'git'));
		fs.writeFileSync(at.env.ERGOPTI_OS_RELEASE_FILE, 'ID=mine\n');
		const run = at.run(CHOSEN);
		assert.equal(run.status, 1);
		assert.ok(
			plain(run.stdout).includes(
				"   ⚠️  Installation automatique de git impossible : installez-le puis relancez.\n   Vérification de git...\n      ❌ Échec de l'opération\n"
			)
		);
	});
	check('a local copy needs no Git', () => {
		const at = plantXkb(cases);
		const run = at.run(CHOSEN);
		assert.equal(run.status, 0);
		assert.ok(!run.stdout.includes('git'));
	});
	check('the script piped into Bash downloads the rest', () => {
		const at = plantXkb(cases, REMOTE);
		const { spawnSync } = require('node:child_process');
		const run = spawnSync('/bin/bash', ['-s', '--', ...CHOSEN], {
			cwd: at.base,
			encoding: 'utf8',
			env: at.env,
			input: fs.readFileSync(at.script, 'utf8')
		});
		assert.equal(run.status, 0, run.stderr);
		assert.equal(at.asked().length, 2);
	});
}

function diagnostics() {
	for (const options of [{}, REMOTE])
		check(
			`a diagnostic ${options.remote ? 'of a download ' : ''}runs without a right, a question or a terminal`,
			() => {
				const at = plantXkb(cases, options);
				const run = at.run(['--diagnose']);
				assert.deepEqual([run.status, run.stderr], [0, '']);
				assert.deepEqual(at.asked(), [['xkb_diagnose.py']]);
				assert.deepEqual([at.elevated(), at.calls('fzf')], [[], []]);
				const page = plain(run.stdout);
				assert.equal(
					page.slice(page.indexOf('\nDiagnostic')),
					`\nDiagnostic...\npython xkb_diagnose.py\n\nRapport également enregistré dans ${log(at)}\n`
				);
			}
		);
	check('a diagnostic without a copy names none', () => {
		const at = plantXkb(cases);
		const run = at.run(['--diagnose'], { PKEXEC_UID: '1000' });
		assert.equal(run.status, 0);
		assert.ok(!run.stdout.includes('Rapport'));
	});
	check('a diagnostic that fails is told by its status', () => {
		const at = plantXkb(cases);
		at.hook('python3', 'case "$*" in *diagnose*) exit 6 ;; esac');
		assert.equal(at.run(['--diagnose']).status, 6);
	});
}

const REMOVE = ['--uninstall', '--yes'];
const steps = {
	legacy: ["Retrait de l'installation Legacy", 'Installation Legacy retirée', LEGACY],
	clean: ['Retrait du paquet Clean', 'Paquet Clean retiré', CLEAN]
};
const part = (run) => plain(run.stdout).slice(plain(run.stdout).indexOf('\nDésinstallation...'));
/** Plants what each method leaves. */
const TRACES = {
	fr: (at) => backed(at, 'symbols/fr'),
	extra: (at) => backed(at, 'types/extra'),
	lst: (at) => backed(at, 'rules/evdev.lst'),
	xml: (at) => backed(at, 'rules/evdev.xml')
};
const backed = (at, name, backup = `${name}.1`) => {
	plant(path.join(at.system, name), 'x ERGOPTI x\n');
	plant(path.join(at.system, backup));
	return `${at.system}/${name} (+ sauvegarde)`;
};
const inferred = (name, arrange, method) =>
	check(name, () => {
		const at = plantXkb(cases);
		const evidence = arrange(at);
		const run = at.run(REMOVE);
		assert.equal(run.status, 0, run.stdout);
		assert.equal(at.asked()[0][0], steps[method][2]);
		const [clean, legacy] = method === 'clean' ? [evidence, 'aucun'] : ['aucun', evidence];
		assert.ok(
			part(run).startsWith(
				`\nDésinstallation...\n   Artefacts Clean  : ${clean}\n   Artefacts Legacy : ${legacy}\n`
			),
			part(run)
		);
	});
const inherited = (at, name) => {
	plant(path.join(at.system, name));
	return `${at.system}/${name.split('/')[0]}/*ergopti* (lien hérité)`;
};
const rule = (text) => (at) => {
	plant(path.join(at.system, 'rules/evdev'), text);
	return `${at.system}/rules/evdev (règle héritée)`;
};
const compose = (at) => {
	plant(path.join(at.home, '.XCompose'), '# mine\n# Ergopti managed XCompose\n');
	return `${at.home}/.XCompose (inclusion)`;
};
const folder = (at) => {
	fs.mkdirSync(path.join(at.extensions, 'ergopti'));
	return `${at.extensions}/ergopti`;
};
const linked = (at) => {
	fs.mkdirSync(path.join(at.system, 'types'), { recursive: true });
	fs.symlinkSync('nowhere', path.join(at.system, 'types', 'Ergopti_link'));
	return `${at.system}/types/*ergopti* (lien hérité)`;
};
const REQUIRED = '❌ --uninstall requiert --installation-method clean|legacy';
const guessed = (name, arrange, why) =>
	check(name, () => {
		const at = plantXkb(cases);
		arrange(at);
		const run = at.run(REMOVE);
		assert.equal(run.status, 1);
		assert.ok(plain(run.stdout).includes(`${REQUIRED} (${why})\nUsage : `), run.stdout);
		assert.deepEqual([at.asked(), at.elevated()], [[], []]);
	});
const NONE = 'aucune installation Ergopti détectée';

function removals() {
	const DONE =
		'\nDésinstallation terminée. Redémarrez la session pour retrouver votre disposition précédente.\n';
	for (const [method, [step, done, installer]] of Object.entries(steps)) {
		check(`the ${method} installation leaves the session first, then the files as root`, () => {
			const at = plantXkb(cases);
			const run = at.run([...REMOVE, '--installation-method', method]);
			assert.deepEqual([run.status, run.stderr], [0, '']);
			assert.deepEqual(at.asked(), [
				[installer, '--deactivate-only'],
				[installer, '--uninstall', '--skip-activation']
			]);
			assert.deepEqual(at.elevated(), [
				['python3', '-B', path.join(at.folder, installer), '--uninstall', '--skip-activation']
			]);
			assert.equal(
				part(run),
				`\nDésinstallation...\npython ${installer}\n   ${step}...\n      ✅ ${done}\n${DONE}`
			);
			assert.deepEqual(at.calls('fzf'), []);
		});
		check(`a ${method} removal root refuses is no success`, () => {
			const at = plantXkb(cases);
			at.hook(
				'python3',
				'case "$*" in *--uninstall*) echo "first line"; echo second >&2; exit 5 ;; esac'
			);
			const run = at.run([...REMOVE, '--installation-method', method]);
			assert.equal(run.status, 1);
			assert.ok(
				part(run).endsWith(
					`   ${step}...\n      ❌ Échec de l'opération\n      Détails de l'erreur :\n         first line\n         second\n      Journal complet : ${log(at)}\n`
				),
				part(run)
			);
		});
		check(`a ${method} session that cannot be left keeps its files`, () => {
			const at = plantXkb(cases);
			at.hook('python3', 'case "$*" in *--deactivate-only*) exit 5 ;; esac');
			assert.equal(at.run([...REMOVE, '--installation-method', method]).status, 5);
			assert.deepEqual(at.elevated(), []);
		});
	}
	for (const [key, make] of Object.entries(TRACES))
		inferred(`a changed ${key} with its copy is a legacy installation`, make, 'legacy');
	inferred(
		'every trace of the legacy method is named',
		(at) =>
			Object.values(TRACES)
				.map((make) => make(at))
				.join(', '),
		'legacy'
	);
	inferred('the folder of the layout is a clean installation', folder, 'clean');
	inferred(
		'a file of the layout among the symbols too',
		(at) => inherited(at, 'symbols/my_ERGOPTI_x'),
		'clean'
	);
	inferred('a link of the layout among the types too', linked, 'clean');
	inferred('a rule that names it on its left too', rule('  Ergopti = pc\n'), 'clean');
	inferred('a rule that names it on its right too', rule('  * = ergopti\n'), 'clean');
	inferred('the line of its compose file too', compose, 'clean');
	inferred(
		'every trace of the clean method is named',
		(at) =>
			[
				folder(at),
				inherited(at, 'symbols/ergopti'),
				linked(at),
				rule('ergopti = x\n')(at),
				compose(at)
			].join(', '),
		'clean'
	);
}

function removalSearches() {
	check('many files of the layout are found on every system', () => {
		const at = plantXkb(cases);
		for (let index = 0; index < 200; index++)
			plant(path.join(at.system, 'symbols', `ergopti_${index}`));
		assert.equal(at.run(REMOVE).status, 0);
	});
	check('the compose file of the account is looked at when no other is named', () => {
		const at = plantXkb(cases);
		compose(at);
		assert.equal(at.run(REMOVE, { ERGOPTI_XKB_USER_HOME: undefined }).status, 0);
		const other = plantXkb(cases);
		const run = other.run(REMOVE, { ERGOPTI_XKB_USER_HOME: undefined, HOME: undefined });
		assert.ok(plain(run.stdout).includes('Artefacts Clean  : aucun\n'), run.stdout);
	});
	guessed(
		'traces of both methods are not guessed',
		(at) => {
			TRACES.fr(at);
			folder(at);
		},
		'les deux méthodes ont laissé des fichiers'
	);
	guessed('nothing installed is told', () => {}, NONE);
	guessed(
		'a changed file without its copy is no proof',
		(at) => plant(path.join(at.system, 'symbols/fr'), 'ergopti\n'),
		NONE
	);
	guessed(
		'a copy without a number is no proof',
		(at) => backed(at, 'symbols/fr', 'symbols/fr.1x'),
		NONE
	);
	guessed(
		'a copy of a file that names nothing is no proof',
		(at) => {
			backed(at, 'symbols/fr');
			plant(path.join(at.system, 'symbols/fr'), 'other\n');
		},
		NONE
	);
	guessed(
		'a folder of that name among the symbols is no proof',
		(at) => fs.mkdirSync(path.join(at.system, 'symbols', 'ergopti'), { recursive: true }),
		NONE
	);
	guessed(
		'a file deeper than the symbols is no proof',
		(at) => plant(path.join(at.system, 'symbols', 'deep', 'ergopti')),
		NONE
	);
	guessed('a rule that only speaks of it is no proof', rule('// ergopti\n'), NONE);
	guessed(
		'a compose file that only speaks of it is no proof',
		(at) => plant(path.join(at.home, '.XCompose'), '# Ergopti managed XCompose too\n'),
		NONE
	);
	check('the second copy is a copy too', () => {
		const at = plantXkb(cases);
		backed(at, 'symbols/fr', 'symbols/fr.12');
		plant(path.join(at.system, 'symbols/fr.0x'));
		assert.equal(at.run(REMOVE).status, 0);
	});
	check('a removal in a terminal asks for no list', () => {
		const at = plantXkb(cases);
		TRACES.fr(at);
		assert.equal(at.typed(['--uninstall']).status, 0);
		assert.deepEqual(at.calls('fzf'), []);
	});
}

try {
	downloads();
	downloadFailures();
	withoutGit();
	diagnostics();
	removals();
	removalSearches();
} finally {
	finish();
}
