// tools/lib/ios-names.cjs

/**
 * ==============================================================================
 * MODULE: Names Of The iOS Screens
 * DESCRIPTION:
 * Finds on Linux a name that the files with a screen use and that nothing declares,
 * though UIKit and SwiftUI are not there: Swift still says each name it cannot find.
 *
 * FEATURES & RATIONALE:
 * 1. Every name Apple gives is in a list. Another one that is not found is a fault of
 *    ours, or a name of Apple used for the first time, which is added to the list.
 * 2. The same for what a type has: « .bounds » is in the list, for a view of ours has it
 *    from Apple. How a name of Apple is called is only known with Xcode: the build on a
 *    Mac says that (ios-keyboard.yml, « build »).
 *
 * ROOT CAUSES:
 * 1. A line was put in a page that had lost its « kind ». The file parsed, Linux compiles
 *    none with a screen, and no iOS app was built from dev until a Mac was asked.
 * 2. « Look.name » was asked, which is in KeySign: Swift said so here, and this check read
 *    only the names it could not find anywhere (run 52974808728).
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { abs } = require('./repo-paths.cjs');

const APP = abs('ergoptia.ios');
/** The folders each program is made of with the tests that show its screens: the application, then its keyboard. */
const PROGRAMS = ['app', 'keyboard'].map((name) =>
	[['src'], ['tests', 'screens']].flatMap((parent) =>
		[name, 'shared'].map((folder) => path.join(APP, ...parent, folder))
	)
);
/** The modules Linux has too. */
const EVERYWHERE = ['Foundation', 'XCTest'];
/** The names Apple gives, one on each line. */
const LISTED = path.join(APP, 'tests', 'apple-names.txt');
const IMPORT = /^(?:@\w+ )?import (\w+)$/gm;
/** What SwiftUI makes of a property it holds: « $text » and « _text » for « @State private var text ». */
const HELD = /@\w+(?:\([^)\n]*\))?(?: private)?(?:\(set\))? var (\w+)/g;
/** How much Swift tries for one expression: with types it does not know, one took 19 s; its names are read before. */
const TRIES = '-solver-scope-threshold=20000';
const FAULT = /^(.+\.swift):(\d+):\d+: error: cannot find (?:type )?'([^']+)' in scope/;
/** What a type lacks: a name of ours that is elsewhere, or what the type has from Apple. */
const LACKS = /^(.+\.swift):(\d+):\d+: error: (?:value of )?type '.+' has no member '([^']+)'/;

/** The versions of Swift that read every screen; those before 6.2 lack TRIES. The newest says the most: 6.2.4
 *  leaves an expression at its first unknown name, and 6.4.3, of the CI, goes on. */
const TRIED = ['6.2.4', '6.3.1', '6.4.3'];
const DOWNLOAD = 'https://www.swift.org/install/linux/';

/**
 * Refuses a Swift that cannot read the screens.
 * @param {string} said What it said of them.
 * @throws When it lacks an option it was given: it then read nothing.
 */
function checkSwift(said) {
	const [refused] = /unknown argument: '[^']+'/.exec(said) ?? [];
	if (refused)
		throw new Error(
			`this Swift cannot read the screens (${refused}); accepted: ${TRIED.join(', ')}, see ${DOWNLOAD}`
		);
}

/** The modules the sources ask for. */
const importsOf = (sources) =>
	[
		...new Set(sources.flatMap((text) => [...text.matchAll(IMPORT)].map(([, name]) => name)))
	].toSorted();

/**
 * The version of the language Xcode builds the app with: an older one gives a closure to another parameter, and missed on
 * Linux what no Mac built (run 53025585990).
 */
const versionOf = () =>
	/^\s*SWIFT_VERSION: '(\d+)\.\d+'$/m.exec(
		fs.readFileSync(path.join(APP, 'project.yml'), 'utf8')
	)[1];

/** The names SwiftUI makes of those the sources give it to hold. */
const heldOf = (sources) =>
	sources.flatMap((text) =>
		[...text.matchAll(HELD)].flatMap(([, name]) => [`$${name}`, `_${name}`])
	);

/**
 * Reads what Swift could not find.
 * @param {string} said Its errors, one on each line.
 * @returns {Array<{place: string, name: string}>} Each once: « file:line » and the name, « .name » for what a type lacks.
 */
function unknownOf(said) {
	const found = new Map();
	for (const line of said.split('\n')) {
		const lacks = LACKS.exec(line);
		const [, file, number, word] = lacks ?? FAULT.exec(line) ?? [];
		const name = lacks ? `.${word}` : word;
		const place = `${path.basename(file ?? '')}:${number}`;
		if (file) found.set(`${place} ${name}`, { place, name });
	}
	return [...found.values()];
}

/** The names that Apple does not give either, each with where it is used. */
const strangers = (unknown, listed) =>
	unknown.filter(({ name }) => !listed.has(name)).map(({ place, name }) => `${place}: ${name}`);

/** Runs Swift and gives what it said: it always ends with an error here. */
const swift = (args) =>
	new Promise((resolve, reject) => {
		const child = spawn('swiftc', args, { stdio: ['ignore', 'ignore', 'pipe'] });
		let said = '';
		child.stderr.setEncoding('utf8').on('data', (text) => (said += text));
		child.on('error', reject);
		child.on('close', () => resolve(said));
	});

/**
 * Reads every file with a screen.
 * @param {string} modules The folder of the modules our own code was built as.
 * @returns {Promise<{said: string, held: string[]}>} The errors of Swift, and what heldOf() gives.
 */
async function readScreens(modules) {
	const filesOf = (folder) =>
		fs
			.readdirSync(folder)
			.filter((file) => file.endsWith('.swift'))
			.map((file) => path.join(folder, file));
	const programs = PROGRAMS.map((folders) => folders.flatMap(filesOf));
	const texts = programs.flat().map((file) => fs.readFileSync(file, 'utf8'));
	const own = fs.readdirSync(modules);
	const box = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ios-names-'));
	try {
		// An empty module in the place of each one Linux lacks: without it, Swift stops at the import.
		const empty = path.join(box, 'Empty.swift');
		fs.writeFileSync(empty, '@_exported import Foundation\n');
		const missing = importsOf(texts).filter(
			(name) => !EVERYWHERE.includes(name) && !own.includes(`${name}.swiftmodule`)
		);
		await Promise.all(
			missing.map((name) =>
				swift([
					...['-emit-module', '-enable-testing', '-parse-as-library', '-module-name', name],
					...['-o', path.join(box, `${name}.swiftmodule`), empty]
				])
			)
		);
		const said = await Promise.all(
			programs.map((files) =>
				swift([
					...['-frontend', '-typecheck', '-parse-as-library', '-swift-version', versionOf(), TRIES],
					...['-diagnostic-style', 'llvm', '-module-name', 'Screens', '-I', box, '-I', modules],
					...files.flatMap((file) => ['-primary-file', file])
				])
			)
		);
		return { said: said.join('\n'), held: heldOf(texts) };
	} finally {
		fs.rmSync(box, { recursive: true, force: true });
	}
}

/**
 * Refuses a name that nothing declares.
 * @param {string} modules As readScreens() takes it.
 */
async function checkNames(modules) {
	const listed = new Set(fs.readFileSync(LISTED, 'utf8').split('\n').filter(Boolean));
	const { said, held } = await readScreens(modules);
	checkSwift(said);
	const unknown = unknownOf(said).filter(({ name }) => !held.includes(name));
	const names = new Set(unknown.map(({ name }) => name));
	// Swift that read nothing would find no fault either.
	const unread = [...listed].filter((name) => !names.has(name));
	if (unread.length > listed.size / 2)
		throw new Error(
			'the files with a screen were not read: Swift asked for almost no name of Apple'
		);
	const faults = strangers(unknown, listed);
	if (faults.length > 0)
		throw new Error(
			`names nothing declares; when Apple does, add them to ${path.basename(LISTED)}:\n${faults.join('\n')}`
		);
	console.log(`names of the screens: ${names.size} of Apple, none unknown`);
	if (unread.length > 0)
		console.log(
			`not asked for by this Swift, to take out if none of ${TRIED.join(', ')} asks: ${unread.join(', ')}`
		);
}

module.exports = Object.freeze({
	checkNames,
	checkSwift,
	heldOf,
	importsOf,
	readScreens,
	strangers,
	unknownOf,
	versionOf
});
