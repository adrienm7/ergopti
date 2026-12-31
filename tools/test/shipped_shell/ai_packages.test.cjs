// tools/test/shipped_shell/ai_packages.test.cjs

/**
 * ==============================================================================
 * MODULE: AI Package Installers
 * DESCRIPTION:
 * The scripts that add something to a managed Python: the Ollama runtime by
 * ensure-ollama-native-deps.sh, and the wheels of ensure-managed-pyobjc.sh,
 * verified, installed offline, imported, then named.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { plantAi, quote, sha256 } = require('./lib/ai_world.cjs');
const { plantMac, stages } = require('./lib/bootstrap_world.cjs');

linuxOnly('AI Package Installers');

const cases = openCases('ai package installers');
const { check, plant, finish } = cases;
const plantBare = (program) => plantMac(cases, program);

const OLLAMA = 'ensure-ollama-native-deps.sh';
const LIMIT = { ERGOPTI_BOOTSTRAP_TIMEOUT_MS: '90500' };

/** The two installers that need a Python, each with its own last step. */
function ollamaInstallations() {
	check('the Ollama runtime is installed by the managed Python', () => {
		const at = plantBare();
		const run = at.run(OLLAMA, [], { ...LIMIT, ERGOPTI_BOOTSTRAP_PYTHON: '/usr/bin/true' });
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.stdout, 'OLLAMA_INSTALLING\nOLLAMA_VERIFIED\nOLLAMA_INSTALLED\n');
		assert.deepEqual(stages(run.stderr, 'OLLAMA-DEPS'), ['python_bootstrap', 'runtime_install']);
		assert.deepEqual(at.calls('python3'), [
			[
				...[path.join(at.engine, 'ollama', 'managed_ollama_runtime.py'), 'install'],
				...['--timeout', '90', '--idle-timeout', '60', '--connect-timeout', '30'],
				...['--minimum-bytes-per-second', '1024']
			]
		]);
	});
	const ended = (name, arrange, said, status, options = LIMIT) =>
		check(name, () => {
			const at = plantBare();
			arrange(at);
			const run = at.run(OLLAMA, [], options);
			assert.deepEqual([run.status, run.stdout], [status, 'OLLAMA_INSTALLING\n']);
			assert.ok(run.stderr.endsWith(`[OLLAMA-DEPS] ERROR: stage ${said}.\n`), run.stderr);
		});
	ended(
		'a runtime that is refused is told with its stage',
		(at) => {
			at.env.PYTHON_PROGRAM = path.join(at.base, 'refusing');
			fs.writeFileSync(at.env.PYTHON_PROGRAM, '#!/bin/bash\nexit 5\n', { mode: 0o755 });
		},
		'runtime_install ended with exit 5',
		5
	);
	ended(
		'a runtime that is killed is told with its signal',
		(at) => {
			at.env.PYTHON_PROGRAM = path.join(at.base, 'killed');
			fs.writeFileSync(at.env.PYTHON_PROGRAM, '#!/bin/bash\nkill -9 $$\n', { mode: 0o755 });
		},
		'runtime_install ended with exit 137 (signal SIGKILL)',
		137
	);
	ended(
		'a Python that does not come is told with its stage',
		(at) => at.stub('curl', 'exit 22'),
		'uv_download ended with exit 1',
		1
	);
	check('without its time limit nothing is installed', () => {
		const at = plantBare();
		const run = at.run(OLLAMA);
		assert.notEqual(run.status, 0);
		assert.match(run.stderr, /native bootstrap owner budget is missing/);
		assert.deepEqual(at.calls('python3'), []);
	});
}

function installerPlaces() {
	for (const [name, script, env] of [
		['Ollama', OLLAMA, LIMIT],
		['PyObjC', 'ensure-managed-pyobjc.sh', {}]
	]) {
		check(`the verified copy of the ${name} installer finds its folder`, () => {
			const at = plantBare();
			const copy = path.join(at.base, 'copy.sh');
			fs.renameSync(path.join(at.engine, script), copy);
			fs.symlinkSync(copy, path.join(at.engine, script));
			const given = { ...env, ERGOPTI_BOOTSTRAP_SCRIPT_DIR: at.engine };
			const start = (snapshot) =>
				at.source([], `/bin/bash ${quote(copy)}; exit $?`, {
					...given,
					ERGOPTI_BOOTSTRAP_SNAPSHOT: snapshot
				});
			assert.ok(
				start(copy).stderr.includes('stage: python_bootstrap') || start(copy).status === 78
			);
			assert.match(start('/other').stderr, /network-retry\.sh: No such file/);
			const nowhere = at.source([], `/bin/bash ${quote(copy)}; exit $?`, {
				...env,
				ERGOPTI_BOOTSTRAP_SNAPSHOT: copy
			});
			assert.match(nowhere.stderr, /network-retry\.sh: No such file/);
		});
	}
	check('the Ollama already found is only looked at', () => {
		const at = plantAi(cases);
		const run = (args, env) => {
			const { status, stdout, stderr } = at.run('ensure-ollama-deps.sh', args, env);
			return [status, stdout, stderr];
		};
		const NONE =
			'[OLLAMA-DEPS] ERROR: No resolved Ollama executable; this script never downloads one.\n';
		const GONE =
			'[OLLAMA-DEPS] ERROR: The driver-resolved Ollama executable is no longer executable.\n';
		assert.deepEqual(run([]), [64, '', NONE]);
		assert.deepEqual(run([''], { ERGOPTI_BOOTSTRAP_OLLAMA_RESOLVED_BIN: '' }), [64, '', NONE]);
		assert.deepEqual(run(['/absent']), [1, '', GONE]);
		assert.deepEqual(run(['/bin/true']), [0, '', '']);
		assert.deepEqual(run([], { ERGOPTI_BOOTSTRAP_OLLAMA_RESOLVED_BIN: '/bin/true' }), [0, '', '']);
		assert.deepEqual(run(['/absent'], { ERGOPTI_BOOTSTRAP_OLLAMA_RESOLVED_BIN: '/bin/true' }), [
			1,
			'',
			GONE
		]);
	});
}

const SCRIPT = 'ensure-managed-pyobjc.sh';
/** A Mac whose Python answers for the manifest, and whose uv installs its wheels. */
function plantWheels(rows = null) {
	const at = plantBare(
		[`case "$3" in *json*) cat '${'$'}{STORE}/rows' ;; esac`, 'exit 0']
			.join('\n')
			.replaceAll("'${STORE}/rows'", '"$STORE/rows"')
	);
	const wheel = (name) => {
		const url = `https://files.pythonhosted.org/${name}`;
		at.serve(url, `${name}\n`);
		return `wheel\t${name}\t${url}\t${sha256(`${name}\n`)}\t${name.length + 1}\n`;
	};
	plant(path.join(at.engine, 'managed-pyobjc.json'), '{}\n');
	fs.writeFileSync(
		path.join(at.env.STORE, 'rows'),
		rows ?? `${wheel('a.whl')}${wheel('b.whl')}import\tobjc\nimport\tAppKit\n`
	);
	at.link = path.join(at.root, 'app-cloner', 'python3');
	return at;
}
const stopped = (name, arrange, status, stage, rows) =>
	check(name, () => {
		const at = plantWheels(rows);
		arrange(at);
		const run = at.run(SCRIPT);
		assert.deepEqual([run.status, run.stdout], [status, ''], run.stderr);
		if (stage)
			assert.ok(
				run.stderr.endsWith(`[PYOBJC] ERROR: stage ${stage} ended with exit ${status}.\n`),
				run.stderr
			);
		assert.deepEqual(fs.readdirSync(at.temporary), []);
	});

/** The wheels App Cloner needs. */
function wheels() {
	check('the wheels are downloaded, installed offline, imported, then named', () => {
		const at = plantWheels();
		const run = at.run(SCRIPT, [], { ERGOPTI_BOOTSTRAP_PYTHON: '/usr/bin/true' });
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.stdout, `PYOBJC_READY\t${at.link}\n`);
		assert.deepEqual(stages(run.stderr, 'PYOBJC'), [
			...['python_bootstrap', 'manifest', 'download_a.whl', 'download_b.whl', 'install'],
			...['import_check', 'stable_link']
		]);
		const install = at.calls('uv').at(-1);
		assert.deepEqual(install.slice(0, -2), [
			...['pip', 'install', '--python', at.python, '--break-system-packages', '--no-deps'],
			...['--no-index', '--offline', '--no-config', '--reinstall']
		]);
		assert.deepEqual(
			install.slice(-2).map((file) => path.basename(file)),
			['a.whl', 'b.whl']
		);
		assert.deepEqual(at.calls('python3').at(-1).slice(3), ['objc', 'AppKit']);
		assert.equal(fs.readlinkSync(at.link), at.python);
		assert.deepEqual(fs.readdirSync(at.temporary), []);
		assert.deepEqual(fs.readdirSync(path.dirname(at.link)), ['python3']);
	});
	const manifest = (at) => path.join(at.engine, 'managed-pyobjc.json');
	stopped('without its list nothing is installed', (at) => fs.rmSync(manifest(at)), 78, 'start');
	stopped(
		'a linked list is not read',
		(at) => {
			fs.renameSync(manifest(at), `${manifest(at)}.real`);
			fs.symlinkSync(`${manifest(at)}.real`, manifest(at));
		},
		78,
		'start'
	);
	stopped(
		'a list Python refuses is refused',
		(at) => at.hook('python3', 'echo "import	x"; exit 1', 1),
		78,
		'manifest'
	);
	stopped('an unknown row is refused', () => {}, 78, 'manifest', 'other\tx\n');
	stopped('a list without a wheel is refused', () => {}, 78, 'manifest', 'import\tobjc\n');
	stopped(
		'a wheel that does not come stops there',
		() => {},
		22,
		'download_c.whl',
		'wheel\tc.whl\thttps://x/c.whl\tx\t1\n'
	);
	stopped('wheels that uv refuses stop there', (at) => at.hook('uv', 'exit 6', 3), 6, 'install');
	stopped(
		'wheels that do not import are not named',
		(at) => at.hook('python3', 'exit 4', 2),
		4,
		'import_check'
	);
	check('a list without a module to import is refused', () => {
		const at = plantWheels('');
		const url = 'https://files.pythonhosted.org/a.whl';
		at.serve(url, 'x');
		fs.writeFileSync(path.join(at.env.STORE, 'rows'), `wheel\ta.whl\t${url}\tx\t1\n`);
		assert.equal(at.run(SCRIPT).status, 78);
	});
	check('a linked folder for the name is not written in', () => {
		const at = plantWheels();
		fs.mkdirSync(at.root, { recursive: true });
		fs.mkdirSync(path.join(at.base, 'elsewhere'));
		fs.symlinkSync(path.join(at.base, 'elsewhere'), path.dirname(at.link));
		assert.equal(at.run(SCRIPT).status, 78);
		assert.deepEqual(fs.readdirSync(path.join(at.base, 'elsewhere')), []);
	});
}

function wheelLinks() {
	check('an earlier name is replaced', () => {
		const at = plantWheels();
		plant(path.join(at.root, 'app-cloner', 'keep'));
		fs.symlinkSync('/old', at.link);
		assert.equal(at.run(SCRIPT).status, 0);
		assert.equal(fs.readlinkSync(at.link), at.python);
	});
	check('a name that is not the one asked for is refused', () => {
		const at = plantWheels();
		at.stub(
			'mv',
			'case "$3" in */python3) rm "$2"; ln -s /other "$3"; exit 0 ;; esac; exec mv "$@"'
		);
		assert.equal(at.run(SCRIPT).status, 78);
	});
}

try {
	ollamaInstallations();
	installerPlaces();
	wheels();
	wheelLinks();
} finally {
	finish();
}
