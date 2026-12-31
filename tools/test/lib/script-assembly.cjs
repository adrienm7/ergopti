// tools/test/lib/script-assembly.cjs

/**
 * ==============================================================================
 * MODULE: Script Assembly Test Helpers
 * DESCRIPTION:
 * The shipped PowerShell workers load C# assemblies built at build time
 * (apps/ergoptia/src/windows/platform/script_native/script_assemblies/assemblies.json, built
 * by tools/build/windows/build_windows_script_assemblies.ps1). A test that runs a
 * worker from a copied folder copies the worker's assemblies with it, and a
 * test that needs a test double inside that C# builds the double from a
 * patched copy of the source into its own folder, never into the checkout.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const ROOT = path.resolve(__dirname, '..', '..', '..');
const SOURCE_DIR = path.join(
	ROOT,
	'apps',
	'ergoptia',
	'src',
	'windows',
	'platform',
	'script_native',
	'script_assemblies'
);
const MANIFEST = JSON.parse(fs.readFileSync(path.join(SOURCE_DIR, 'assemblies.json'), 'utf8'));

/**
 * The manifest entry of a script's assembly, by the assembly's file name.
 * @param {string} name e.g. ergopti_relay_hop.dll
 * @returns {{source: string, output: string, script: string, type: string, references: string[]}}
 */
function entry(name) {
	const found = MANIFEST.assemblies.find((item) => path.posix.basename(item.output) === name);
	if (!found) throw new Error(`No script assembly is named ${name}`);
	return found;
}

/**
 * The built assemblies the scripts of a folder load, by file name.
 * @param {string} folder Repository-relative POSIX folder, e.g. apps/ergoptia/src/windows/vendor.
 * @returns {string[]}
 */
function assembliesOf(folder) {
	return MANIFEST.assemblies
		.filter((item) => path.posix.dirname(item.output) === folder)
		.map((item) => path.posix.basename(item.output));
}

/**
 * Copies built assemblies into a folder a test runs workers from.
 * @param {string[]} names Assembly file names.
 * @param {string} directory Destination folder.
 * @throws {Error} When an assembly was not built (run the builder first).
 */
function copyAssemblies(names, directory) {
	for (const name of names) {
		const built = path.join(ROOT, entry(name).output);
		if (!fs.existsSync(built))
			throw new Error(
				`${built} is not built: run tools/build/windows/build_windows_script_assemblies.ps1`
			);
		fs.copyFileSync(built, path.join(directory, name));
	}
}

/**
 * Builds one assembly from its unchanged checkout source into a test's own
 * folder, never into the checkout, for a test that drives the shipped code.
 * @param {string} name Assembly file name.
 * @param {string} directory Folder the assembly is written to (as `name`).
 * @returns {string} The assembly's path.
 */
function buildAssembly(name, directory) {
	return compile(name, path.join(SOURCE_DIR, entry(name).source), directory);
}

/**
 * Builds a test double of one assembly from its source changed by `patch`,
 * with the same compiler and references as the shipped build.
 * @param {string} name Assembly file name.
 * @param {function(string): string} patch Returns the changed source.
 * @param {string} directory Folder the double is written to (as `name`).
 * @returns {string} The double's path.
 */
function buildDouble(name, patch, directory) {
	const original = fs.readFileSync(path.join(SOURCE_DIR, entry(name).source), 'utf8');
	const changed = patch(original);
	if (changed === original) throw new Error(`The ${name} test double changed nothing`);
	const source = path.join(directory, `${path.parse(name).name}.double.cs`);
	fs.writeFileSync(source, changed);
	return compile(name, source, directory);
}

/**
 * Compiles one C# source with the compiler and references of the shipped build.
 * @param {string} name Assembly file name, which selects the references.
 * @param {string} source Path of the C# source.
 * @param {string} directory Folder the assembly is written to (as `name`).
 * @returns {string} The assembly's path.
 * @throws {Error} When the source does not compile.
 */
function compile(name, source, directory) {
	const item = entry(name);
	const framework = path.join(
		process.env.WINDIR || 'C:\\Windows',
		'Microsoft.NET',
		'Framework64',
		'v4.0.30319'
	);
	const output = path.join(directory, name);
	fs.rmSync(output, { force: true });
	const references = ['mscorlib.dll', ...item.references].map(
		(reference) => `/reference:${path.join(framework, ...reference.split('/'))}`
	);
	const run = spawnSync(
		path.join(framework, 'csc.exe'),
		[
			'/nologo',
			'/noconfig',
			'/nostdlib+',
			'/target:library',
			'/optimize+',
			'/langversion:5',
			`/out:${output}`,
			...references,
			source
		],
		{ encoding: 'utf8' }
	);
	if (run.status !== 0 || !fs.existsSync(output))
		throw new Error(`${name} did not compile from ${source}: ${run.stdout}${run.stderr}`);
	return output;
}

module.exports = {
	MANIFEST,
	SOURCE_DIR,
	entry,
	assembliesOf,
	copyAssemblies,
	buildAssembly,
	buildDouble
};
