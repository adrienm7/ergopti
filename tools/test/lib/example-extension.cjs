// tools/test/lib/example-extension.cjs

/**
 * ==============================================================================
 * MODULE: The Example Extension Stays Out Of The Packages
 * DESCRIPTION:
 * The documentation shows the demo extension (maintainer, 2026-12-31) and no
 * application ships it. Each package copies the shared tree, which holds the
 * example, and leaves out the folders its manifest names: the example is one of
 * them, and the compiled Windows application includes no menu of an extension.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('#paths');

const manifestOf = (name) =>
	repoPaths.expandData(JSON.parse(fs.readFileSync(repoPaths.abs('tools.build', name), 'utf8')));

/** What Ahk2Exe compiles: the source without the blocks it is told to leave out. */
const compiledSource = (source) =>
	source.replace(/^;@Ahk2Exe-IgnoreBegin$[\s\S]*?^;@Ahk2Exe-IgnoreEnd$/gm, '');

/** The names each system's package gives the example, and the globs it leaves out. */
function packages(example) {
	const windows = manifestOf('windows/windows_bundle_manifest.json');
	const macos = manifestOf('macos/macos-bundle-manifest.json');
	const linux = manifestOf('linux/linux-bundle-manifest.json');
	const patterns = ({ exclude }) => exclude.flatMap((group) => group.patterns ?? group.globs);
	const inShared = example.slice(repoPaths.rel('ergoptia.shared').length + 1);
	return {
		Windows: { name: example, left: patterns(windows) },
		macOS: { name: example.split('/').slice(1).join('/'), left: patterns(macos) },
		Linux: { name: `_shared/${inShared}`, left: patterns(linux) }
	};
}

/** Whether a glob names a whole folder that holds a path: « a/b/** », or any-depth « b » at any depth. */
function leavesOut(glob, name) {
	if (!glob.endsWith('/**')) return false;
	const folder = glob.slice(0, -'**'.length);
	return folder.startsWith('**/')
		? `/${name}/`.includes(folder.slice('**'.length))
		: `${name}/`.startsWith(folder);
}

/**
 * What puts the example into an application, or keeps this check from seeing it.
 * @param {string} example The example's folder, from the repository's root.
 * @param {string} entry The source of the Windows entry point.
 * @returns {string[]} One sentence per problem.
 */
function examplePackageProblems(example, entry) {
	const problems = [];
	if (!example.startsWith(`${repoPaths.rel('ergoptia.shared')}/`))
		problems.push('the example extension left the shared tree; this check reads the wrong lists.');
	for (const [system, { name, left }] of Object.entries(packages(example))) {
		if (!left.some((glob) => leavesOut(glob, name)))
			problems.push(`${system}: the package ships ${name}, the example extension.`);
		if (left.some((glob) => leavesOut(glob, name.split('/')[0])))
			problems.push(`${system}: the package leaves the whole shared tree out.`);
	}
	if (/#Include[^\r\n]*extensions[\\/]/.test(compiledSource(entry)))
		problems.push('the compiled Windows application includes an extension menu.');
	return problems;
}

module.exports = Object.freeze({ examplePackageProblems });
