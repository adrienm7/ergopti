// tools/test/mutation/tools/test_runners/windows_fetch_and_build.test.js

/**
 * ==============================================================================
 * MODULE: What The Windows Checks Fetch And Build
 * DESCRIPTION:
 * The pinned Ollama release is only unpacked once its hash is the pinned one, and
 * the script assemblies are only used once built. The Windows programs are played.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { REPO, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const digest = (bytes) => createHash('sha256').update(bytes).digest('hex');
const FETCH = tool('test', 'fetch-real-ollama.cjs');
const BYTES = 'the archive';

/** Runs the fetch on a Windows whose curl and PowerShell the test plays. */
async function fetched(
	t,
	{
		archive,
		before = false,
		curl = BYTES,
		args = [],
		platform = 'win32',
		unpack = {},
		status = 0
	} = {}
) {
	const root = temporary(t);
	const home = path.join(root, 'home', 'deep');
	const shared = path.join(root, 'shared');
	fs.mkdirSync(path.join(shared, 'ai/data'), { recursive: true });
	fs.writeFileSync(
		path.join(shared, 'ai/data/ollama_release.json'),
		JSON.stringify({
			version: '9.8',
			assets: { 'windows-amd64': { filename: 'o.zip', bytes: BYTES.length, sha256: digest(BYTES) } }
		})
	);
	if (before) {
		fs.mkdirSync(path.join(home, 'release'), { recursive: true });
		fs.writeFileSync(path.join(home, 'release', 'old.dll'), 'of another version');
	}
	if (archive !== undefined) {
		fs.mkdirSync(home, { recursive: true });
		fs.writeFileSync(path.join(home, 'o.zip'), archive);
	}
	const calls = [];
	const errors = [];
	const console_ = fakeConsole();
	console_.error = (line) => errors.push(line);
	let code = 0;
	load(FETCH, {
		process: fakeProcess({
			platform,
			argv: ['node', FETCH, ...args],
			env: { KEPT: '1' },
			exit: (value) => (code = value)
		}),
		console: console_,
		fakes: {
			fs,
			child_process: {
				spawnSync(command, given, options) {
					calls.push({ command, args: given, options });
					if (command === 'curl.exe') {
						if (status === 0) fs.writeFileSync(given[given.indexOf('-o') + 1], curl);
						return { status };
					}
					fs.writeFileSync(path.join(options.env.ERGOPTI_TARGET, 'ollama.exe'), 'exe');
					return { status: 0, stderr: '', ...unpack };
				}
			},
			'./lib/windows-real-ollama.cjs': { releaseHome: () => home, STAMP_NAME: 'stamp.json' },
			'./lib/windows-owned-runtime.cjs': {
				SHARED: shared,
				POWERSHELL: 'the-powershell',
				sha256File: (file) => digest(fs.readFileSync(file))
			}
		}
	});
	for (
		let turn = 0;
		turn < 200 && code === 0 && console_.out.every((line) => !line.includes('is ready'));
		turn++
	)
		await new Promise((resolve) => setTimeout(resolve, 5));
	return {
		home,
		calls,
		code,
		errors,
		out: console_.out,
		files: fs.existsSync(home) ? fs.readdirSync(home).sort() : null
	};
}

test('the pinned release is fetched, checked, unpacked and stamped', async (t) => {
	const { home, calls, code, out, files } = await fetched(t);
	const archive = path.join(home, 'o.zip');
	const target = path.join(home, 'release');
	const url = 'https://github.com/ollama/ollama/releases/download/v9.8/o.zip';
	assert.equal(code, 0);
	assert.deepEqual(calls[0], {
		command: 'curl.exe',
		args: ['-L', '-sS', '--fail', '-C', '-', '-o', archive, url],
		options: { stdio: 'inherit', windowsHide: true }
	});
	const [, { command, args, options }] = calls;
	assert.deepEqual(
		[command, ...args.slice(0, 4)],
		['the-powershell', '-NoLogo', '-NoProfile', '-NonInteractive', '-Command']
	);
	assert.match(args[4], /An entry leaves the folder\./);
	assert.deepEqual(options, {
		encoding: 'utf8',
		windowsHide: true,
		env: {
			KEPT: '1',
			ERGOPTI_ARCHIVE: archive,
			ERGOPTI_TARGET: target,
			ERGOPTI_SKIP: '^lib\\/ollama\\/(cuda|rocm|vulkan)'
		}
	});
	assert.deepEqual(out, [
		`Downloading ${url} (11 bytes).`,
		`The real Ollama 9.8 is ready in ${target}.`
	]);
	assert.deepEqual(files, ['release', 'stamp.json'], 'the archive is removed');
	assert.equal(
		fs.readFileSync(path.join(home, 'stamp.json'), 'utf8'),
		`${JSON.stringify({ version: '9.8', archive_sha256: digest(BYTES), ollama_sha256: digest('exe') })}\n`
	);
});

test('an archive already whole is not fetched again, one cut short is', async (t) => {
	const kept = await fetched(t, { archive: BYTES, args: ['--keep-archive'] });
	assert.deepEqual(
		[kept.calls.map(({ command }) => command), kept.files],
		[['the-powershell'], ['o.zip', 'release', 'stamp.json']]
	);
	const cut = await fetched(t, { archive: 'the' });
	const again = await fetched(t, { before: true });
	assert.deepEqual(fs.readdirSync(path.join(again.home, 'release')), ['ollama.exe']);
	assert.deepEqual(
		cut.calls.map(({ command }) => command),
		['curl.exe', 'the-powershell']
	);
});

test('nothing is unpacked from another archive, and it is removed', async (t) => {
	const { code, errors, files, calls } = await fetched(t, { archive: 'not archive' });
	assert.deepEqual([code, calls, files], [1, [], []]);
	assert.deepEqual(errors, [
		`Refused and removed: the archive is ${digest('not archive')}, the pin ${digest(BYTES)}.`
	]);
});

test('each step that fails ends the fetch without a stamp', async (t) => {
	const other = await fetched(t, { platform: 'linux' });
	assert.deepEqual(
		[other.code, other.errors, other.files],
		[1, ['The Windows release is for Windows.'], null]
	);
	const download = await fetched(t, { status: 22 });
	assert.deepEqual([download.code, download.errors], [1, ['The download failed with exit 22.']]);
	const unpack = await fetched(t, { unpack: { status: 1, stderr: 'why' } });
	assert.deepEqual([unpack.code, unpack.errors], [1, ['The release did not unpack: why']]);
	assert.ok(!unpack.files.includes('stamp.json'));
});

const ASSEMBLY = tool('test', 'lib', 'script-assembly.cjs');

/** Loads the assemblies' module with a compiler the test plays. */
function assemblies(t, { compiled = { status: 0 }, writes = true, env = {} } = {}) {
	const directory = temporary(t);
	const calls = [];
	const { exports } = load(ASSEMBLY, {
		process: fakeProcess({ env }),
		fakes: {
			fs,
			child_process: {
				spawnSync(command, args, options) {
					calls.push({ command, args, options });
					const out = args.find((one) => one.startsWith('/out:')).slice(5);
					assert.ok(!fs.existsSync(out), 'an older build is gone first');
					if (writes) fs.writeFileSync(out, 'dll');
					return { stdout: 'said ', stderr: 'why', ...compiled };
				}
			}
		}
	});
	return { ...exports, directory, calls };
}

test('each assembly is found by its name and its folder', (t) => {
	const { MANIFEST, SOURCE_DIR, entry, assembliesOf } = assemblies(t);
	const base = (item) => path.posix.basename(item.output);
	for (const item of MANIFEST.assemblies) {
		assert.equal(entry(base(item)), item);
		assert.ok(fs.existsSync(path.join(SOURCE_DIR, item.source)));
	}
	assert.throws(() => entry('none.dll'), { message: 'No script assembly is named none.dll' });
	const folder = path.posix.dirname(MANIFEST.assemblies[0].output);
	assert.deepEqual(
		assembliesOf(folder),
		MANIFEST.assemblies.filter(({ output }) => path.posix.dirname(output) === folder).map(base)
	);
	assert.deepEqual(assembliesOf('none'), []);
});

test('an assembly is compiled from its source with its references alone', (t) => {
	const world = assemblies(t, { env: { WINDIR: '/win' } });
	const item =
		world.MANIFEST.assemblies.find(({ references }) =>
			references.some((one) => one.includes('/'))
		) ?? world.MANIFEST.assemblies[0];
	const name = path.posix.basename(item.output);
	fs.writeFileSync(path.join(world.directory, name), 'old');
	assert.equal(world.buildAssembly(name, world.directory), path.join(world.directory, name));
	const [{ command, args, options }] = world.calls;
	const framework = path.join('/win', 'Microsoft.NET', 'Framework64', 'v4.0.30319');
	assert.equal(command, path.join(framework, 'csc.exe'));
	assert.deepEqual(args, [
		...['/nologo', '/noconfig', '/nostdlib+', '/target:library', '/optimize+', '/langversion:5'],
		`/out:${path.join(world.directory, name)}`,
		...['mscorlib.dll', ...item.references].map((one) => `/reference:${path.join(framework, one)}`),
		path.join(world.SOURCE_DIR, item.source)
	]);
	assert.deepEqual(options, { encoding: 'utf8' });
	const plain = assemblies(t);
	plain.buildAssembly(name, plain.directory);
	assert.ok(plain.calls[0].command.startsWith('C:\\Windows'));
});

test('a build that failed or made nothing is an error', (t) => {
	for (const options of [{ compiled: { status: 1 } }, { writes: false }]) {
		const { MANIFEST, SOURCE_DIR, buildAssembly, directory } = assemblies(t, options);
		const [item] = MANIFEST.assemblies;
		const name = path.posix.basename(item.output);
		assert.throws(() => buildAssembly(name, directory), {
			message: `${name} did not compile from ${path.join(SOURCE_DIR, item.source)}: said why`
		});
	}
});

test('a double is built from a patch that changes something', (t) => {
	const { MANIFEST, buildDouble, directory, calls } = assemblies(t);
	const name = path.posix.basename(MANIFEST.assemblies[0].output);
	assert.throws(() => buildDouble(name, (text) => text, directory), {
		message: `The ${name} test double changed nothing`
	});
	assert.deepEqual(calls, []);
	buildDouble(name, (text) => `${text.trimEnd()}// patched`, directory);
	const source = path.join(directory, `${path.parse(name).name}.double.cs`);
	assert.equal(calls[0].args.at(-1), source);
	assert.ok(fs.readFileSync(source, 'utf8').endsWith('// patched'));
});

test('a built assembly is copied, one that is not built is asked for', (t) => {
	const world = assemblies(t);
	const [item] = world.MANIFEST.assemblies;
	const name = path.posix.basename(item.output);
	const built = path.join(REPO, item.output);
	const has = fs.existsSync(built);
	if (has) {
		world.copyAssemblies([name], world.directory);
		assert.deepEqual(fs.readFileSync(path.join(world.directory, name)), fs.readFileSync(built));
	}
	const copied = [];
	const played = load(ASSEMBLY, {
		fakes: {
			child_process: {},
			fs: { ...fs, existsSync: () => true, copyFileSync: (...given) => copied.push(given) }
		}
	}).exports;
	played.copyAssemblies([name], '/to');
	assert.deepEqual(copied, [[built, path.join('/to', name)]]);
	const absent = load(ASSEMBLY, {
		fakes: { child_process: {}, fs: { ...fs, existsSync: () => false } }
	}).exports;
	assert.throws(() => absent.copyAssemblies([name], '/to'), {
		message: `${built} is not built: run ${tool('build', 'build_windows_script_assemblies.ps1')}`
	});
});
