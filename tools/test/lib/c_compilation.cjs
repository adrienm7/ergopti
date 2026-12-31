// tools/test/lib/c_compilation.cjs

/**
 * ==============================================================================
 * MODULE: C Compilation
 * DESCRIPTION:
 * Turns the C programs of c_programs.cjs into compiler command lines, cases and
 * arguments, and prepares the pinned Duktape one of them needs.
 *
 * FEATURES & RATIONALE:
 * 1. The Duktape archive is the one the PAC build pins: it is downloaded once,
 *    its digest checked, and prepared by that build's own script.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');
const { DUKTAPE, MINGW, SHIPPED } = require('./c_programs.cjs');

let prepared = null;

/** Runs a command and fails with what it said. */
function must(command, args) {
	const result = spawnSync(command, args, { encoding: 'utf8', maxBuffer: Infinity });
	if (result.error) throw new Error(`${command} could not run: ${result.error.message}`);
	if (result.status !== 0)
		throw new Error(`${command} ${args.join(' ')} failed:\n${result.stdout}${result.stderr}`);
	return result.stdout;
}

/**
 * The folder holding the pinned Duktape and the header the PAC build generates,
 * made as that build does; the archive is downloaded once and its digest checked.
 */
function duktapeFolder() {
	if (prepared) return prepared;
	const catalogue = rel('ergoptia.shared', 'core/network/data/linux_native_runtime.json');
	const pins = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, catalogue), 'utf8'));
	const { url, sha256 } = pins.network_runtime.portable.flatpak_sources.duktape;
	const cache = path.join(
		process.env.XDG_CACHE_HOME || path.join(os.homedir(), '.cache'),
		'ergopti-duktape'
	);
	const archive = path.join(cache, `${sha256}.tar.xz`);
	const digest = (file) => createHash('sha256').update(fs.readFileSync(file)).digest('hex');
	fs.mkdirSync(cache, { recursive: true });
	if (!fs.existsSync(archive)) {
		const partial = `${archive}.${process.pid}`;
		must('curl', ['-fsSL', '--retry', '4', '-o', partial, url]);
		if (digest(partial) !== sha256) {
			fs.rmSync(partial);
			throw new Error(`the sha256 of ${url} is not the pinned one`);
		}
		fs.renameSync(partial, archive);
	}
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-duktape-'));
	process.once('exit', () => fs.rmSync(folder, { recursive: true, force: true }));
	const script = path.join(REPO_ROOT, rel('tools', 'build/prepare_network_pac_sources.py'));
	// The receipt names the compiler's own source; nothing here compiles with it.
	const compiler = path.join(REPO_ROOT, rel('tools', 'build/build_windows_nav_owner.ps1'));
	must('python3', [
		script,
		'--repo',
		REPO_ROOT,
		'--archive',
		archive,
		'--output',
		folder,
		'--msvc-function',
		compiler
	]);
	prepared = folder;
	return folder;
}

/** An absolute path of a tree; a folder of the host stays what it is. */
function located(file, root) {
	if (file === DUKTAPE || file.startsWith(`${DUKTAPE}/`))
		return duktapeFolder() + file.slice(DUKTAPE.length);
	return path.isAbsolute(file) ? file : path.join(root, file);
}

const flags = ({ defines = [], includes = [], forced }, root) => [
	...defines.map((name) => `-D${name}`),
	...includes.map((folder) => `-I${located(folder, root)}`),
	...(forced ? ['-include', located(forced, root)] : [])
];

/** What clang is told to read a source as the release does: its flags, and the unit holding it. */
function shippedArguments(file, root) {
	const how = SHIPPED[file];
	if (!how) throw new Error(`${file}: c_programs.cjs does not say how the release compiles it`);
	const target = how.target ? [`--target=${how.target}`] : [];
	return { unit: how.unit || file, args: [...target, '-std=gnu11', ...flags(how, root)] };
}

/** The compiler of a program and what it is given for each source. */
function compilation(program, root) {
	const wine = program.host === 'wine';
	return {
		compiler: wine ? `${MINGW}-gcc` : 'gcc',
		gcov: wine ? `${MINGW}-gcov` : 'gcov',
		args: ['-std=gnu11', '-O0', '-w', '-UNDEBUG', '-pthread', ...flags(program, root)],
		link: [
			...(wine ? ['-static'] : []),
			...(program.doors || []).map((name) => `-Wl,--wrap=${name}`),
			...(program.libraries || []).map((name) => `-l${name}`)
		],
		sources: [program.test, ...program.sources].map((file) => located(file, root)),
		sanitizers: wine
			? []
			: ['-fsanitize=address,undefined', '-fno-sanitize-recover=all', '-fno-omit-frame-pointer']
	};
}

/** The cases a program runs one by one, or a single unnamed one. */
function casesOf(program, root = REPO_ROOT) {
	const source = fs.readFileSync(path.join(root, program.test), 'utf8');
	const table = /\btests\[\] = \{([\s\S]*?)\n\t\};/.exec(source);
	if (!table) return [''];
	const names = [...table[1].matchAll(/\{\s*"([^"\n]+)"\s*,\s*\w+\s*\}/g)].map(([, name]) => name);
	const chosen = names.filter((name) =>
		program.only ? program.only.includes(name) : !program.without?.includes(name)
	);
	if (chosen.length === 0) throw new Error(`${program.test}: its table names no case`);
	return chosen;
}

/** The command line of one case. */
function argumentsOf(program, name, { root, scratch }) {
	const args = (program.args?.(root) || []).map((arg) => (arg === '{scratch}' ? scratch : arg));
	return name ? [...args, name] : args;
}

module.exports = { argumentsOf, casesOf, compilation, shippedArguments };
