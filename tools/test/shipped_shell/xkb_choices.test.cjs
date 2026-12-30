// tools/test/shipped_shell/xkb_choices.test.cjs

/**
 * ==============================================================================
 * MODULE: XKB Installation Choices
 * DESCRIPTION:
 * Which layout the XKB install.sh installs: the options it is given, the versions it
 * finds in its folder or its checkout, and the lists it shows in a terminal.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const {
	PATHS_ENV,
	CHOSEN,
	CLEAN,
	LEGACY,
	choose,
	files,
	from,
	plain,
	plantVersion,
	plantXkb
} = require('./lib/xkb_world.cjs');
const { LAYOUT_PLUS, PLUS } = require('./lib/product_names.cjs');

linuxOnly('XKB Installation Choices');

const cases = openCases('xkb installation choices');
const { check, plant, finish } = cases;

const refused = (name, arrange, message, args = CHOSEN) =>
	check(name, () => {
		const at = plantXkb(cases);
		arrange(at);
		const run = at.run(args);
		assert.equal(run.status, 1);
		assert.ok(from(run, '❌').startsWith(`❌ ${message}\n`), run.stdout);
		assert.deepEqual([at.asked(), at.elevated()], [[], []]);
	});

/** Which files a choice names. */
function choices() {
	const takes = (name, args, file, arrange = () => {}) =>
		check(name, () => {
			const at = plantXkb(cases);
			arrange(at);
			const run = at.run(args);
			assert.equal(run.status, 0, run.stdout);
			assert.equal(path.basename(at.asked()[0][2]), `${file}.xkb`);
			assert.ok(plain(run.stdout).includes(`   ➡️  Fichier : ${file}.xkb\n`));
		});
	takes('the standard form', CHOSEN, 'Ergopti_v2_2_1');
	takes('the plus variant', choose('v2_2_1', PLUS), 'Ergopti_v2_2_1_plus');
	takes('the ANSI form', [...CHOSEN, '--ansi'], 'Ergopti_v2_2_1_ansi');
	takes(
		'the ANSI form of the plus variant',
		[...choose('v2_9_0', PLUS), '--ansi'],
		'Ergopti_v2_9_0_plus_ansi'
	);
	takes('a name in capitals', CHOSEN, 'ERGOPTI_V2_2_1', (at) =>
		fs.renameSync(
			path.join(at.version('v2_2_1'), 'Ergopti_v2_2_1.xkb'),
			path.join(at.version('v2_2_1'), 'ERGOPTI_V2_2_1.xkb')
		)
	);
	const only = (forms) => (at) => {
		fs.rmSync(at.version('v2_2_1'), { recursive: true });
		plantVersion(plant, at.root, 'v2_2_1', forms);
	};
	check('an unknown version is refused with those that exist, newest first', () => {
		const at = plantXkb(cases);
		const run = at.run(choose('v9_9_9'));
		assert.equal(run.status, 1);
		assert.equal(
			from(run, '❌'),
			'❌ Version inconnue sur main : v9_9_9\nVersions disponibles :\n  v2_10_0\n  v2_9_0\n  v2_2_1\n'
		);
	});
	refused(
		'a version of the ++ variant alone holds nothing to install',
		only(['_plus_plus']),
		'Aucun fichier .xkb installable trouvé dans cette version.'
	);
	refused(
		'a version of ANSI files alone holds nothing to install',
		only(['_ansi']),
		'Aucun fichier .xkb installable trouvé dans cette version.'
	);
	refused(
		'a variant that is not there is refused',
		only(['']),
		`Variante indisponible dans cette version : ${PLUS}`,
		choose('v2_2_1', PLUS)
	);
	refused(
		'the standard variant that is not there too',
		only(['_plus']),
		'Variante indisponible dans cette version : ergopti'
	);
	refused(
		'a form that is not there is refused',
		only(['']),
		'Erreur interne : fichier de disposition introuvable pour cette variante/forme.',
		[...CHOSEN, '--ansi']
	);
	refused(
		'a version without its types is refused',
		(at) => fs.rmSync(path.join(at.version('v2_2_1'), 'xkb_types.txt')),
		'Erreur interne : fichier de types introuvable (xkb_types.txt).'
	);
}

function choiceSources() {
	check('a layout without its compose file is installed without', () => {
		const at = plantXkb(cases);
		fs.rmSync(path.join(at.version('v2_2_1'), 'Ergopti_v2_2_1.XCompose'));
		const run = at.run(CHOSEN);
		assert.equal(run.status, 0);
		assert.ok(plain(run.stdout).includes('   ➡️  XCompose : non trouvé pour ce fichier\n'));
		assert.deepEqual(at.asked()[0], [
			LEGACY,
			...files(at, 'v2_2_1', 'Ergopti_v2_2_1').slice(0, 4),
			'--skip-activation'
		]);
	});
	check('the versions of a checkout are found through its paths', () => {
		const at = plantXkb(cases);
		const checkout = path.join(at.base, 'checkout');
		fs.mkdirSync(path.join(checkout, 'code'), { recursive: true });
		fs.renameSync(at.folder, path.join(checkout, 'code', 'installer'));
		fs.renameSync(at.root, path.join(checkout, 'layouts'));
		plant(
			path.join(checkout, PATHS_ENV),
			'P_ERGOPTI_LINUX=layouts\nP_ERGOPTI_LINUX_XKB_INSTALLATION=elsewhere\n'
		);
		at.script = path.join(checkout, 'code', 'installer', 'install.sh');
		const run = at.run([...CHOSEN, '--offline']);
		assert.equal(run.status, 0, run.stderr);
		assert.ok(
			plain(run.stdout).includes(`Analyse des fichiers locaux dans : ${checkout}/layouts\n`)
		);
		assert.equal(at.asked()[0][2], path.join(checkout, 'layouts/v2_2_1/Ergopti_v2_2_1.xkb'));
	});
	for (const [name, paths] of [
		['whose paths name no layout', 'P_ERGOPTI_LINUX=absent\nP_ERGOPTI_LINUX_XKB_INSTALLATION=x\n'],
		['whose paths are incomplete', 'P_ERGOPTI_LINUX=layouts\n']
	])
		check(`a checkout ${name} is not a local copy`, () => {
			const at = plantXkb(cases);
			const checkout = path.join(at.base, 'checkout');
			fs.mkdirSync(checkout);
			fs.renameSync(at.folder, path.join(checkout, 'installer'));
			fs.renameSync(at.root, path.join(checkout, 'layouts'));
			plant(path.join(checkout, PATHS_ENV), paths);
			at.script = path.join(checkout, 'installer', 'install.sh');
			const run = at.run([...CHOSEN, '--offline']);
			assert.equal(run.status, 1);
			assert.ok(run.stderr.includes('--offline'));
			assert.deepEqual(at.asked(), []);
		});
	check('a copy without its detector is not a local copy', () => {
		const at = plantXkb(cases);
		fs.rmSync(path.join(at.folder, 'detect_installation_method.sh'));
		assert.equal(at.run([...CHOSEN, '--offline']).status, 1);
	});
}

/** In a terminal the user picks from two lists. */
function questions() {
	check('the newest version is first in the list, each choice in its own', () => {
		const at = plantXkb(cases);
		const run = at.typed(['--installation-method', 'clean'], { FZF_PICK: '2' });
		assert.equal(run.status, 0, run.stdout);
		const list = (call) => fs.readFileSync(`${at.env.FZF_LIST}.${call}`, 'utf8');
		assert.equal(list(1), 'v2.10.0\nv2.9.0\nv2.2.1\n');
		assert.equal(list(2), `1. Ergopti (standard)\n2. ${LAYOUT_PLUS} (à utiliser avec Espanso)\n`);
		const WINDOW = ['--height=12', '--layout=reverse', '--border', '--inline-info'];
		assert.deepEqual(at.calls('fzf'), [
			[
				...WINDOW,
				'--prompt=Version > ',
				'--header=Sélectionnez la version du layout (Entrée = plus récente en haut)'
			],
			[
				...WINDOW,
				'--prompt=Variante > ',
				`--header=Sélectionnez la variante (${LAYOUT_PLUS}+ n'est plus proposé)`
			]
		]);
		assert.ok(plain(run.stdout).includes('✅ Fzf est déjà installé sur le système\n'));
		assert.ok(plain(run.stdout).includes('➡️  Version choisie : v2.9.0\n'));
		assert.deepEqual(at.asked()[0].slice(0, 3), [
			CLEAN,
			...files(at, 'v2_9_0', 'Ergopti_v2_9_0_plus').slice(0, 2)
		]);
		assert.ok(!at.asked()[0].includes('--force-xcompose'));
	});
	check('a legacy installation in a terminal does not force the compose file', () => {
		const at = plantXkb(cases);
		assert.equal(at.typed(['--installation-method', 'legacy'], { FZF_PICK: '1' }).status, 0);
		assert.equal(at.asked()[0].at(-1), '--skip-activation');
	});
	check('a list without a choice ends without a change', () => {
		for (const args of [[], ['--version', 'v2_2_1']]) {
			const at = plantXkb(cases);
			const run = at.typed(args);
			assert.equal(run.status, 0, run.stdout);
			assert.ok(run.stdout.endsWith('\nAnnulé.\n'));
			assert.deepEqual([at.asked(), at.calls('fzf').length], [[], 1]);
		}
	});
	check('a tool of the lists that fails is a list without a choice', () => {
		const at = plantXkb(cases);
		at.stub('fzf', 'exit 130');
		assert.equal(at.typed([]).status, 0);
	});
	check('a sort that knows no version still puts the newest first', () => {
		const at = plantXkb(cases);
		at.stub('sort', 'case "$*" in *V*) exit 2 ;; esac; exec sort "$@"');
		at.typed([], { FZF_PICK: '1' });
		assert.equal(fs.readFileSync(`${at.env.FZF_LIST}.1`, 'utf8'), 'v2.10.0\nv2.9.0\nv2.2.1\n');
	});
	check('the options of the user’s own lists are left aside', () => {
		const at = plantXkb(cases);
		at.hook('fzf', `echo "\${FZF_DEFAULT_OPTS-none}" >> '${at.base}/options'`);
		at.typed([], { FZF_PICK: '1', FZF_DEFAULT_OPTS: '--multi' });
		assert.equal(fs.readFileSync(path.join(at.base, 'options'), 'utf8'), 'none\nnone\n');
	});
}

function listTools() {
	/** A machine without the tool of the lists, which is then built for this run. */
	const plantWithout = () => {
		const at = plantXkb(cases);
		fs.renameSync(path.join(at.tools, 'fzf'), path.join(at.base, 'fzf'));
		at.stub('sleep', 'exit 0');
		plant(
			path.join(at.base, 'fzf-install'),
			`#!/bin/bash\nprintf '%s|' "$@" > '${at.base}/built'\n/usr/bin/cp '${at.base}/fzf' "\${0%/*}/bin/fzf"\n`,
			0o755
		);
		at.stub('git', `mkdir -p "\${@: -1}/bin"; cp '${at.base}/fzf-install' "\${@: -1}/install"`);
		return at;
	};
	check('the tool of the lists is built for this run alone', () => {
		const at = plantWithout();
		const run = at.typed([], { FZF_PICK: '1' });
		assert.equal(run.status, 0, run.stdout);
		assert.deepEqual(
			at.calls('git').map((call) => call.slice(0, 4)),
			[['clone', '--depth', '1', 'https://github.com/junegunn/fzf.git']]
		);
		assert.equal(
			fs.readFileSync(path.join(at.base, 'built'), 'utf8'),
			'--bin|--no-update-rc|--no-key-bindings|--no-completion|'
		);
		assert.ok(
			plain(run.stdout).includes(
				"\nVérification de la disponibilité de fzf...\n   ⚠️  Fzf non trouvé. Lancement de l'installation locale de fzf...\n      Téléchargement de fzf...\n         ✅ Code source récupéré\n      Compilation de fzf...\n         ✅ Binaire généré et prêt\n\nMode local détecté"
			)
		);
		assert.equal(at.calls('fzf').length, 2);
		assert.deepEqual(fs.readdirSync(at.temporary), ['ergopti-install.log']);
	});
	check('a download is tried three times, then told with its reason', () => {
		const at = plantWithout();
		at.stub('git', 'echo no route >&2; exit 1');
		const run = at.typed([]);
		assert.equal(run.status, 1);
		assert.equal(at.calls('git').length, 3);
		assert.deepEqual(at.calls('sleep'), [['2'], ['2']]);
		const again = (time) =>
			`            ⚠️  Trop long ou échec (essai ${time}/3). Nouvelle tentative...\n`;
		assert.ok(plain(run.stdout).includes(again(1)) && plain(run.stdout).includes(again(2)));
		assert.ok(!plain(run.stdout).includes(again(3)));
		assert.ok(
			plain(run.stdout).includes(
				"         ❌ Échec de l'opération\n         Détails de l'erreur :\n            no route\n"
			)
		);
		assert.ok(
			plain(run.stdout).endsWith(`         Journal complet : ${at.temporary}/ergopti-install.log\n`)
		);
	});
	check('a download that works the second time is enough', () => {
		const at = plantWithout();
		at.hook('git', 'exit 1', 1);
		assert.equal(at.typed([], { FZF_PICK: '1' }).status, 0);
		assert.equal(at.calls('git').length, 2);
	});
}

try {
	choices();
	choiceSources();
	questions();
	listTools();
} finally {
	finish();
}
