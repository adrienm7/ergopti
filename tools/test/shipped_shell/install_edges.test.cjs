// tools/test/shipped_shell/install_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Edges
 * DESCRIPTION:
 * install.sh where one source, one prefix or one receipt looks like another: a
 * folder that merely bears a name of the bundle, a file with another name behind
 * a folder, a receipt without its last end of line, or an environment that holds
 * the names of the script.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');
const { openCases } = require('../lib/planted-cases.cjs');
const {
	NATIVE,
	QUICK,
	REGISTRY,
	assertReceipt,
	digestOf,
	plantInstalled,
	plantInstaller,
	text
} = require('./lib/install_world.cjs');
const { record, refusals } = require('./lib/install_refusal.cjs');
const { LUV, plantFedoraCheckout } = require('./lib/fedora_world.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { SLUG } = require('./lib/product_names.cjs');

linuxOnly('Linux Install Edges');

const cases = openCases('linux install edges');
const { check, plant, finish } = cases;
const refused = refusals(cases);
const HELPER = `linux/bin/${NATIVE}`;

/** Runs it, and expects a whole installation. */
function assertInstalls(at, env) {
	const run = at.run(QUICK, env);
	assert.deepEqual([run.status, run.stderr], [0, 'noise of bytecode\n']);
	assertReceipt(at);
	return run;
}

/** Where the installer is, and what it takes for its source. */
function sources() {
	check('it is run from its own folder by its name alone', () => {
		const at = plantInstaller(cases);
		at.place = at.source;
		at.script = 'install.sh';
		assertInstalls(at);
	});
	for (const folder of ['linux', '_shared'])
		check(`a checkout that holds a folder named ${folder} is still a checkout`, () => {
			const at = plantInstaller(cases, { checkout: true });
			plant(path.join(at.driver, folder, 'mine'));
			assertInstalls(at);
			assert.ok(`linux/${folder}/mine` in at.files(at.library));
		});
	refused(
		'a sentence the catalogue lost stops with its name',
		(at) => {
			const file = path.join(at.driver, '_generated', 'shell_messages', 'en.msg');
			const kept = fs.readFileSync(file, 'utf8').replace(/^install\.section_files=.*\n/m, '');
			fs.writeFileSync(file, kept);
			return { args: QUICK, status: 2 };
		},
		(at) =>
			`ergopti: message install.section_files is not in ${at.driver}/install/../_generated/shell_messages/en.msg\n`
	);
	check('a copy that fails half way stops the installation', () => {
		const at = plantInstaller(cases);
		at.stub('tar', 'tar "$@"; case "$*" in *-cf*) exit 2 ;; esac');
		assert.equal(at.run(QUICK).status, 2);
		assert.ok(!fs.existsSync(at.receipt));
	});
	refused(
		'a source that cannot be listed says so once',
		(at) => {
			fs.mkdirSync(path.join(at.library, 'linux'), { recursive: true });
			at.stub('find', 'case "$*" in *-mindepth*) exit 1 ;; esac; exec find "$@"');
			return { args: QUICK };
		},
		''
	);
	refused(
		'an update from a source without layouts names them, whatever is installed',
		(at) => {
			plant(path.join(at.library, 'linux', REGISTRY, 'index.json'));
			fs.rmSync(path.join(at.driver, REGISTRY, 'index.json'));
			return { args: QUICK };
		},
		(at) =>
			`${text('layout_registry.not_found', at.driver, `${at.source}/${'../'.repeat(3)}${REGISTRY}`)}\n`
	);
}

/** Where it is asked to install. */
function prefixes() {
	const inside = (at) => path.join(at.base, 'checkout');
	for (const [name, prefix] of [
		['', (at) => path.join(inside(at), 'new', 'deep')],
		[' relative', () => 'checkout/new/deep']
	])
		refused(
			`a${name} prefix that is not there yet is refused in a checkout, and not made`,
			(at) => {
				plant(path.join(inside(at), '.git', 'HEAD'));
				return { args: ['--prefix', prefix(at), ...QUICK] };
			},
			(at) => {
				assert.deepEqual(fs.readdirSync(inside(at)), ['.git']);
				return record('source-checkout', prefix(at));
			}
		);
	check('a prefix nobody may enter is refused before anything is made', () => {
		const at = plantInstaller(cases);
		const closed = path.join(at.home, 'closed');
		fs.mkdirSync(closed);
		fs.chmodSync(closed, 0o600);
		const run = at.run(['--prefix', closed, ...QUICK]);
		fs.chmodSync(closed, 0o700);
		assert.equal(run.status, 1);
		assert.ok(run.stderr.endsWith(record('source-checkout', closed)), run.stderr);
	});
	check('the folders it makes may be read by all, whatever the umask', () => {
		const at = plantInstaller(cases);
		at.umask = '077';
		assertInstalls(at);
		const settings = path.join(at.config, SLUG, 'hotstrings');
		for (const folder of [path.join(at.library, '_shared'), settings])
			assert.equal(fs.statSync(folder).mode & 0o777, 0o755, folder);
	});
}

/** What the user, or their environment, already decided. */
function choices() {
	check('an update leaves the rights of the folders of the user as they set them', () => {
		const at = plantInstaller(cases);
		at.stub('systemctl', 'exit 1');
		assert.equal(at.run(['--no-deps']).status, 0);
		const folders = [
			path.join(at.config, SLUG, 'hotstrings'),
			...[at.command, at.service, at.login].map((file) => path.dirname(file))
		];
		for (const folder of folders) fs.chmodSync(folder, 0o700);
		assert.equal(at.run(['--no-deps']).status, 0);
		for (const folder of folders) assert.equal(fs.statSync(folder).mode & 0o777, 0o700, folder);
	});

	check('a first installation leaves the rights of a settings folder already there', () => {
		const at = plantInstaller(cases);
		const settings = path.join(at.config, SLUG, 'hotstrings');
		fs.mkdirSync(settings, { recursive: true });
		fs.chmodSync(settings, 0o700);
		assert.equal(at.run(['--no-deps', '--no-service']).status, 0);
		assert.equal(fs.statSync(settings).mode & 0o777, 0o700);
	});

	refused(
		'a path no desktop entry can hold is refused before the copy',
		(at) => ({
			args: ['--prefix', path.join(at.home, '100%'), '--no-deps'],
			env: { ERGOPTI_DESKTOP_DIRECT_EXEC: 'true' }
		}),
		(at) => {
			assert.deepEqual(fs.readdirSync(path.join(at.home, '100%')), []);
			return 'Unsupported desktop executable path.\n';
		}
	);
	/** Runs it where nothing it says can be written. */
	const silent = (at, args) => {
		const full = fs.openSync('/dev/full', 'w');
		const run = spawnSync(bashExecutable(), [at.script, ...args], {
			cwd: at.base,
			env: at.env,
			stdio: ['ignore', 'pipe', full]
		});
		fs.closeSync(full);
		return run.status;
	};
	check('a refusal that cannot be written keeps its status', () => {
		const foreign = plantInstaller(cases);
		plant(path.join(foreign.driver, 'native_modules', 'x.so'));
		assert.equal(silent(foreign, QUICK), 1);
		const fedora = plantFedoraCheckout(cases);
		plant(path.join(fedora.driver, 'native_modules', 'x.so'));
		assert.equal(silent(fedora, ['--no-service']), 1);
		const bare = plantInstaller(cases, { checkout: true });
		bare.lacks('cc');
		assert.equal(silent(bare, ['--no-service']), 1);
	});
}

/** Files of the user that stand where ours go. */
function neighbors() {
	check('a link named « complete » is no file of the listing', () => {
		const at = plantInstalled(cases);
		fs.symlinkSync('nowhere', path.join(at.library, 'linux', 'complete'));
		assert.equal(at.run(QUICK).status, 0);
	});
	check('a file with two names in the place of a folder is not called written through', () => {
		const at = plantInstalled(cases);
		plant(path.join(at.common, 'folder', 'file'));
		const file = path.join(at.library, '_shared', 'folder');
		fs.writeFileSync(file, 'mine\n');
		fs.linkSync(file, path.join(at.home, 'other'));
		const run = at.run(QUICK);
		assert.equal(run.status, 1);
		assert.ok(!run.stderr.includes('hardlinked-payload'), run.stderr);
		assert.equal(fs.readFileSync(path.join(at.home, 'other'), 'utf8'), 'mine\n');
	});
	check('a link of the source replaces a file with two names, which stays whole', () => {
		const at = plantInstalled(cases);
		fs.symlinkSync('core/i18n/data/locales/en.json', path.join(at.common, 'alias'));
		const file = path.join(at.library, '_shared', 'alias');
		fs.writeFileSync(file, 'mine\n');
		fs.linkSync(file, path.join(at.home, 'other'));
		const run = at.run(QUICK);
		assert.ok(!run.stderr.includes('hardlinked-payload'), run.stderr);
		assert.equal(fs.readFileSync(path.join(at.home, 'other'), 'utf8'), 'mine\n');
	});
	check('a first installation has nothing to compare its source with', () => {
		const at = plantInstaller(cases);
		at.stub('find');
		assertInstalls(at);
		const listed = at
			.calls('find')
			.filter(([, ...words]) => words.join(' ') === '-mindepth 1 -print0');
		assert.deepEqual(listed, []);
	});
	check('the layouts of a bundle are its own, not those of a folder above', () => {
		const at = plantInstalled(cases);
		const above = `${at.source}/${'../'.repeat(3)}`;
		plant(path.join(above, REGISTRY, 'index.json'));
		plant(path.join(above, REGISTRY, 'mine.json'));
		fs.symlinkSync('nowhere', path.join(at.library, 'linux', REGISTRY, 'mine.json'));
		assert.equal(at.run(QUICK).status, 0);
	});
}

/** Receipts of an earlier installation. */
function receipts() {
	check('a helper of the user without a receipt is left, and not claimed', () => {
		const at = plantInstaller(cases);
		plant(path.join(at.library, LUV), 'mine\n');
		const run = at.run(QUICK);
		assert.equal(run.status, 0, run.stderr);
		assert.ok(!(LUV in at.rows()));
		assert.equal(at.files(at.library)[LUV], '644 mine\n');
	});
	/** An earlier version built luv and listed it, its row at the end. */
	const plantBuilt = () => {
		const at = plantInstalled(cases);
		const file = path.join(at.library, LUV);
		plant(file, 'built\n');
		fs.appendFileSync(at.receipt, `${digestOf(file)}\t${LUV}`);
		return at;
	};
	check('a luv listed last, without an end of line, stays listed by a bundle', () => {
		const at = plantBuilt();
		assertInstalls(at);
		assert.ok(LUV in at.rows());
	});
	check('a luv the new bundle brings itself is listed once', () => {
		const at = plantBuilt();
		assertInstalls(at);
		const listed = fs.readFileSync(at.receipt, 'utf8').split('\n');
		assert.equal(listed.filter((row) => row.endsWith(LUV)).length, 1);
		assert.equal(listed.filter((row) => row.endsWith(HELPER)).length, 1);
	});
	check('a bundle without luv keeps the order of its own receipt', () => {
		const at = plantInstaller(cases);
		assertInstalls(at);
		const rows = Object.keys(at.rows());
		assert.notEqual(rows.indexOf(HELPER), rows.filter((name) => !name.startsWith('@')).length - 1);
	});
	const retired = (at, name) => {
		const file = path.join(at.library, 'linux', name);
		plant(file, `${name}\n`);
		return `${digestOf(file)}\tlinux/${name}\n`;
	};
	check('a retired file goes, whatever its receipt lists before it', () => {
		const at = plantInstalled(cases);
		const row = retired(at, 'retired.lua');
		const outside = `${'a'.repeat(64)}\t@login\n`;
		fs.writeFileSync(at.receipt, outside + row + fs.readFileSync(at.receipt, 'utf8'));
		assert.equal(at.run(QUICK).status, 0);
		assert.ok(!fs.existsSync(path.join(at.library, 'linux', 'retired.lua')));
	});
	check('a retired file goes after one behind a linked folder, which stays', () => {
		const at = plantInstalled(cases);
		const rows = retired(at, 'away/kept.lua') + retired(at, 'retired.lua');
		fs.writeFileSync(at.receipt, rows + fs.readFileSync(at.receipt, 'utf8'));
		fs.renameSync(path.join(at.library, 'linux', 'away'), path.join(at.home, 'away'));
		fs.symlinkSync(path.join(at.home, 'away'), path.join(at.library, 'linux', 'away'));
		assert.equal(at.run(QUICK).status, 0);
		assert.ok(!fs.existsSync(path.join(at.library, 'linux', 'retired.lua')));
		assert.ok(fs.existsSync(path.join(at.home, 'away', 'kept.lua')));
	});
	check('what the environment names is no row and no folder of ours', () => {
		const at = plantInstaller(cases);
		const names = ['PRESERVED_STARTUP_RECEIPTS', 'PRIOR_RECEIPT_ROWS', 'EXTRA_OWNED_TREES'];
		assertInstalls(at, Object.fromEntries(names.map((name) => [name, 'mine'])));
		assert.ok(!fs.readFileSync(at.receipt, 'utf8').includes('mine'));
	});
	check('a receipt that cannot be read stops the installation', () => {
		const at = plantInstalled(cases);
		fs.chmodSync(at.receipt, 0o200);
		assert.equal(at.run(QUICK).status, 1);
		assert.equal(at.run(['--no-deps']).status, 1);
	});
}

try {
	sources();
	prefixes();
	choices();
	neighbors();
	receipts();
} finally {
	finish();
}
