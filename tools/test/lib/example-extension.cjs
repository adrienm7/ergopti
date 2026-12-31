// tools/test/lib/example-extension.cjs

/**
 * ==============================================================================
 * MODULE: The Example Extension Stays Out Of The Packages
 * DESCRIPTION:
 * The documentation shows the demo extension (maintainer, 2026-12-31) and no
 * application ships it. Each package is built from a list of repository trees:
 * none of them may hold the example or lie inside it, and the compiled Windows
 * application may include no menu of an extension.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');

const buildFile = (name) => fs.readFileSync(repoPaths.abs('tools.build', name), 'utf8');
const asFolder = (tree) => `${tree.replace(/\/+$/, '')}/`;

/** The trees that would put the example into a package. */
function shipsExample(example, trees) {
	const within = (inner, outer) => asFolder(inner).startsWith(asFolder(outer));
	return trees.filter((tree) => within(example, tree) || within(tree, example));
}

/** What Ahk2Exe compiles: the source without the blocks it is told to leave out. */
const compiledSource = (source) =>
	source.replace(/^;@Ahk2Exe-IgnoreBegin$[\s\S]*?^;@Ahk2Exe-IgnoreEnd$/gm, '');

/** Every tree the Linux builder copies, its variables resolved. */
function linuxTrees(script) {
	const roots = { LINUX_SRC: 'ergoptia.linux', SHARED_SRC: 'ergoptia.shared' };
	return [...script.matchAll(/^\s*copy_tree "\$\{(\w+)\}\/([^"]*)"/gm)].map(([, name, rest]) =>
		name === 'REPO_ROOT' ? rest : `${repoPaths.rel(roots[name])}/${rest}`
	);
}

/** The trees each system's package is built from. */
const packages = () => ({
	Windows: JSON.parse(buildFile('windows_bundle_manifest.json')).include.map(({ source }) =>
		repoPaths.expand(source)
	),
	macOS: JSON.parse(buildFile('macos-bundle-manifest.json')).trees.map(({ source }) => source),
	Linux: linuxTrees(buildFile('build-linux-driver.sh'))
});

/**
 * What puts the example into an application, or keeps this check from seeing it.
 * @param {string} example The example's folder, from the repository's root.
 * @param {string} entry The source of the Windows entry point.
 * @returns {string[]} One sentence per problem.
 */
function examplePackageProblems(example, entry) {
	const problems = [];
	const shared = asFolder(repoPaths.rel('ergoptia.shared'));
	for (const [system, trees] of Object.entries(packages())) {
		if (!trees.some((tree) => asFolder(tree) === shared))
			problems.push(
				`${system}: the package lists no shared tree; this check reads the wrong list.`
			);
		const shipped = shipsExample(example, trees);
		for (const tree of shipped)
			problems.push(`${system}: the package ships ${tree}, which holds the example extension.`);
		const holder = path.posix.dirname(path.posix.dirname(example));
		if (shipsExample(example, [...trees, holder]).length === shipped.length)
			problems.push(`${system}: a tree that holds the example extension is not seen.`);
	}
	if (/#Include[^\r\n]*extensions[\\/]/.test(compiledSource(entry)))
		problems.push('the compiled Windows application includes an extension menu.');
	return problems;
}

module.exports = Object.freeze({ examplePackageProblems });
