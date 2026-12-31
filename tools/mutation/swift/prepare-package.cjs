// tools/mutation/swift/prepare-package.cjs

/**
 * ==============================================================================
 * MODULE: Linux Package of the Launcher
 * DESCRIPTION:
 * Copies the launcher's Linux-buildable Swift, its tests and the shims to a scratch
 * package outside the repository. The production tree is only read. The one textual
 * change is the Foundation import: on macOS it carries CoreFoundation, whose name
 * the toolchain's own module already occupies here.
 *
 * USAGE: node prepare-package.cjs <scratch tree>
 * Prints the package directory, the launcher's own path inside that tree.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const { REPO_ROOT: REPOSITORY, rel } = require('../../lib/repo-paths.cjs');

const HERE = __dirname;
const LAUNCHER = path.join(REPOSITORY, rel('ergoptia.macos', 'launcher'));
/** The launcher's Swift module: the program its own package builds. */
const [, MODULE] = /\.executableTarget\(\s*name: "(\w+)"/.exec(
	fs.readFileSync(path.join(LAUNCHER, 'Package.swift'), 'utf8')
);
const TESTS = `${MODULE}Tests`;
/** Where the changed sources are compiled: a test that reads the launcher's sources reads its own. */
const COMPILED = 'Compiled';
const MODULE_MARK = /@MODULE@/g;
const SPLIT = JSON.parse(fs.readFileSync(path.join(HERE, 'split.json'), 'utf8'));

/** Writes only a changed file, so SwiftPM rebuilds only what moved. */
function writeChanged(target, content) {
	fs.mkdirSync(path.dirname(target), { recursive: true });
	if (fs.existsSync(target) && fs.readFileSync(target).equals(Buffer.from(content))) return;
	fs.writeFileSync(target, content);
}

/** Mirrors a directory, dropping files that no longer exist at the source. */
function mirror(
	source,
	target,
	{ skip = () => false, transform = (text) => text, added = null } = {}
) {
	const kept = new Set();
	for (const name of added ? fs.readdirSync(added) : []) {
		kept.add(name);
		writeChanged(path.join(target, name), fs.readFileSync(path.join(added, name)));
	}
	for (const entry of fs.readdirSync(source, { withFileTypes: true, recursive: true })) {
		if (!entry.isFile()) continue;
		const absolute = path.join(entry.parentPath, entry.name);
		const relative = path.relative(source, absolute);
		if (skip(relative)) continue;
		kept.add(relative);
		writeChanged(
			path.join(target, relative),
			transform(fs.readFileSync(absolute, 'utf8'), relative)
		);
	}
	if (!fs.existsSync(target)) return;
	for (const entry of fs.readdirSync(target, { withFileTypes: true, recursive: true })) {
		const absolute = path.join(entry.parentPath, entry.name);
		if (entry.isFile() && !kept.has(path.relative(target, absolute))) fs.rmSync(absolute);
	}
}

/** Finds a mac-only top-level region between its two anchors. */
function regionOf(text, region, relative) {
	const start = text.indexOf(region.from);
	const end = region.to === null ? text.length : text.indexOf(region.to, start);
	if (start < 0 || end < 0 || text.indexOf(region.from, start + 1) >= 0) {
		throw new Error(
			`${relative}: the anchors of a mac-only region are missing or ambiguous: ${region.from}`
		);
	}
	return { start, end };
}

/** Tells which lines of a source lie in a mac-only region. */
function macOnlyLines(name) {
	const text = fs.readFileSync(path.join(LAUNCHER, 'Sources', MODULE, name), 'utf8');
	const lineOf = (offset) => text.slice(0, offset).split('\n').length;
	const ranges = (SPLIT.macOnlyRegions[name] ?? []).map((region) => {
		const { start, end } = regionOf(text, region, name);
		return [lineOf(start), lineOf(end)];
	});
	return (line) => ranges.some(([first, last]) => first <= line && line < last);
}

/** Blanks the mac-only regions of a source, keeping line numbers. */
function blankRegions(text, relative) {
	for (const region of SPLIT.macOnlyRegions[relative] ?? []) {
		const { start, end } = regionOf(text, region, relative);
		text =
			text.slice(0, start) +
			text.slice(start, end).replace(/[^\n]+/g, '') +
			(region.keep ?? '') +
			text.slice(end);
	}
	return text;
}

/**
 * Links the rest of the checkout around the package: tests climb from #filePath to
 * the shared data, so the scratch tree has the repository's shape.
 */
function linkRepository(tree) {
	let from = REPOSITORY,
		to = tree;
	for (const part of path.relative(REPOSITORY, LAUNCHER).split(path.sep)) {
		fs.mkdirSync(path.join(to, part), { recursive: true });
		for (const name of fs.readdirSync(from)) {
			const link = path.join(to, name);
			if (name === part || name === '.git' || fs.lstatSync(link, { throwIfNoEntry: false }))
				continue;
			fs.symlinkSync(path.join(from, name), link);
		}
		from = path.join(from, part);
		to = path.join(to, part);
	}
	const own = ['Package.swift', 'Package.resolved', 'Tests'];
	for (const name of fs
		.readdirSync(from)
		.filter((entry) => !own.includes(entry) && !entry.startsWith('.'))) {
		const link = path.join(to, name);
		if (!fs.lstatSync(link, { throwIfNoEntry: false })) fs.symlinkSync(path.join(from, name), link);
	}
	return to;
}

/**
 * Writes the test entry point. SwiftPM's discovery casts each test to a function
 * without actor, which aborts the process at the first @MainActor test case.
 */
function testMain(directories) {
	const cases = [];
	for (const directory of directories) {
		const classes = new Map();
		let current = null;
		for (const name of fs
			.readdirSync(directory)
			.filter((entry) => entry.endsWith('.swift'))
			.sort()) {
			for (const line of fs.readFileSync(path.join(directory, name), 'utf8').split('\n')) {
				const opened = /^(?:@MainActor )?(?:final )?(class|extension) (\w+)(: XCTestCase\b)?/.exec(
					line
				);
				if (opened && opened[3]) classes.set(opened[2], []);
				if (/^\S/.test(line) && !line.startsWith('#'))
					current = opened && classes.has(opened[2]) ? opened[2] : null;
				const test = /^[\t ]{1,4}(?:@MainActor )?func (test\w+)\(\)( async)?/.exec(line);
				if (test && current) classes.get(current).push({ name: test[1], async: Boolean(test[2]) });
			}
		}
		for (const [name, tests] of classes) {
			const entries = tests.map((test) =>
				test.async
					? `\t("${test.name}", asyncTest { test in { try await test.${test.name}() } }),`
					: `\t("${test.name}", { test in { try MainActor.assumeIsolated { try test.${test.name}() } } }),`
			);
			cases.push(
				`cases.append(testCase([\n${entries.join('\n')}\n] as [(String, (${name}) -> () throws -> Void)]))`
			);
		}
	}
	return [
		'// Generated by prepare-package.cjs.',
		'import XCTest',
		...directories.map((directory) => `@testable import ${path.basename(directory)}`),
		'',
		'var cases: [XCTestCaseEntry] = []',
		...cases,
		'XCTMain(cases)',
		''
	].join('\n');
}

function linuxImports(text) {
	return (
		text
			.replace(/^import (?:Core)?Foundation$/gm, 'import CoreFoundationShim')
			// XCTest carries Cocoa on macOS.
			.replace(/^import XCTest$/m, 'import XCTest; import AppKit; import Carbon')
	);
}

/** The shared temporary folder of a Mac is /tmp here: /private exists on no Linux. */
function sharedFolder(text) {
	return text.replace(/"\/private\/tmp(?=["/])/g, '"/tmp');
}

/**
 * Prepares the package in a scratch tree.
 * @param {string} treeDirectory Where, outside the repository.
 * @param {{replaced?: Record<string, string>, added?: Record<string, string>}} [sources]
 *     Texts to compile in place of the module's own files, and files to add to it.
 * @returns {string} The package directory.
 */
function prepare(treeDirectory, { replaced = {}, added = {} } = {}) {
	const tree = path.resolve(treeDirectory);
	if (!path.relative(REPOSITORY, tree).startsWith('..'))
		throw new Error('The package must live outside the repository.');
	const target = linkRepository(tree);
	const inPackage = (...parts) => path.join(target, ...parts);
	writeChanged(
		inPackage('Package.swift'),
		fs.readFileSync(path.join(HERE, 'Package.swift.template'), 'utf8').replace(MODULE_MARK, MODULE)
	);
	mirror(path.join(HERE, 'shims'), inPackage('shims'), {
		skip: (name) => name.startsWith('CPOSIXCompatibility')
	});
	const headers = path.join(LAUNCHER, 'Sources/CPOSIXCompatibility/include');
	const native = path.join(HERE, 'shims/CPOSIXCompatibility');
	for (const name of fs.readdirSync(headers)) {
		writeChanged(
			inPackage('CPOSIXCompatibility/include', name),
			fs.readFileSync(path.join(headers, name))
		);
	}
	// Read by the launcher's own C alone: Swift keeps Glibc's headers.
	mirror(path.join(native, 'kernel'), inPackage('CPOSIXCompatibility/kernel'));
	for (const name of fs.readdirSync(native).filter((name) => name !== 'kernel')) {
		const folder = name.endsWith('.c') ? 'CPOSIXCompatibility' : 'CPOSIXCompatibility/include';
		writeChanged(inPackage(folder, name), fs.readFileSync(path.join(native, name)));
	}
	for (const name of SPLIT.compiledC) {
		writeChanged(
			inPackage('CPOSIXCompatibility', name),
			sharedFolder(
				fs.readFileSync(path.join(LAUNCHER, 'Sources/CPOSIXCompatibility', name), 'utf8')
			)
		);
	}
	mirror(path.join(LAUNCHER, 'Sources', MODULE), inPackage(COMPILED, MODULE), {
		skip: (name) => name in SPLIT.macOnlySources,
		transform: (text, name) => linuxImports(blankRegions(replaced[name] ?? text, name)),
		added: path.join(HERE, 'module')
	});
	for (const [name, text] of Object.entries(added))
		writeChanged(inPackage(COMPILED, MODULE, name), text);
	mirror(path.join(LAUNCHER, 'Tests', TESTS), inPackage('Tests', TESTS), {
		skip: (name) => name in SPLIT.macOnlyTests,
		added: path.join(HERE, 'test-support'),
		transform: (text, name) => linuxImports(blankRegions(text, name))
	});
	mirror(path.join(HERE, 'self-tests'), inPackage('Tests/ShimSelfTests'));
	writeChanged(
		inPackage('Tests/XCTMain.swift'),
		testMain([inPackage('Tests', TESTS), inPackage('Tests/ShimSelfTests')])
	);
	return target;
}

module.exports = { prepare, macOnlyLines, SPLIT, LAUNCHER, MODULE, TESTS };

if (require.main === module) {
	if (process.argv.length !== 3) {
		console.error('Usage: prepare-package.cjs <scratch tree>');
		process.exit(2);
	}
	console.log(prepare(process.argv[2]));
}
