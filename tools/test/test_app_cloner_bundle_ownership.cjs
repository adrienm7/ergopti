// tools/test/test_app_cloner_bundle_ownership.cjs

/**
 * ==============================================================================
 * MODULE: What App Cloner's Cleanup May Remove
 * DESCRIPTION:
 * Sources the shipped reserve_bundle.sh as clone_app.sh does and ends the script
 * in every state its cleanup can meet.
 *
 * ROOT CAUSE ENCODED: the cleanup removes a whole folder. The older probes prove
 * a folder that changed owner stays, on a full disk; nothing tried the other
 * ways the name can stop meaning the folder that was made: a link, a file, an
 * identity that cannot be read, or a name that came with the environment.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { findProgram, quote, runScenarios } = require('./lib/macos_script_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The bundle reservation is a macOS shell script; not run on Windows.');
	process.exit(0);
}

const SOURCE = repoPaths.abs(
	'ergoptia.macos',
	'apps/App Cloner.app/Contents/Resources/reserve_bundle.sh'
);
// clone_app.sh is a zsh script; bash reads this part of it too.
const SHELLS = [findProgram('zsh'), bashExecutable()].filter(Boolean);

/** The reservation, its native commands, and a run of lines after it. */
function prepare(host) {
	const natives = {
		'/usr/bin/stat': host.pythonDouble(
			'stat',
			`import os, sys
assert sys.argv[1:3] == ["-f", "%d:%i"]
refused = os.environ.get("STAT_REFUSES")
if refused == "once":
    if not os.path.exists(sys.argv[0] + ".once"):
        open(sys.argv[0] + ".once", "w").close()
        sys.exit(6)
elif refused: sys.exit(6)
# A volume may give the number of a removed folder to what takes its name.
if os.environ.get("STAT_REUSES"): print("1:2"); sys.exit(0)
seen = os.lstat(sys.argv[3])
print(f"{seen.st_dev}:{seen.st_ino}")
`
		),
		'/usr/bin/uuidgen': host.double('uuidgen', 'exit 1')
	};
	const folder = host.port([SOURCE], 'Resources', natives);
	const wanted = path.join(host.root, 'My app.app');
	return {
		wanted,
		/** Reserves, then runs lines, under the options and the trap of the callers. */
		run: (shell, lines, extra) =>
			host.run(
				shell,
				[
					'-c',
					`set -euo pipefail
source ${quote(path.join(folder, 'reserve_bundle.sh'))}
wanted=${quote(wanted)}
initialize_bundle_creation
trap cleanup_bundle_creation EXIT
${lines}`
				],
				extra
			)
	};
}

const RESERVE = 'reserve_owned_bundle_directory "$wanted"\n';
const CHANGED = 'reserved bundle ownership changed; refusing cleanup';

/** One scenario per shell the script may run in. */
const inEachShell = (name, body) =>
	SHELLS.map((shell) => [
		`${name} (${path.basename(shell)})`,
		(host) => body(prepare(host), (lines, extra) => prepare(host).run(shell, lines, extra), host)
	]);

runScenarios('bundle ownership', [
	...inEachShell(
		'an unfinished bundle goes with its work folder, a finished one stays',
		(mac, run, host) => {
			const work = host.folder('work');
			const unfinished = run(`${RESERVE}TMPDIR_WORK=${quote(work)}\nexit 5`);
			assert.deepEqual([unfinished.status, unfinished.stderr], [5, '']);
			assert.equal(fs.existsSync(mac.wanted), false);
			assert.equal(fs.existsSync(work), false);
			const finished = run(`${RESERVE}CLONE_COMPLETE=1`);
			assert.deepEqual([finished.status, finished.stderr], [0, '']);
			assert.ok(fs.existsSync(mac.wanted));
		}
	),
	...inEachShell(
		'a folder named by the environment is never what gets removed',
		(mac, run, host) => {
			const theirs = host.folder('theirs');
			const { dev, ino } = fs.statSync(theirs);
			const ended = run('exit 5', {
				DEST: theirs,
				DEST_ID: `${dev}:${ino}`,
				TMPDIR_WORK: theirs,
				CLONE_COMPLETE: '0'
			});
			assert.deepEqual([ended.status, ended.stderr], [5, '']);
			assert.ok(fs.existsSync(theirs));
		}
	),
	...inEachShell('a bundle that is gone already is no error', (mac, run) => {
		const ended = run(`${RESERVE}rmdir "$DEST"\nexit 0`);
		assert.deepEqual([ended.status, ended.stderr], [0, '']);
	}),
	...inEachShell(
		'a name that means something else now is left alone, and said',
		(mac, run, host) => {
			const theirs = host.folder('theirs');
			for (const [change, words] of [
				[`ln -s ${quote(theirs)} "$DEST"`, CHANGED],
				['ln -s /nowhere "$DEST"', CHANGED],
				['echo theirs > "$DEST"', CHANGED],
				['mkdir "$DEST" && echo theirs > "$DEST/file"', CHANGED],
				['mv "$DEST.mine" "$DEST"\nDEST_ID=""', CHANGED],
				[
					'mv "$DEST.mine" "$DEST"\nexport STAT_REFUSES=1',
					'cannot inspect reserved bundle ownership; refusing cleanup'
				]
			])
				for (const [asked, status] of [
					[0, 1],
					[7, 7]
				]) {
					const ended = run(`${RESERVE}mv "$DEST" "$DEST.mine"\n${change}\nexit ${asked}`);
					assert.equal(ended.status, status, `${change}: ${ended.stderr}`);
					assert.equal(ended.stderr, `Error: ${words}: ${mac.wanted}\n`);
					assert.ok(fs.lstatSync(mac.wanted), 'it is still there');
					fs.renameSync(mac.wanted, path.join(host.folder(`kept-${Math.random()}`), 'it'));
					if (fs.existsSync(`${mac.wanted}.mine`))
						fs.renameSync(
							`${mac.wanted}.mine`,
							path.join(host.folder(`kept-${Math.random()}`), 'it')
						);
				}
		}
	),
	...inEachShell(
		'a reservation nobody can identify, or that is no folder, stops the clone',
		(mac, run, host) => {
			const unknown = run(`${RESERVE}echo after`, { STAT_REFUSES: '1' });
			assert.equal(unknown.status, 6, 'the status of the command is kept');
			assert.equal(unknown.stdout, '');
			assert.match(unknown.stderr, /^Error: cannot capture reserved bundle ownership: /);
			// What was made is not known to be ours then: it stays.
			const once = run(RESERVE, { STAT_REFUSES: 'once' });
			assert.equal(once.status, 6);
			assert.ok(once.stderr.includes(`Error: ${CHANGED}: `), once.stderr);
			const file = host.write('a-file', 'theirs');
			const link = path.join(host.root, 'a-link');
			fs.symlinkSync(host.folder('theirs'), link);
			const missing = run(
				`reserve_bundle_directory() { echo /nowhere/made.app; }\n${RESERVE}echo after`
			);
			assert.deepEqual([missing.status, missing.stdout], [1, '']);
			for (const given of [file, link]) {
				const ended = run(
					`reserve_bundle_directory() { echo ${quote(given)}; }\n${RESERVE}echo after`
				);
				assert.equal(ended.status, 1);
				assert.equal(ended.stdout, '');
				assert.ok(ended.stderr.startsWith(`Error: reserved bundle is not a directory: ${given}\n`));
				assert.ok(fs.lstatSync(given));
			}
		}
	),
	...inEachShell(
		'a clone that is stopped removes what it made and keeps the signal in its status',
		(mac, run) => {
			for (const [signal, status] of [
				['HUP', 129],
				['INT', 130],
				['TERM', 143]
			]) {
				const ended = run(`${RESERVE}kill -${signal} $$\necho after`);
				assert.deepEqual([ended.status, ended.stdout], [status, ''], signal);
				assert.equal(fs.existsSync(mac.wanted), false);
			}
		}
	),
	...inEachShell('a path nobody can receive is a failure, without another word', (mac, run) => {
		const ended = run('{ write_bundle_receipt /made.app || echo "no $?" >&2; } >&-');
		assert.match(ended.stderr, /^no 1$/m);
		assert.doesNotMatch(ended.stderr, /\bcat\b/, 'nothing is written to a closed output');
	}),
	...inEachShell(
		'a file or a link that got the number of the bundle is still not removed',
		(mac, run, host) => {
			for (const [index, change] of ['echo theirs > "$DEST"', 'ln -s /nowhere "$DEST"'].entries()) {
				const ended = run(`${RESERVE}rmdir "$DEST"\n${change}\nexit 0`, { STAT_REUSES: '1' });
				assert.equal(ended.status, 1);
				assert.equal(ended.stderr, `Error: ${CHANGED}: ${mac.wanted}\n`);
				fs.renameSync(mac.wanted, path.join(host.root, `kept-${index}`));
			}
		}
	),
	...inEachShell(
		'stopped before the bundle was identified, the cleanup says it left it',
		(mac, run) => {
			const ended = run(
				`reserve_bundle_directory() { mkdir "$1"; echo "$1"; kill -TERM $$; }\n${RESERVE}`
			);
			assert.equal(ended.status, 143);
			assert.equal(ended.stderr, `Error: ${CHANGED}: ${mac.wanted}\n`);
			assert.ok(fs.existsSync(mac.wanted));
		}
	)
]);
