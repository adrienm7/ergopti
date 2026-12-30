// tools/test/shipped_shell/install_checkout.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install From A Checkout
 * DESCRIPTION:
 * What install.sh does only from the sources: it compiles the archive helper, and
 * LuaJIT's luv where no package brings one, before it touches the installed
 * driver; it copies the parts a checkout keeps in other folders; it stamps the
 * commit; and its receipt lists every one of these files.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { QUICK, NATIVE, digestOf, plantInstaller, text } = require('./lib/install_world.cjs');
const { record, refusals } = require('./lib/install_refusal.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');

linuxOnly('Linux Install From A Checkout');

const cases = openCases('linux install from a checkout');
const { check, plant, finish } = cases;
const SOURCE = { checkout: true };
const LUV = 'linux/native_modules/luv.so';
const HELPER = `linux/bin/${NATIVE}`;
const refused = refusals(cases);
const plantCheckout = () => plantInstaller(cases, SOURCE);
const builds = (at) => fs.readdirSync(at.temporary).map((name) => path.join(at.temporary, name));

/** The receipt lists every file of the library, once, with its digest. */
function assertReceipt(at) {
	const listed = fs
		.readFileSync(at.receipt, 'utf8')
		.trim()
		.split('\n')
		.map((row) => row.split('\t')[1]);
	assert.equal(new Set(listed).size, listed.length, 'each path once');
	const inside = listed.filter((name) => !name.startsWith('@')).sort();
	const files = Object.keys(at.files(at.library)).filter((name) => name !== '.ergopti-owned-files');
	assert.deepEqual(inside, files.sort());
	for (const name of inside)
		assert.equal(at.rows()[name], digestOf(path.join(at.library, name)), name);
}

function helpers() {
	check('the helper is compiled, installed and listed; a fixture of the checkout never is', () => {
		const at = plantCheckout();
		plant(path.join(at.driver, 'bin', NATIVE), 'fixture\n');
		const run = at.run(QUICK);
		assert.deepEqual([run.status, run.stderr], [0, 'noise of bytecode\n']);
		assert.equal(at.files(at.library)[HELPER], '755 built helper\n');
		assertReceipt(at);
		assert.deepEqual(fs.readdirSync(at.temporary), [], 'no build folder is left');
		const [call] = at.calls('build_native_output');
		assert.deepEqual(call.slice(0, 3), [
			'--source-directory',
			path.join(at.driver, 'updater', 'native'),
			'--output-directory'
		]);
	});
	check('a relative temporary folder is made absolute for the build', () => {
		const at = plantCheckout();
		assert.equal(at.run(QUICK, { TMPDIR: 'temporary' }).status, 0);
		assert.equal(path.dirname(at.calls('build_native_output')[0][3]), at.temporary);
	});
	const kept = (name, arrange, said) =>
		check(name, () => {
			const at = plantCheckout();
			arrange(at);
			const run = at.run(QUICK);
			assert.deepEqual([run.status, run.stderr], [1, said(at)]);
			assert.deepEqual(at.files(), {});
		});
	kept(
		'a build that fails keeps its folder and names it',
		(at) => at.stub('build_native_output', 'exit 3'),
		(at) => `${text('install.native_build_refused', builds(at)[0])}\n`
	);
	const backend = () => `${text('install.native_backend_unavailable')}\n`;
	kept(
		'a build that gives nothing is refused',
		(at) => at.stub('build_native_output', 'exit 0'),
		backend
	);
	kept(
		'a build that gives a link is refused',
		(at) => at.stub('build_native_output', `echo x > "$4/x"; ln -s x "$4/${NATIVE}"`),
		backend
	);
	const builder = (at) => path.join(at.source, 'tools', 'build', 'build-linux-native-output.sh');
	const missing = `${text('install.native_helper_unavailable')}\n`;
	const quick = { args: QUICK };
	refused(
		'a checkout without the builder is refused',
		(at) => {
			fs.rmSync(builder(at));
			return quick;
		},
		missing,
		SOURCE
	);
	refused(
		'a linked builder is refused',
		(at) => {
			fs.renameSync(builder(at), `${builder(at)}.real`);
			fs.symlinkSync(`${builder(at)}.real`, builder(at));
			return quick;
		},
		missing,
		SOURCE
	);
}

/** A checkout needs a C compiler; the package manager brings it. */
function toolchains() {
	const PACKAGES = {
		'apt-get': ['gcc', 'libc6-dev', 'linux-libc-dev'],
		dnf: ['gcc', 'glibc-devel', 'kernel-headers'],
		zypper: ['gcc', 'glibc-devel', 'linux-glibc-devel'],
		pacman: ['gcc', 'glibc', 'linux-api-headers'],
		apk: ['gcc', 'musl-dev', 'linux-headers']
	};
	const plantBare = (manager) => {
		const at = plantCheckout();
		at.lacks('cc');
		const packages = PACKAGES[manager] ?? [];
		at.packages(Object.fromEntries(packages.map((name) => [name, name === 'gcc' ? 'x' : 'cc'])));
		at.manager(manager);
		at.asked = () =>
			at
				.calls('sudo')
				.filter((call) => call[0] === manager)
				.map((call) => call.at(-1));
		return at;
	};
	for (const [manager, packages] of Object.entries(PACKAGES))
		check(`${manager} brings the compiler`, () => {
			const at = plantBare(manager);
			assert.equal(at.run(['--no-service']).status, 0);
			assert.deepEqual(at.asked(), packages);
			assert.equal(at.files(at.library)[HELPER], '755 built helper\n');
		});
	const stops = (name, arrange, said, asked) =>
		check(name, () => {
			const at = plantBare('apt-get');
			arrange(at);
			const run = at.run(['--no-service']);
			assert.deepEqual([run.status, run.stderr], [1, said]);
			assert.deepEqual(at.asked(), asked);
			assert.deepEqual([at.files(), at.calls('build_native_output')], [{}, []]);
		});
	const none = `${text('install.native_build_prereqs_unavailable')}\n`;
	stops(
		'without a package manager the compiler is asked of the user',
		(at) => fs.rmSync(path.join(at.tools, 'apt-get')),
		none,
		[]
	);
	check('Void names no compiler', () => {
		const at = plantBare('xbps-install');
		const run = at.run(['--no-service']);
		assert.deepEqual([run.status, run.stderr, at.asked()], [1, none, []]);
	});
	stops(
		'packages that bring no compiler are not believed',
		(at) => at.packages({ 'libc6-dev': 'x', 'linux-libc-dev': 'x' }),
		`source-build-toolchain-unavailable: ${text('install.source_toolchain_unavailable')}\n`,
		PACKAGES['apt-get']
	);
	stops(
		'a compiler package that fails stops there',
		(at) => fs.rmSync(path.join(at.base, 'packages', 'gcc')),
		'',
		['gcc']
	);
	for (const file of ['archive_publication.c', 'archive_publication.h']) {
		const source = (at) => path.join(at.driver, 'updater', 'native', file);
		stops(`a checkout without ${file} is not compiled`, (at) => fs.rmSync(source(at)), '', []);
		stops(
			`a linked ${file} is not compiled`,
			(at) => {
				fs.renameSync(source(at), `${source(at)}.real`);
				fs.symlinkSync(`${file}.real`, source(at));
			},
			'',
			[]
		);
	}
	check('--no-deps leaves the compiler to the user', () => {
		const at = plantBare('apt-get');
		assert.equal(at.run(QUICK).status, 0);
		assert.deepEqual(at.asked(), []);
	});
}

const PACKAGES = [
	...['git', 'gcc', 'glibc-devel', 'make', 'cmake', 'pkgconf-pkg-config', 'luajit-devel'],
	...['glib-networking', 'gsettings-desktop-schemas', 'dconf']
];
/** A Fedora where the network works once LuaJIT finds the luv that was built. */
function plantFedora() {
	const at = plantCheckout();
	at.lacks('network');
	at.manager('dnf');
	at.packages(Object.fromEntries(PACKAGES.map((name) => [name, 'x'])));
	at.hook(
		'luajit',
		`case "$1" in *runtime_probe.lua) stage="\${LUA_CPATH%%/\\?.so;*}"; [ -f "$stage/luv.so" ] && exit 0; exit 1 ;; esac`
	);
	at.asked = () =>
		at
			.calls('sudo')
			.filter((call) => call[0] === 'dnf')
			.map((call) => call.at(-1));
	return at;
}
const stops = (name, arrange, said, asked = PACKAGES) =>
	check(name, () => {
		const at = plantFedora();
		arrange(at);
		const run = at.run(['--no-service']);
		assert.deepEqual([run.status, run.stderr], [1, typeof said === 'function' ? said(at) : said]);
		assert.deepEqual(at.asked(), asked);
		assert.deepEqual(at.files(), {});
	});

/** Fedora has no luv for LuaJIT: the checkout builds it. */
function luvBuilds() {
	check('luv is built from its named source, installed and listed', () => {
		const at = plantFedora();
		const run = at.run(['--no-service'], { LUA_CPATH: '/own/?.so' });
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(at.asked(), PACKAGES);
		const [[stage, ...rest], ...more] = at.calls('build_native_luv');
		assert.deepEqual(more, []);
		assert.deepEqual(rest, [
			'https://github.com/luvit/luv.git',
			'26e62e49b0230891ece45a78cc1f63c074e60020',
			...['-DLUA_BUILD_TYPE=System', '-DWITH_LUA_ENGINE=LuaJIT', '-DBUILD_MODULE=ON'],
			...['-DBUILD_SHARED_LIBS=OFF', '-DBUILD_STATIC_LIBS=OFF', '-DWITH_SHARED_LIBUV=OFF']
		]);
		assert.equal(at.files(at.library)[LUV], '755 built luv\n');
		assertReceipt(at);
		assert.ok(run.stdout.includes(`\n${text('install.network_build_evidence', stage)}\n`));
		assert.deepEqual(builds(at), [stage], 'the evidence of the build stays');
	});
	check('a luv that was built is kept by an update that needs none, and stays listed', () => {
		const at = plantFedora();
		assert.equal(at.run(['--no-service']).status, 0);
		assert.equal(at.run(QUICK).status, 0);
		assert.equal(at.files(at.library)[LUV], '755 built luv\n');
		assertReceipt(at);
	});
	check('a luv the user changed is no longer ours', () => {
		const at = plantFedora();
		assert.equal(at.run(['--no-service']).status, 0);
		fs.appendFileSync(path.join(at.library, LUV), 'mine\n');
		assert.equal(at.run(QUICK).status, 0);
		assert.ok(!(LUV in at.rows()));
		assert.equal(at.files(at.library)[LUV], '755 built luv\nmine\n');
	});
	check('a luv replaced by a link is no longer ours', () => {
		const at = plantFedora();
		assert.equal(at.run(['--no-service']).status, 0);
		const file = path.join(at.library, LUV);
		fs.renameSync(file, path.join(at.home, 'luv.so'));
		fs.symlinkSync(path.join(at.home, 'luv.so'), file);
		assert.equal(at.run(QUICK).status, 0);
		assert.ok(!(LUV in at.rows()));
	});
	for (const [name, root] of [
		['with a sign Lua reads', (at) => path.join(at.base, 'a;b')],
		['with the other one', (at) => path.join(at.base, 'a?b')],
		['that is relative', () => 'temporary']
	])
		check(`a temporary folder ${name} is not used for luv`, () => {
			const at = plantFedora();
			for (const folder of ['a;b', 'a?b']) fs.mkdirSync(path.join(at.base, folder));
			const run = at.run(['--no-service'], { TMPDIR: root(at) });
			assert.equal(run.status, 0, run.stderr);
			const [[stage]] = at.calls('build_native_luv');
			assert.equal(path.dirname(stage), '/tmp');
			fs.rmSync(stage, { recursive: true });
		});
	stops(
		'a luv that does not build is told, its folder kept',
		(at) => at.stub('build_native_luv', 'exit 1'),
		(at) => `${text('install.network_build_refused', builds(at)[0])}\n`
	);
	stops('a build without luv is refused', (at) => at.stub('build_native_luv', 'exit 0'), '');
	stops(
		'a build that gives a link is refused',
		(at) => at.stub('build_native_luv', 'echo x > "$1/x"; ln -s x "$1/luv.so"'),
		''
	);
	stops(
		'a luv that does not load is refused',
		(at) => at.hook('luajit', 'case "$1" in *runtime_probe.lua) exit 1 ;; esac'),
		''
	);
}

function luvFailures() {
	stops(
		'a package that fails stops before the build',
		(at) => fs.rmSync(path.join(at.base, 'packages', 'make')),
		'',
		PACKAGES.slice(0, 4)
	);
	const builder = (at) => path.join(at.driver, 'install', 'build_native_luv.sh');
	stops('a checkout without the builder asks for nothing', (at) => fs.rmSync(builder(at)), '', []);
	stops(
		'a linked builder is not run',
		(at) => {
			fs.renameSync(builder(at), `${builder(at)}.real`);
			fs.symlinkSync('build_native_luv.sh.real', builder(at));
		},
		'',
		[]
	);
	stops(
		'modules nobody reviewed stop before the packages',
		(at) => fs.mkdirSync(path.join(at.driver, 'native_modules')),
		`${text('install.unreviewed_native_modules')}\n`,
		[]
	);
	check('another distribution takes its package', () => {
		const at = plantFedora();
		at.manager('apt-get');
		fs.rmSync(path.join(at.base, 'hooks', 'luajit'));
		at.packages({ 'lua-luv': 'network' });
		assert.equal(at.run(['--no-service']).status, 0);
		assert.deepEqual(at.calls('build_native_luv'), []);
		assert.ok(at.calls('sudo').some((call) => call.at(-1) === 'lua-luv'));
	});
	for (const [name, file] of [
		['folder', 'linux/native_modules'],
		['file', LUV]
	])
		check(`a linked luv ${name} is not written through`, () => {
			const at = plantFedora();
			const place = path.join(at.library, file);
			fs.mkdirSync(path.dirname(place), { recursive: true });
			plant(path.join(at.home, 'elsewhere', 'keep'));
			fs.symlinkSync(path.join(at.home, 'elsewhere'), place);
			const before = at.files();
			const run = at.run(['--no-service']);
			assert.equal(run.status, 1);
			assert.equal(
				run.stderr,
				name === 'file'
					? record('linked-payload', place)
					: `${text('install.native_bin_parent_unavailable')}\n`
			);
			assert.deepEqual(at.files(), before);
		});
	for (const program of ['mv', 'install'])
		check(`a luv that ${program} does not publish leaves no half file`, () => {
			const at = plantFedora();
			at.stub(
				program,
				`case "\${@: -1}" in */native_modules/*) exit 1 ;; esac; exec ${program} "$@"`
			);
			assert.equal(at.run(['--no-service']).status, 1);
			assert.deepEqual(fs.readdirSync(path.join(at.library, 'linux', 'native_modules')), []);
		});
}

/** A checkout that is a Git repository, as this one is, or a folder inside another. */
const plantRepository = (top) => {
	const at = plantCheckout();
	at.stub('git', `echo '${top ?? at.source}'; echo noise >&2`);
	return at;
};

/** The parts a checkout keeps in other folders, and its commit. */
function parts() {
	check('the layouts and the keyboard installer are copied and listed', () => {
		const at = plantCheckout();
		assert.equal(at.run(QUICK).status, 0);
		const files = at.files(at.library);
		for (const name of [
			'linux/packages/layout/layouts/catalog/common/deep/one.json',
			'linux/xkb_generation/data/key_sym.json',
			'linux/xkb_installation/layout_package.py',
			'linux/xkb_system/v1/a.xkb'
		])
			assert.ok(name in files, name);
		assertReceipt(at);
	});
	check('a keyboard installer that cannot be prepared stops the installation', () => {
		const at = plantCheckout();
		fs.rmSync(path.join(at.source, 'i', 'layout_package.py'));
		assert.equal(at.run(QUICK).status, 1);
		assert.ok(!fs.existsSync(at.command));
		assert.deepEqual(fs.readdirSync(at.temporary).length, 1, 'only the build folder of the helper');
	});
	const STAMP = '_shared/build_stamp.txt';
	check('the installed copy bears the commit of the checkout', () => {
		const at = plantRepository();
		const run = at.run(QUICK, { ERGOPTI_BUILD_VERSION: '9.9.9' });
		assert.deepEqual([run.status, run.stderr], [0, 'noise of bytecode\n']);
		assert.ok(!run.stdout.includes('noise'));
		assert.deepEqual(at.calls('git'), [['-C', at.source, 'rev-parse', '--show-toplevel']]);
		assert.equal(at.files(at.library)[STAMP], '644 commit=x\n');
		assertReceipt(at);
		const [, , write] = at.calls('write_build_stamp');
		assert.deepEqual(write, ['write-checkout', path.join(at.library, '_shared')]);
	});
	check('a stamp is written without the version of the environment', () => {
		const at = plantRepository();
		at.hook('write_build_stamp', `echo "$1=$ERGOPTI_BUILD_VERSION" >> '${at.base}/version'`);
		assert.equal(at.run(QUICK, { ERGOPTI_BUILD_VERSION: '9.9.9' }).status, 0);
		assert.match(fs.readFileSync(path.join(at.base, 'version'), 'utf8'), /^write-checkout=$/m);
	});
	for (const [name, arrange] of [
		['of another repository', (at) => at.stub('git', 'echo /other')],
		['without Git', (at) => fs.rmSync(path.join(at.tools, 'git'))],
		[
			'without the writer',
			(at) => fs.rmSync(path.join(at.source, 'tools', 'build', 'write_build_stamp.sh'))
		]
	])
		check(`a folder ${name} gets no stamp`, () => {
			const at = plantRepository();
			arrange(at);
			assert.equal(at.run(QUICK).status, 0);
			assert.ok(!(STAMP in at.files(at.library)));
			assertReceipt(at);
		});
	check('a stamp of the source is copied, not written again', () => {
		const at = plantRepository();
		plant(path.join(at.common, 'build_stamp.txt'), 'commit=shipped\n');
		assert.equal(at.run(QUICK).status, 0);
		assert.equal(at.files(at.library)[STAMP], '644 commit=shipped\n');
		assertReceipt(at);
	});
	check('a stamp that is a dangling link of the source is left alone', () => {
		const at = plantRepository();
		fs.symlinkSync('nowhere', path.join(at.common, 'build_stamp.txt'));
		assert.equal(at.run(QUICK).status, 0);
		assert.equal(at.files(at.library)[STAMP], 'link nowhere');
	});
}

function partFailures() {
	for (const [name, call] of [
		['names no place in the source', 1],
		['names no place in the copy', 2],
		['cannot be written', 3]
	])
		check(`a stamp that ${name} stops the installation`, () => {
			const at = plantRepository();
			at.hook('write_build_stamp', 'exit 4', call);
			assert.equal(at.run(QUICK).status, 1);
			assert.ok(!fs.existsSync(at.command));
		});
	check('a stamp that cannot be read again stops the installation', () => {
		const at = plantRepository();
		at.hook(
			'write_build_stamp',
			'echo x > "$2/build_stamp.txt"; chmod 0 "$2/build_stamp.txt"; exit 0',
			3
		);
		assert.equal(at.run(QUICK).status, 1);
		assert.ok(!fs.existsSync(at.command));
	});
	for (const [name, script] of [
		['read', `[ -t 0 ] || case "$(readlink /proc/self/fd/0)" in */${NATIVE}) exit 1 ;; esac`],
		['moved', '']
	])
		check(`a receipt of the helper that cannot be ${name} stops the installation`, () => {
			const at = plantCheckout();
			if (script) at.hook('sha256sum', script);
			else at.stub('mv', 'case "$3" in *.ergopti-owned-native.*) exit 1 ;; esac; exec mv "$@"');
			assert.equal(at.run(QUICK).status, 1);
			assert.ok(!fs.existsSync(at.command));
			const left = fs.readdirSync(at.library).filter((file) => file.includes('owned-native'));
			assert.deepEqual(left, []);
		});
}

try {
	helpers();
	toolchains();
	luvBuilds();
	luvFailures();
	parts();
	partFailures();
} finally {
	finish();
}
