// tools/codegen/repository/codegen-embedded-paths.cjs

/**
 * ==============================================================================
 * MODULE: Repository Paths For Compiled Languages
 * DESCRIPTION:
 * Writes every root and anchor of the paths manifest as constants of Swift,
 * Java and Go, each into the package that reads them: these languages cannot
 * load a file of another folder without spelling its path. The languages that
 * read a table at run time are written by codegen-repo-paths.cjs.
 *
 * FEATURES & RATIONALE:
 * 1. Constants, so a shipped program carries the paths it uses and reads no
 *    manifest: the compiler puts each one where it is named and drops the rest.
 * 2. The walk to the repository is for tests and tools only. Swift compiles it
 *    in debug builds, and the Java and Go files belong to no shipped program.
 * 3. Two ids that would take one name stop the generator.
 * 4. A static include or import goes through a generated file beside its source.
 *
 * USAGE:  node <this file>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const paths = require('../../lib/repo-paths.cjs');
const { camelName, pascalName, upperName } = require('../../lib/path-literals/names.cjs');

/** The folder of the launcher's program: the one target of the Swift package with a main file. */
function launcherProgram() {
	const sources = paths.rel('ergoptia.macos', 'launcher/Sources');
	const isProgram = (target) =>
		fs.existsSync(path.join(paths.REPO_ROOT, sources, target, 'main.swift'));
	const programs = fs.readdirSync(path.join(paths.REPO_ROOT, sources)).filter(isProgram);
	if (programs.length !== 1)
		throw new Error(`${sources} holds ${programs.length} programs; one was expected.`);
	return `${sources}/${programs[0]}`;
}

/** The files to write: a language, its place, and the package it joins. */
const TARGETS = [
	{
		language: 'swift',
		file: `${launcherProgram()}/_generated/RepoPaths.generated.swift`
	},
	{
		language: 'java',
		file: paths.rel('ergoptia.android', 'tests/_generated/RepoPaths.java'),
		owner: 'keyboard'
	},
	{ language: 'go', file: paths.rel('tools', 'mutation/go/repo_paths.go'), owner: 'main' },
	// An include or an import is resolved before any program runs, so its path cannot
	// be read from a table: the source names a file beside it, which leads to the other.
	{
		language: 'cpp_link',
		file: paths.rel(
			'ergoptia.macos',
			'launcher/Sources/CPOSIXCompatibility/_generated/InstalledUserConfiguration.hpp'
		),
		target: paths.rel('tools.build', 'remap-runtime/publisher/InstalledUserConfiguration.hpp')
	},
	{
		language: 'ahk_link',
		file: paths.rel('tools.test', 'screen-reader/_generated/accessibility.ahk'),
		target: paths.rel('ergoptia.windows', 'platform/system/accessibility.ahk')
	},
	{
		language: 'js_link',
		file: paths.rel('video', 'src/common/_generated/driverWindowHost.js'),
		target: paths.rel('site.lib', 'js/driverWindowHost.js')
	}
];

/** The lines every generated file opens with. */
const banner = (file) => {
	const script = paths.rel('tools.codegen', 'repository', path.basename(__filename));
	return [
		`// ${file}`,
		`// AUTO-GENERATED from ${paths.MANIFEST_REL}.`,
		`// DO NOT EDIT BY HAND — run \`node ${script}\` to refresh.`
	];
};

/**
 * The constants of a table of ids, under the names of one language.
 * @param {Record<string, string>} ids Each path id and its folder.
 * @param {(id: string) => string} spell The language's name of an id.
 * @returns {[string, string][]} Name and quoted folder.
 */
function constants(ids, spell) {
	const owners = new Map();
	return Object.entries(ids).map(([id, folder]) => {
		const name = spell(id);
		if (owners.has(name))
			throw new Error(`"${owners.get(name)}" and "${id}" would both be named ${name}`);
		if (/["\\\n]/.test(folder)) throw new Error(`Unquotable path: ${folder}`);
		owners.set(name, id);
		return [name, `"${folder}"`];
	});
}

function renderSwift(ids, { file }) {
	const rows = constants(ids, camelName).map(([name, value]) => `\tstatic let ${name} = ${value}`);
	return `${banner(file).join('\n')}

#if DEBUG
	import Foundation
#endif

/// Every root and anchor of the paths manifest, relative to the repository.
/// The application bundle keeps the same folders below its resources.
enum RepoPaths {
	static let manifest = "${paths.MANIFEST_REL}"

${rows.join('\n')}

	#if DEBUG
		/// The first folder at or above a file of the checkout that holds the manifest.
		static func root(above file: String = #filePath) -> URL? {
			var folder = URL(fileURLWithPath: file)
			while folder.path != "/" {
				if FileManager.default.fileExists(atPath: folder.appendingPathComponent(manifest).path) {
					return folder
				}
				folder.deleteLastPathComponent()
			}
			return nil
		}
	#endif
}
`;
}

function renderJava(ids, { file, owner }) {
	const type = path.basename(file, '.java');
	const rows = constants(ids, upperName).map(
		([name, value]) => `\tstatic final String ${name} = ${value};`
	);
	return `${banner(file).join('\n')}

package ${owner};

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;

/** Every root and anchor of the paths manifest, relative to the repository. */
final class ${type} {

	static final String MANIFEST = "${paths.MANIFEST_REL}";

${rows.join('\n')}

	private ${type}() {}

	/** The first folder at or above the working folder that holds the manifest. */
	static Path root() {
		return root(Paths.get(""));
	}

	/** The first folder at or above another that holds the manifest. */
	static Path root(Path start) {
		for (Path folder = start.toAbsolutePath(); folder != null; folder = folder.getParent()) {
			if (Files.isRegularFile(folder.resolve(MANIFEST))) return folder;
		}
		throw new IllegalStateException("no " + MANIFEST + " above " + start.toAbsolutePath());
	}
}
`;
}

function renderGo(ids, { file, owner }) {
	const rows = constants(ids, (id) => `path${pascalName(id)}`);
	const width = Math.max(...rows.map(([name]) => name.length));
	const table = rows.map(([name, value]) => `\t${name.padEnd(width)} = ${value}`).join('\n');
	return `${banner(file).join('\n')}

package ${owner}

import (
	"fmt"
	"os"
	"path/filepath"
)

const pathsManifest = "${paths.MANIFEST_REL}"

// Every root and anchor of the paths manifest, relative to the repository.
const (
${table}
)

// repositoryRoot is the first folder at or above start that holds the manifest.
func repositoryRoot(start string) (string, error) {
	folder, err := filepath.Abs(start)
	if err != nil {
		return "", err
	}
	for {
		if _, err := os.Stat(filepath.Join(folder, filepath.FromSlash(pathsManifest))); err == nil {
			return folder, nil
		}
		parent := filepath.Dir(folder)
		if parent == folder {
			return "", fmt.Errorf("no %s above %s", pathsManifest, start)
		}
		folder = parent
	}
}
`;
}

/** The path from a generated file to the file it leads to. */
const between = ({ file, target }) => path.posix.relative(path.posix.dirname(file), target);

/** Each way to lead from one source to another, in the language of the pair. */
const LINKS = {
	cpp_link: (link) => `${banner(link.file).join('\n')}\n#include "${between(link)}"\n`,
	js_link: (link) => `${banner(link.file).join('\n')}\n\nexport * from '${between(link)}';\n`,
	ahk_link: (link) =>
		`\uFEFF${banner(link.file).join('\n').replaceAll('// ', '; ')}\n\n#Include ${between(link)}\n`
};

/** The text of a link; the ids are the ones its two ends were read with. */
const renderLink = (ids, link) => LINKS[link.language](link);

const RENDERERS = {
	swift: renderSwift,
	java: renderJava,
	go: renderGo,
	cpp_link: renderLink,
	ahk_link: renderLink,
	js_link: renderLink
};

/**
 * The text of one target.
 * @param {{language: string, file: string, owner?: string}} target What to write.
 * @param {Record<string, string>} [ids] The path ids, the manifest's by default.
 * @returns {string}
 */
const render = (target, ids = paths.ids) => RENDERERS[target.language](ids, target);

function main() {
	for (const target of TARGETS) {
		const file = path.join(paths.REPO_ROOT, target.file);
		const text = render(target);
		if (fs.existsSync(file) && fs.readFileSync(file, 'utf8') === text) continue;
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text, 'utf8');
		console.log(`wrote ${target.file}`);
	}
}

if (require.main === module) main();

const outputs = () => TARGETS.map(({ file }) => file);

module.exports = { TARGETS, outputs, render };
