// tools/test/shipped_shell/xkb_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: XKB Installation Edges
 * DESCRIPTION:
 * The XKB install.sh stopped by a signal, which used to end with success, asked
 * for an answer without a terminal, or given a layout without a name. Then what it
 * takes from its environment, from the system and from a repository.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { quote } = require('./lib/moved_script.cjs');
const { CHOSEN, LEGACY, PATHS_ENV, from, plain, plantXkb } = require('./lib/xkb_world.cjs');

linuxOnly('XKB Installation Edges');

const cases = openCases('xkb installation edges');
const { check, plant, finish } = cases;
const REMOTE = { remote: true };
const FORCED = [...CHOSEN, '--installation-method', 'legacy'];

/** How a run ends when it does not end by itself. */
function endings() {
	for (const [signal, status] of [
		['HUP', 129],
		['INT', 130],
		['TERM', 143]
	])
		check(`an installation stopped by ${signal} does not end with success`, () => {
			const at = plantXkb(cases);
			at.hook('python3', `[ "$1" != -B ] || kill -${signal} "$PPID"`);
			const run = at.run(CHOSEN);
			assert.equal(run.status, status, run.stdout);
			assert.deepEqual(fs.readdirSync(at.temporary), ['ergopti-install.log'], 'its folder goes');
			assert.equal(at.asked().length, 1, 'nothing is started after it');
		});
	check('a layout without its symbols is named', () => {
		const at = plantXkb(cases);
		const file = path.join(at.version('v2_2_1'), 'Ergopti_v2_2_1.xkb');
		fs.writeFileSync(file, 'nothing\n');
		const run = at.run(FORCED);
		assert.equal(run.status, 1);
		assert.ok(
			from(run, '❌').startsWith(
				`❌ Erreur interne : section xkb_symbols illisible dans ${file}\n`
			),
			run.stdout
		);
	});
	check('a question without a terminal to answer in is answered no, without an error', () => {
		const at = plantXkb(cases);
		fs.rmSync(path.join(at.tools, 'xkbcli'));
		const args = ['--version', 'v2_2_1', '--variant', 'ergopti', '--installation-method', 'clean'];
		// Not through a stand-in: one gives its program the real PATH of the machine.
		const command = ['/usr/bin/setsid', '-w', bashExecutable(), at.script, ...args]
			.map(quote)
			.join(' ');
		const run = spawnSync('/usr/bin/script', ['-qec', command, '/dev/null'], {
			cwd: at.base,
			encoding: 'utf8',
			env: at.env
		});
		const said = plain(run.stdout.replaceAll('\r\n', '\n'));
		assert.equal(run.status, 0, said);
		assert.ok(!said.includes('/dev/tty'), said);
		assert.ok(said.includes("Sans vérification ; installez libxkbcommon-tools pour l'obtenir.\n"));
	});
	check('the copy of the run is whole when the installer ends', () => {
		const at = plantXkb(cases);
		at.stub('tee', 'cat > "$2.part"; sleep 1; mv "$2.part" "$2"');
		fs.symlinkSync('/usr/bin/mv', path.join(at.programs, 'mv'));
		const run = spawnSync(bashExecutable(), [at.script, ...CHOSEN], {
			cwd: at.base,
			env: at.env,
			stdio: 'ignore'
		});
		assert.equal(run.status, 0);
		const log = fs.readFileSync(path.join(at.temporary, 'ergopti-install.log'), 'utf8');
		assert.ok(log.includes('Installation terminée'), log);
	});
}

/** What it knows of the system. */
function systems() {
	check('the version of the system is read where the system keeps it', () => {
		const at = plantXkb(cases);
		plant(path.join(at.base, 'own-os-release'), 'ID=nixos\n');
		const run = at.run(CHOSEN, { ERGOPTI_OS_RELEASE_FILE: undefined });
		assert.equal(run.status, 1);
		assert.ok(plain(run.stdout).includes('NixOS détecté'), run.stdout);
	});
	check('a system is not read from a file of the same name on the PATH', () => {
		const at = plantXkb(cases);
		plant(path.join(at.tools, 'own-release'), 'ID=nixos\n');
		const run = at.run(CHOSEN, { ERGOPTI_OS_RELEASE_FILE: 'own-release' });
		assert.equal(run.status, 0, run.stdout);
	});
	check('a version nobody may read stops where it is read', () => {
		const at = plantXkb(cases);
		fs.chmodSync(at.version('v2_2_1'), 0);
		const run = at.run(CHOSEN);
		fs.chmodSync(at.version('v2_2_1'), 0o755);
		assert.equal(run.status, 1);
		assert.ok(run.stdout.includes('arrêté'), run.stdout);
		assert.ok(!run.stdout.includes('Aucun fichier .xkb installable'), run.stdout);
	});
	check('a system that says nothing of itself is not taken for an error', () => {
		const at = plantXkb(cases);
		fs.rmSync(at.env.ERGOPTI_OS_RELEASE_FILE);
		fs.rmSync(path.join(at.base, 'mounts'));
		const run = at.run(CHOSEN);
		assert.equal(run.status, 0);
		for (const word of ['arrêté', 'No such file'])
			assert.ok(!run.stdout.includes(word), run.stdout);
	});
	for (const [name, line] of [
		['a line nobody quoted', 'PRETTY_NAME=Home Linux'],
		['a name nobody gave', 'PRETTY_NAME="Home $NOPE"']
	])
		for (const [id, said] of [
			['debian', "Sans vérification ; installez libxkbcommon-tools pour l'obtenir"],
			['homemade', 'Gestionnaire de paquets inconnu']
		])
			check(`${id} is known in spite of ${name}`, () => {
				const at = plantXkb(cases);
				fs.rmSync(path.join(at.tools, 'xkbcli'));
				fs.writeFileSync(at.env.ERGOPTI_OS_RELEASE_FILE, `ID=${id}\n${line}\n`);
				const run = at.run([...CHOSEN, '--offline']);
				assert.equal(run.status, 0, run.stdout);
				assert.ok(!run.stdout.includes('arrêté'), run.stdout);
				assert.ok(plain(run.stdout).includes(said), run.stdout);
			});
	check('a read-only /usr is found after other mounts', () => {
		const at = plantXkb(cases);
		fs.writeFileSync(
			path.join(at.base, 'mounts'),
			'/dev/b /home ext4 rw 0 0\n/dev/a /usr ext4 ro,noatime 0 0\n'
		);
		assert.ok(plain(at.run(CHOSEN).stdout).includes('/usr semble monté en lecture seule'));
	});
	check('the copy goes to /tmp when no temporary folder is named', () => {
		const at = plantXkb(cases);
		const log = '/tmp/ergopti-install.log';
		const mine = !fs.existsSync(log);
		const run = at.run(['--yes', '--version', 'v9_9_9', '--variant', 'ergopti'], {
			TMPDIR: undefined,
			HOME: at.home
		});
		if (mine) fs.rmSync(log, { force: true });
		assert.equal(run.status, 1);
		assert.ok(run.stdout.includes(` ${log} `), run.stdout);
	});
	check('what was found of the system is told, line by line', () => {
		const at = plantXkb(cases);
		const said = plain(at.run(CHOSEN).stdout);
		assert.ok(said.includes('\n   Session graphique          : wayland\n'), said);
		assert.ok(/\n {3}METHOD=(clean|legacy)\n/.test(said), said);
	});
}

/** Ways to start it that it does not expect. */
function starts() {
	check('a setting of the lists that is locked does not stop it', () => {
		const at = plantXkb(cases);
		plant(path.join(at.base, 'locked'), 'readonly FZF_DEFAULT_OPTS=x\n');
		assert.equal(at.run(CHOSEN, { BASH_ENV: path.join(at.base, 'locked') }).status, 0);
	});
	check('a script read from a pipe beside the files is no local copy', () => {
		const at = plantXkb(cases);
		const pipe = quote(path.join(at.folder, 'pipe'));
		const lines = `/usr/bin/mkfifo ${pipe}; /usr/bin/cat ${quote(at.script)} > ${pipe} & exec ${bashExecutable()} ${pipe} "$@"`;
		const run = spawnSync(bashExecutable(), ['-c', lines, 'x', ...CHOSEN, '--offline'], {
			cwd: at.base,
			encoding: 'utf8',
			env: at.env
		});
		assert.equal(run.status, 1);
		assert.ok(run.stderr.includes('--offline : aucun fichier de disposition local'), run.stderr);
	});
}

/** What a removal takes for an installation. */
function removals() {
	const plantLegacy = (at) => plant(path.join(at.system, 'symbols', 'fr'), '// ergopti\n');
	const removed = (name, arrange) =>
		check(name, () => {
			const at = plantXkb(cases);
			const env = arrange(at);
			const run = at.run(['--uninstall', '--yes'], env);
			assert.equal(run.status, 0, run.stdout);
			assert.equal(at.asked().at(-1)[0], LEGACY);
		});
	removed('an installation is found where the system keeps its layouts', (at) => {
		plantLegacy(at);
		plant(path.join(at.system, 'symbols', 'fr.1'));
		return { ERGOPTI_XKB_EXTENSIONS_ROOT: undefined, ERGOPTI_XKB_SYSTEM_ROOT: undefined };
	});
	removed('a copy after a dangling link is found', (at) => {
		plantLegacy(at);
		fs.symlinkSync('nowhere', path.join(at.system, 'symbols', 'fr.0'));
		plant(path.join(at.system, 'symbols', 'fr.1'));
	});
	check('a dangling link is no copy', () => {
		const at = plantXkb(cases);
		plantLegacy(at);
		fs.symlinkSync('nowhere', path.join(at.system, 'symbols', 'fr.1'));
		const run = at.run(['--uninstall', '--yes']);
		assert.equal(run.status, 1);
		assert.deepEqual(at.asked(), []);
	});
	check('a package of the system is found where the system keeps its extensions', () => {
		const at = plantXkb(cases);
		fs.mkdirSync(path.join(at.extensions, 'ergopti'));
		const run = at.run(['--uninstall', '--yes'], { ERGOPTI_XKB_EXTENSIONS_ROOT: undefined });
		assert.equal(run.status, 0, run.stdout);
	});
}

/** What it takes from a repository. */
function repositories() {
	check('folders the environment names are not those of the branch', () => {
		const at = plantXkb(cases, REMOTE);
		at.afterGit('checkout*', `echo 'P=x' > ${PATHS_ENV}`);
		const run = at.run(CHOSEN, { TARGET_DIR: 'versions/linux', INSTALLER_DIR: 'code/installer' });
		assert.equal(run.status, 1);
		assert.ok(plain(run.stdout).includes("ne nomme pas les dossiers de l'installeur"), run.stdout);
	});
	check('a branch without a version is told once, not taken for a stop', () => {
		const at = plantXkb(cases, REMOTE);
		at.stub('git', `case "$1 $2" in "ls-tree -d") echo other; exit 0 ;; esac; ${at.git}`);
		const run = at.run(CHOSEN);
		assert.equal(run.status, 1);
		assert.ok(run.stdout.includes('Aucune version trouvée dans la branche main.'), run.stdout);
		assert.ok(!run.stdout.includes('arrêté'), run.stdout);
	});
	check('the first download already leaves what it does not need', () => {
		const at = plantXkb(cases, REMOTE);
		at.afterGit('checkout*', `[ ! -e unrelated ] || echo "$PWD" >> '${at.base}/whole'`);
		assert.equal(at.run(CHOSEN).status, 0);
		assert.ok(!fs.existsSync(path.join(at.base, 'whole')));
	});
	check('a branch without the detector installs by the safe method', () => {
		const at = plantXkb(cases, REMOTE);
		at.afterGit('checkout*', 'rm -f code/installer/detect_installation_method.sh');
		const run = at.run(CHOSEN);
		assert.equal(run.status, 0, run.stdout);
		assert.ok(
			plain(run.stdout).includes('   Méthode      : Legacy (système) [défaut]\n'),
			run.stdout
		);
		assert.equal(at.asked()[0][0], LEGACY);
	});
	check('of two names that differ by their capitals the first is taken', () => {
		const at = plantXkb(cases, REMOTE);
		at.afterGit('"ls-tree --name-only "*', 'echo ergopti_v2_2_1.xkb');
		const run = at.run(CHOSEN);
		assert.equal(run.status, 0, run.stdout);
		assert.ok(plain(run.stdout).includes('Fichier : Ergopti_v2_2_1.xkb\n'), run.stdout);
	});
	check('a list of variants that is left ends without a change', () => {
		const at = plantXkb(cases);
		at.stub('fzf', 'exit 130');
		const run = at.typed(['--version', 'v2_2_1']);
		assert.equal(run.status, 0, run.stdout);
		assert.ok(run.stdout.endsWith('\nAnnulé.\n'), run.stdout);
	});
}

try {
	endings();
	systems();
	starts();
	removals();
	repositories();
} finally {
	finish();
}
