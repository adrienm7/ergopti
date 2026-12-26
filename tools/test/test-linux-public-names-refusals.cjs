// tools/test/test-linux-public-names-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Linux Public Names Refusals
 * DESCRIPTION:
 * Runs install/startup/public_names.sh on a planted standalone installation:
 * what stops the rename before any change, what each partial state still needs,
 * what a failed publication leaves behind, and the retirement of the former
 * unit. The script takes its programs from trusted folders only, so the copy
 * run here searches a planted folder first.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { openCases, posixOnly } = require('./lib/planted-cases.cjs');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { appPath } = require('../lib/paths.cjs');
const products = require('../lib/product/products.cjs');

posixOnly('Linux public names refusals', 'its cases plant links and stubs');

const STARTUP = appPath('linux', 'install', 'startup');
const APP = products.name('app', 'slug');
const FORMER = 'ergopti-hotstrings';
const TRUSTED = '/usr/bin /bin /usr/sbin /sbin /run/current-system/sw/bin';
const HANG_BOUND_MS = 30000;
const { check, folder, plant, finish } = openCases('linux public names refusals');
const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');
const isLink = (file) => fs.lstatSync(file, { throwIfNoEntry: false })?.isSymbolicLink() === true;

/**
 * Plants the former files of one standalone installation and their receipt.
 * @param {Object} [wanted] Which of unit and entry exist, and the folder name.
 * @returns {Object} Paths and helpers.
 */
function installation({ unit = true, entry = false, name = 'home' } = {}) {
	const home = folder(name);
	const prefix = path.join(home, '.local');
	const config = path.join(home, '.config');
	const units = path.join(config, 'systemd', 'user');
	const at = {
		home,
		prefix,
		config,
		units,
		former: path.join(prefix, 'bin', FORMER),
		command: path.join(prefix, 'bin', APP),
		formerUnit: path.join(units, `${FORMER}.service`),
		unit: path.join(units, `${APP}.service`),
		formerEntry: path.join(config, 'autostart', `${FORMER}.desktop`),
		entry: path.join(config, 'autostart', `${APP}-standalone.desktop`),
		manifest: path.join(prefix, 'lib', 'ergopti', '.ergopti-owned-files'),
		tools: path.join(home, 'tools'),
		calls: path.join(home, 'calls'),
		script: path.join(home, 'startup', 'public_names.sh')
	};
	for (const directory of [at.tools, units, path.dirname(at.formerEntry)])
		fs.mkdirSync(directory, { recursive: true });
	plantScripts(at, `"$TEST_TOOLS" ${TRUSTED}`);
	plant(at.former, '#!/bin/bash\necho started\n', 0o755);
	if (unit)
		plant(at.formerUnit, `[Service]\nExecStart=/bin/bash "${at.former}" --tray\n[Install]\n`);
	if (entry)
		plant(
			at.formerEntry,
			`[Desktop Entry]\nExec=/bin/bash "${at.former}" --session-start --tray\n`
		);
	at.receipt = (rows) => plant(at.manifest, rows);
	at.receipt(receiptOf(at));
	at.stub = (program, body) => plant(path.join(at.tools, program), `#!/bin/bash\n${body}\n`, 0o755);
	at.run = (args, env = {}) => {
		const result = spawnSync(
			bashExecutable(),
			[at.script, ...(args ?? ['rename', prefix, config])],
			{
				encoding: 'utf8',
				env: { LANG: 'C', PATH: process.env.PATH, TEST_TOOLS: at.tools, ...env },
				timeout: HANG_BOUND_MS
			}
		);
		assert.ifError(result.error);
		return result;
	};
	return at;
}

/**
 * Copies the script, searching the given folders for its programs.
 * @param {Object} at Installation.
 * @param {string} folders Folder list of the copy.
 */
function plantScripts(at, folders) {
	const source = fs.readFileSync(path.join(STARTUP, 'public_names.sh'), 'utf8');
	assert.ok(source.includes(`for folder in ${TRUSTED};`), 'the trusted folder list moved');
	plant(at.script, source.replace(`for folder in ${TRUSTED};`, `for folder in ${folders};`));
	plant(
		path.join(at.home, 'startup', 'desktop_entry.sh'),
		fs.readFileSync(path.join(STARTUP, 'desktop_entry.sh'), 'utf8')
	);
}

/** The receipt an installer wrote for the former files that exist. */
function receiptOf(at) {
	const records = [
		[at.former, '@wrapper'],
		[at.formerUnit, '@unit'],
		[at.formerEntry, '@autostart']
	];
	return records
		.filter(([file]) => fs.existsSync(file))
		.map(([file, record]) => `${sha256(fs.readFileSync(file))}\t${record}\n`)
		.join('');
}

/** Every file and link of an installation, with its content. */
function snapshot(at) {
	return [at.prefix, at.config].flatMap((root) =>
		fs
			.readdirSync(root, { recursive: true })
			.sort()
			.map((name) => {
				const file = path.join(root, name);
				if (isLink(file)) return `${name} -> ${fs.readlinkSync(file)}`;
				return fs.statSync(file).isDirectory() ? name : `${name}: ${fs.readFileSync(file)}`;
			})
	);
}

/**
 * Asserts a rename that changes nothing.
 * @param {Object} at Installation.
 * @param {number} status Exit status.
 * @param {RegExp} [record] What stderr says; nothing at all without it.
 * @param {Object} [env] Variables of the run.
 */
function untouched(at, status, record, env) {
	const before = snapshot(at);
	const run = at.run(undefined, env);
	assert.equal(run.status, status, run.stderr);
	if (record) assert.match(run.stderr, record);
	else assert.equal(run.stderr, '');
	assert.deepEqual(snapshot(at), before);
}

/** Calls and files that stop the rename before the first change. */
function admission() {
	check('a call it does not know is refused', () => {
		const at = installation();
		for (const args of [[], ['rename', at.prefix], ['retire'], ['package']])
			assert.equal(at.run(args).status, 64, args.join(' '));
	});
	check('an installation without its receipt or its command is left alone', () => {
		for (const gone of ['manifest', 'former']) {
			const at = installation();
			fs.rmSync(at[gone]);
			untouched(at, 0);
		}
		const linked = installation();
		fs.renameSync(linked.former, `${linked.former}.real`);
		fs.symlinkSync(`${linked.former}.real`, linked.former);
		untouched(linked, 0);
		const folded = installation();
		fs.rmSync(folded.former);
		fs.mkdirSync(folded.former);
		untouched(folded, 0);
	});
	check('a dangling link where the command goes is another command', () => {
		const at = installation();
		fs.symlinkSync('nowhere', at.command);
		untouched(at, 78, /code=foreign-command/);
	});
	check('a path systemd cannot spell stops the rename', () => {
		untouched(installation({ name: 'tab\there' }), 78, /service executable path/);
	});
	for (const [name, body] of [
		['no command', '[Service]\n'],
		['two commands', '[Service]\nExecStart=/a\nExecStart=/b\n']
	])
		check(`a unit with ${name} is another application's`, () => {
			const at = installation();
			plant(at.formerUnit, body);
			untouched(at, 78, /code=foreign-unit/);
		});
	check('an inherited variable admits no unit', () => {
		const at = installation();
		plant(at.formerUnit, '[Service]\nExecStart=/other\n');
		untouched(at, 78, /code=foreign-unit/, { manual_exec: 'ExecStart=/other' });
	});
	check('a linked or unowned login entry stops the rename', () => {
		const linked = installation({ entry: true });
		fs.renameSync(linked.formerEntry, `${linked.formerEntry}.real`);
		fs.symlinkSync(`${linked.formerEntry}.real`, linked.formerEntry);
		untouched(linked, 78, /code=foreign-entry/);
		const foreign = installation({ entry: true });
		plant(foreign.formerEntry, '[Desktop Entry]\nExec=/bin/true\n');
		untouched(foreign, 78, /code=foreign-entry/);
	});
}

/** The unit the repository documents for a manual copy. */
function manualUnit() {
	const manual = (home) => {
		const at = installation();
		plant(at.formerUnit, `[Service]\nExecStart=%h/.local/bin/${FORMER} --tray\n`);
		at.receipt(receiptOf(at));
		at.stub('id', 'echo 7');
		at.stub('getent', `echo 'me:x:7:7::${home ?? at.home}:/bin/bash'`);
		return at;
	};
	check('a manual unit of this account and prefix is renamed', () => {
		const at = manual();
		const run = at.run();
		assert.equal(run.status, 0, run.stderr);
		assert.match(fs.readFileSync(at.unit, 'utf8'), new RegExp(`bin/${APP}" --tray`));
	});
	check('a manual unit of another home is left', () => {
		untouched(manual('/elsewhere'), 78, /code=foreign-unit/);
	});
	check('a system without getent claims no manual unit and renames the rest', () => {
		const at = installation();
		const bare = path.join(at.home, 'bare');
		fs.mkdirSync(bare);
		for (const program of ['cat', 'chmod', 'grep', 'id', 'ln', 'mktemp', 'mv', 'rm', 'sha256sum'])
			fs.symlinkSync(`/usr/bin/${program}`, path.join(bare, program));
		plantScripts(at, '"$TEST_TOOLS"');
		const run = at.run(undefined, { TEST_TOOLS: bare });
		assert.equal(run.status, 0, run.stderr);
		assert.ok(fs.existsSync(at.command));
	});
	check('the first trusted folder that holds a program serves it', () => {
		const at = installation();
		at.stub('sha256sum', `echo x >> '${at.calls}'; exec /usr/bin/sha256sum "$@"`);
		plantScripts(at, `"$TEST_TOOLS/absent" "$TEST_TOOLS" ${TRUSTED}`);
		assert.equal(at.run().status, 0);
		assert.ok(fs.existsSync(at.calls));
	});
}

/** An installation already renamed. */
const renamed = () => {
	const at = installation();
	assert.equal(at.run().status, 0);
	return at;
};
/** Asserts a run that reports a rename. */
const says = (at) => {
	const run = at.run();
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stderr, /code=renamed/);
};

/** Each partial state does only what is missing, and says it renamed. */
function partialStates() {
	const dropRecord = (at, record) =>
		at.receipt(
			fs
				.readFileSync(at.manifest, 'utf8')
				.split('\n')
				.filter((row) => !row.endsWith(`\t${record}`))
				.join('\n')
		);
	check('an edited command is copied without a record of it', () => {
		const at = installation({ unit: false });
		at.receipt(`${sha256('before')}\t@wrapper\n`);
		says(at);
		assert.doesNotMatch(fs.readFileSync(at.manifest, 'utf8'), /@command/);
	});
	check('a copy left unrecorded is recorded', () => {
		const at = renamed();
		dropRecord(at, '@command');
		says(at);
		assert.match(fs.readFileSync(at.manifest, 'utf8'), /\t@command/);
	});
	check('a missing new unit is added, without a record for an edited one', () => {
		const at = renamed();
		fs.rmSync(at.unit);
		at.receipt(
			`${sha256('before')}\t@unit\n${sha256(fs.readFileSync(at.former))}\t@wrapper\n${sha256(fs.readFileSync(at.command))}\t@command\n`
		);
		says(at);
		assert.ok(fs.existsSync(at.unit));
	});
	check('a new unit left unrecorded is recorded', () => {
		const at = renamed();
		dropRecord(at, '@service');
		says(at);
		assert.match(fs.readFileSync(at.manifest, 'utf8'), /\t@service/);
	});
	check('a login entry left under the former name is all that is moved', () => {
		const at = installation({ unit: false, entry: true });
		const entry = fs.readFileSync(at.formerEntry, 'utf8');
		assert.equal(at.run().status, 0);
		plant(at.formerEntry, entry);
		says(at);
		assert.ok(!fs.existsSync(at.formerEntry));
	});
	check('a new unit without a former one changes nothing', () => {
		const at = renamed();
		fs.rmSync(at.formerUnit);
		untouched(at, 0);
	});
}

/** The links a login follows move with the unit. */
function enabledLinks() {
	check('a link enabled later moves to the new unit, past anything that is no link', () => {
		const at = renamed();
		plant(path.join(at.units, 'a.wants', `${FORMER}.service`));
		fs.mkdirSync(path.join(at.units, 'b.wants'));
		fs.symlinkSync(at.formerUnit, path.join(at.units, 'b.wants', `${FORMER}.service`));
		says(at);
		assert.deepEqual(fs.readdirSync(path.join(at.units, 'b.wants')), [`${APP}.service`]);
	});
	check('a package moves its own link past a standalone one', () => {
		const at = installation();
		for (const [wants, target] of [
			['a.wants', at.formerUnit],
			['b.wants', `/usr/lib/systemd/user/${FORMER}.service`]
		]) {
			fs.mkdirSync(path.join(at.units, wants));
			fs.symlinkSync(target, path.join(at.units, wants, `${FORMER}.service`));
		}
		assert.equal(at.run(['package', at.config]).status, 0);
		assert.deepEqual(fs.readdirSync(path.join(at.units, 'a.wants')), [`${FORMER}.service`]);
		assert.deepEqual(fs.readdirSync(path.join(at.units, 'b.wants')), [`${APP}.service`]);
	});
}

/** The login entry and the receipt keep every line they held. */
function rewriting() {
	check('the entry is rewritten in its primary group alone, to its last line', () => {
		const at = installation({ unit: false, entry: true });
		const command = `Exec=/bin/bash "${at.former}" --session-start --tray`;
		plant(
			at.formerEntry,
			`Exec=stray\n[Desktop Entry]\n${command}\n[Desktop Action A]\nExec=act\nName=last`
		);
		at.receipt(`${sha256(fs.readFileSync(at.former))}\t@wrapper`);
		const run = at.run();
		assert.equal(run.status, 0, run.stderr);
		assert.equal(
			fs.readFileSync(at.entry, 'utf8'),
			`Exec=stray\n[Desktop Entry]\n${command.replace(at.former, at.command)}\n[Desktop Action A]\nExec=act\nName=last\n`
		);
		const receipt = fs.readFileSync(at.manifest, 'utf8');
		assert.match(receipt, /\t@wrapper\n/);
		assert.match(receipt, /\t@command\n/);
		assert.doesNotMatch(receipt, /@login/);
	});
	check('a new unit keeps the last line of the former one', () => {
		const at = installation();
		plant(at.formerUnit, `[Service]\nExecStart=/bin/bash "${at.former}" --tray\nRestart=no`);
		assert.equal(at.run().status, 0);
		assert.match(fs.readFileSync(at.unit, 'utf8'), /\nRestart=no\n$/);
	});
	check('a publication that fails leaves no temporary file', () => {
		const at = installation();
		at.stub('mv', 'exit 1');
		const run = at.run();
		assert.notEqual(run.status, 0);
		assert.ok(!fs.existsSync(at.command));
		assert.deepEqual(fs.readdirSync(path.dirname(at.command)), [FORMER]);
	});
	check('a command that cannot be published fails the rename, edited or not', () => {
		const at = installation({ unit: false });
		at.receipt(`${sha256('before')}\t@wrapper\n`);
		at.stub('mv', 'exit 1');
		const run = at.run();
		assert.notEqual(run.status, 0);
		assert.doesNotMatch(run.stderr, /code=renamed/);
	});
}

/** A source that cannot be read to its end publishes nothing of it. */
function unreadableSources() {
	for (const [name, source, target] of [
		['the former unit', 'formerUnit', 'unit'],
		['the receipt', 'manifest', 'manifest'],
		['the login entry', 'formerEntry', 'entry']
	])
		check(`${name} cut short stops the rename, what it would rewrite unchanged`, () => {
			const at = installation({ entry: true });
			const read = () => (fs.existsSync(at[target]) ? fs.readFileSync(at[target], 'utf8') : null);
			const before = read();
			const original = fs.readFileSync(at[source], 'utf8');
			// It hands over the first line of that file, then fails as a disk does.
			at.stub(
				'cat',
				'[ "$2" != "$CUT" ] || { /usr/bin/head -n 1 -- "$2"; exit 1; }\nexec /usr/bin/cat "$@"'
			);
			const run = at.run(undefined, { CUT: at[source] });
			assert.notEqual(run.status, 0, run.stderr);
			assert.match(run.stderr, /code=unreadable/);
			assert.equal(read(), before);
			assert.equal(fs.readFileSync(at[source], 'utf8'), original);
			for (const directory of [at.units, path.dirname(at.entry), path.dirname(at.manifest)])
				assert.deepEqual(
					fs.readdirSync(directory).filter((file) => file.startsWith('.')),
					directory === path.dirname(at.manifest) ? [path.basename(at.manifest)] : []
				);
		});
	check('a copy of the receipt that cannot be made stops the rename, the receipt kept', () => {
		const at = installation();
		const before = fs.readFileSync(at.manifest, 'utf8');
		// Only the first temporary beside the receipt is refused: the copy it reads.
		const refused = path.join(at.home, 'refused');
		at.stub(
			'mktemp',
			`case "$1" in *lib/ergopti/*) mkdir '${refused}' 2>/dev/null && exit 1 ;; esac\nexec /usr/bin/mktemp "$@"`
		);
		assert.notEqual(at.run().status, 0);
		assert.equal(fs.readFileSync(at.manifest, 'utf8'), before);
	});
}

/** The former unit ends once its successor runs. */
function retirement() {
	const retire = (at) => {
		const systemctl = path.join(at.tools, 'systemctl');
		at.stub('systemctl', `echo "$*" >> '${at.calls}'`);
		const run = at.run(['retire', at.config, systemctl]);
		assert.equal(run.status, 0, run.stderr);
		return fs.existsSync(at.calls) ? fs.readFileSync(at.calls, 'utf8') : '';
	};
	check('retiring stops the former unit, removes it and reloads', () => {
		const at = installation();
		assert.equal(retire(at), `--user stop ${FORMER}.service\n--user daemon-reload\n`);
		assert.ok(!fs.existsSync(at.formerUnit));
	});
	check('without a former unit of its own nothing is asked of systemd', () => {
		assert.equal(retire(installation({ unit: false })), '');
		const at = installation({ unit: false });
		fs.symlinkSync('/dev/null', at.formerUnit);
		assert.equal(retire(at), '');
		assert.ok(isLink(at.formerUnit));
	});
}

try {
	admission();
	manualUnit();
	partialStates();
	enabledLinks();
	rewriting();
	retirement();
	unreadableSources();
} finally {
	finish();
}
