// tools/test/shipped_shell/install_payload.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Payload
 * DESCRIPTION:
 * The files install.sh copies from a release bundle and the receipt it writes. A
 * link or a hard link of the user is never written through.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const {
	QUICK,
	NATIVE,
	digestOf,
	plantInstaller,
	text,
	plantInstalled
} = require('./lib/install_world.cjs');
const { record, refusals } = require('./lib/install_refusal.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');

linuxOnly('Linux Install Payload');

const cases = openCases('linux install payload');
const { check, plant, finish } = cases;
const refused = refusals(cases);
const quick = () => ({ args: QUICK });
const without = (files, pattern) =>
	Object.fromEntries(Object.entries(files).filter(([name]) => !pattern.test(name)));

const plantEarlier = (options) => plantInstalled(cases, options);

/** Asserts that the receipt lists every file of the library, with its digest, and no other. */
function assertReceipt(at) {
	const rows = at.rows();
	const files = Object.keys(at.files(at.library)).filter((name) => name !== '.ergopti-owned-files');
	const inside = Object.keys(rows).filter((name) => !name.startsWith('@'));
	assert.deepEqual(inside.sort(), files.sort());
	for (const name of inside) assert.equal(rows[name], digestOf(path.join(at.library, name)), name);
}

function copies() {
	check('the whole bundle is copied, listed, and nothing else', () => {
		const at = plantInstaller(cases);
		for (const root of [at.driver, at.common])
			plant(path.join(root, 'deep', '__pycache__', 'x.pyc'));
		const run = at.run(QUICK);
		assert.deepEqual([run.status, run.stderr], [0, 'noise of bytecode\n']);
		const installed = at.files(at.library);
		const driver = without(at.files(at.driver), /__pycache__/);
		driver[`bin/${NATIVE}`] = driver[`bin/${NATIVE}`].replace(/^\d+/, '755');
		const common = without(at.files(at.common), /__pycache__/);
		const below = (folder) =>
			Object.fromEntries(
				Object.entries(installed)
					.filter(([name]) => name.startsWith(`${folder}/`))
					.map(([name, held]) => [name.slice(folder.length + 1), held])
			);
		assert.deepEqual(below('linux'), driver);
		assert.deepEqual(below('_shared'), common);
		assert.deepEqual(below('bin'), {
			'ergopti-hotstrings': `755 ${fs.readFileSync(path.join(at.driver, 'install', 'standalone_launcher.sh'))}`
		});
		assertReceipt(at);
		assert.deepEqual(
			Object.keys(at.rows())
				.filter((name) => name.startsWith('@'))
				.sort(),
			['@command', '@wrapper']
		);
		assert.deepEqual(fs.readdirSync(at.temporary), [], 'no temporary folder is left');
		assert.deepEqual(at.calls('luajit'), [
			[path.join(at.library, 'linux', 'install', 'compile_bytecode.lua'), at.library]
		]);
		assert.ok(fs.statSync(path.join(at.config, 'ergoptia', 'hotstrings')).isDirectory());
	});
	check('both commands start the installed driver', () => {
		const at = plantEarlier({ name: "case with 'quote'" });
		plant(path.join(at.library, 'bin', 'ergopti-hotstrings'), 'printf "%s|" "$0" "$@"\n');
		for (const command of [at.command, at.former]) {
			const { stdout } = require('node:child_process').spawnSync(command, ['a b', 'c'], {
				encoding: 'utf8'
			});
			assert.equal(stdout, `${at.library}/bin/ergopti-hotstrings|a b|c|`);
		}
	});
	check('a driver that could not be compiled starts from its source, and says so', () => {
		const at = plantInstaller(cases);
		at.lacks('bytecode');
		const run = at.run(QUICK);
		assert.equal(run.status, 0);
		assert.ok(run.stdout.includes(`  ⚠  ${text('install.bytecode_skipped')}\n`));
	});
	check('a source without a private runtime loads none; one with it loads it first', () => {
		const at = plantInstaller(cases);
		plant(path.join(at.driver, 'runtime', 'x'));
		plant(
			path.join(at.driver, 'network-runtime-env.sh'),
			`printf '%s|' "$@" > '${at.base}/runtime'\nexport ERGOPTI_RUNTIME_PREFIX="$1"\n`
		);
		assert.equal(at.run(QUICK).status, 0);
		assert.equal(
			fs.readFileSync(path.join(at.base, 'runtime'), 'utf8'),
			`${at.driver}/runtime|${at.driver}|`
		);
	});
}

function runtimes() {
	for (const [name, arrange] of [
		['that refuses', (at) => plant(path.join(at.driver, 'runtime', 'x'))],
		['that is a dangling link', (at) => fs.symlinkSync('nowhere', path.join(at.driver, 'runtime'))]
	])
		refused(
			`a private runtime ${name} stops everything`,
			(at) => {
				arrange(at);
				plant(path.join(at.driver, 'network-runtime-env.sh'), 'return 3\n');
				return quick();
			},
			''
		);
	for (const sign of [';', '?'])
		check(`a source path with « ${sign} » is given to LuaJIT literally`, () => {
			const at = plantInstaller(cases, { name: `a${sign}b` });
			const prefix = path.join(at.base, '..', 'plain');
			const seen = path.join(at.base, 'seen');
			at.hook(
				'luajit',
				`printf '%s|' "$ERGOPTI_LITERAL_DRIVER_ROOT" "$ERGOPTI_LITERAL_SHARED_ROOT" > '${seen}'`
			);
			assert.equal(at.run([...QUICK, '--prefix', prefix]).status, 0);
			assert.equal(fs.readFileSync(seen, 'utf8'), `${at.driver}|${path.resolve(at.common)}|`);
		});
	check('a plain source path is not, whatever the environment held', () => {
		const at = plantInstaller(cases);
		const seen = path.join(at.base, 'seen');
		at.hook(
			'luajit',
			`printf '%s' "\${ERGOPTI_LITERAL_DRIVER_ROOT-unset}\${ERGOPTI_LITERAL_DIRECT-unset}" > '${seen}'`
		);
		const stale = { ERGOPTI_LITERAL_DRIVER_ROOT: '/old', ERGOPTI_LITERAL_DIRECT: '1' };
		assert.equal(at.run(QUICK, stale).status, 0);
		assert.equal(fs.readFileSync(seen, 'utf8'), 'unsetunset');
	});
}

/** What a source must hold before the installed driver is touched. */
function sources() {
	const layouts = 'packages/layout/layouts/catalog/common';
	refused(
		'a source without the layouts is refused',
		(at) => {
			fs.rmSync(path.join(at.driver, layouts, 'index.json'));
			return quick();
		},
		(at) => `${text('layout_registry.not_found', at.driver, `${at.source}/../../../${layouts}`)}\n`
	);
	refused(
		'a source without the keyboard installer is refused',
		(at) => {
			fs.rmSync(path.join(at.driver, 'xkb_installation', 'layout_package.py'));
			return quick();
		},
		(at) => `${text('xkb_helpers.not_found', at.driver, `${at.source}/../../..`)}\n`
	);
	const backend = `${text('install.native_backend_unavailable')}\n`;
	const native = (at) => path.join(at.driver, 'bin', NATIVE);
	refused(
		'a source without the archive helper is refused',
		(at) => {
			fs.rmSync(native(at));
			return quick();
		},
		backend
	);
	refused(
		'a linked archive helper is refused',
		(at) => {
			fs.renameSync(native(at), `${native(at)}.real`);
			fs.symlinkSync(`${NATIVE}.real`, native(at));
			return quick();
		},
		backend
	);
	const unreviewed = `${text('install.unreviewed_native_modules')}\n`;
	refused(
		'a source with modules nobody reviewed is refused',
		(at) => {
			fs.mkdirSync(path.join(at.driver, 'native_modules'));
			return quick();
		},
		unreviewed
	);
	refused(
		'a source with a dangling link in their place too',
		(at) => {
			fs.symlinkSync('nowhere', path.join(at.driver, 'native_modules'));
			return quick();
		},
		unreviewed
	);
	const parent = `${text('install.native_bin_parent_unavailable')}\n`;
	refused(
		'a source whose helper folder is a link is refused',
		(at) => {
			fs.renameSync(path.join(at.driver, 'bin'), path.join(at.driver, 'real'));
			fs.symlinkSync('real', path.join(at.driver, 'bin'));
			return quick();
		},
		parent
	);
	for (const [name, file] of [
		['driver', 'linux'],
		['helper', 'linux/bin'],
		['module', 'linux/native_modules']
	])
		refused(
			`a file in the place of the installed ${name} folder is refused`,
			(at) => {
				plant(path.join(at.library, file));
				return quick();
			},
			parent
		);
}

function archivers() {
	refused(
		'without tar nothing is installed',
		(at) => {
			fs.rmSync(path.join(at.programs, 'tar'));
			return quick();
		},
		`${text('install.tar_required')}\n`
	);
}

const file = '_shared/core/i18n/data/locales/en.json';
const hard = (at) => {
	plant(path.join(at.library, file), 'mine\n');
	plant(path.join(at.library, '_shared/hotstrings/data/catalogue/pack.toml'), 'old\n');
	fs.linkSync(path.join(at.library, file), path.join(at.home, 'mine'));
};

/** Links of the user where the driver would be written. */
function links() {
	const linked = (name, file, options, target = 'elsewhere') =>
		refused(
			`a linked ${name} is not written through`,
			(at) => {
				const place = path.join(at.library, file);
				plant(path.join(at.home, 'elsewhere', 'keep'));
				fs.mkdirSync(path.dirname(place), { recursive: true });
				fs.symlinkSync(path.join(at.home, target), place);
				return quick();
			},
			(at) => record('linked-payload', path.join(at.library, file)),
			options
		);
	const source = { checkout: true };
	for (const options of [{}, source]) {
		linked(`driver folder (${options.checkout ? 'checkout' : 'bundle'})`, 'linux', options);
		linked(`common folder (${options.checkout ? 'checkout' : 'bundle'})`, '_shared', options);
	}
	linked('folder of the driver', 'linux/deep');
	linked('file of the driver', 'linux/deep/module.lua', {}, 'elsewhere/keep');
	linked('folder of the common part', '_shared/core');
	linked('dangling file of the driver', 'linux/ergoptia.service', {}, 'nowhere');
	linked('helper folder', 'linux/bin', source);
	linked('helper', `linux/bin/${NATIVE}`, source, 'elsewhere/keep');
	linked('command folder', 'bin');
	linked('command', 'bin/ergopti-hotstrings', {}, 'elsewhere/keep');
	for (const folder of [
		'packages',
		'packages/layout',
		'packages/layout/layouts/catalog',
		'packages/layout/layouts/catalog/common',
		'packages/layout/layouts/catalog/common/deep'
	])
		linked(`folder of the layouts (${folder})`, `linux/${folder}`, source);
	check('a link of the user elsewhere in the library stays', () => {
		const at = plantEarlier();
		fs.symlinkSync('nowhere', path.join(at.library, 'linux', 'mine'));
		assert.equal(at.run(QUICK).status, 0);
		assert.equal(fs.readlinkSync(path.join(at.library, 'linux', 'mine')), 'nowhere');
	});
	refused(
		'a file of the common part that has another name is not written through',
		(at) => {
			hard(at);
			return quick();
		},
		(at) => record('hardlinked-payload', path.join(at.library, file))
	);
	refused(
		'a layout that has another name is not written through',
		(at) => {
			const layout = path.join(
				at.library,
				'linux/packages/layout/layouts/catalog/common/deep/one.json'
			);
			plant(layout, 'mine\n');
			fs.linkSync(layout, path.join(at.home, 'mine'));
			return quick();
		},
		(at) =>
			record(
				'hardlinked-payload',
				path.join(at.library, 'linux/packages/layout/layouts/catalog/common/deep/one.json')
			),
		source
	);
	check('a file of the driver that has another name is replaced, the other name kept', () => {
		const at = plantInstaller(cases);
		const module = path.join(at.library, 'linux', 'deep', 'module.lua');
		plant(module, 'mine\n');
		fs.linkSync(module, path.join(at.home, 'mine'));
		assert.equal(at.run(QUICK).status, 0);
		assert.equal(fs.readFileSync(path.join(at.home, 'mine'), 'utf8'), 'mine\n');
		assert.equal(fs.readFileSync(module, 'utf8'), 'module.lua\n');
	});
}

function linkFailures() {
	for (const [name, script] of [
		['cannot be counted', 'exit 1'],
		['are no number', 'shift 3; for file in "$@"; do echo x; done; exit 0'],
		['are counted for one file alone', 'echo 1; exit 0']
	])
		refused(
			`a common part whose names ${name} is not written`,
			(at) => {
				hard(at);
				at.stub('stat', `[ "$2" != %h ] || { ${script}; }; exec stat "$@"`);
				return quick();
			},
			''
		);
	for (const tree of ['driver', 'common'])
		refused(
			`a ${tree} source that cannot be listed whole is refused`,
			(at) => {
				fs.mkdirSync(path.join(at.library, 'linux'), { recursive: true });
				fs.mkdirSync(path.join(at.library, '_shared'), { recursive: true });
				const root = tree === 'driver' ? at.driver : path.resolve(at.common);
				at.stub('find', `find "$@"; [ "$1" != '${root}' ]`);
				return quick();
			},
			''
		);
}

try {
	copies();
	runtimes();
	sources();
	archivers();
	links();
	linkFailures();
} finally {
	finish();
}
