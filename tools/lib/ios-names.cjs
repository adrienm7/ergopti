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
/** The files each program is made of: the application, then its keyboard. */
const PROGRAMS = [
	['app', 'shared'],
	['keyboard', 'shared']
];
/** The names Apple gives, one on each line. */
const LISTED = path.join(APP, 'tests', 'apple-names.txt');
const IMPORT = /^(?:@\w+ )?import (\w+)$/gm;
/** What SwiftUI makes of a property it holds: « $text » and « _text » for « @State private var text ». */
const HELD = /@\w+(?:\([^)\n]*\))?(?: private)?(?:\(set\))? var (\w+)/g;
/** How much Swift tries for one expression: with types it does not know, one took 19 s; its names are read before. */
const TRIES = '-solver-scope-threshold';
const MOST_TRIES = 20000;
/** What the builds the tests type with hold beside what everyone receives. */
const BUILT = ['-D', 'DEBUG', '-D', 'COVERED'];
/** A type of Apple that a file adds to: Swift reads nothing of what is added to a type it does not know. */
const EXTENDED = /^(?:\w+ )?extension (\w+)\b/gm;
const FAULT = /^(.+\.swift):(\d+):\d+: error: cannot find (?:type )?'([^']+)' in scope/;
/** What a type lacks: a name of ours that is elsewhere, or what the type has from Apple. */
const LACKS = /^(.+\.swift):(\d+):\d+: error: (?:value of )?type '.+' has no member '([^']+)'/;

/** The modules the sources ask for. */
const importsOf = (sources) =>
	[
		...new Set(sources.flatMap((text) => [...text.matchAll(IMPORT)].map(([, name]) => name)))
	].toSorted();

/** The types the sources add to, among those Apple gives. */
const extendedOf = (sources, listed) =>
	[
		...new Set(sources.flatMap((text) => [...text.matchAll(EXTENDED)].map(([, name]) => name)))
	].filter((name) => listed.has(name));

/** The names SwiftUI makes of those the sources give it to hold, alone or after their owner. */
const heldOf = (sources) =>
	sources.flatMap((text) =>
		[...text.matchAll(HELD)].flatMap(([, name]) =>
			[`$${name}`, `_${name}`].flatMap((made) => [made, `.${made}`])
		)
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

/**
 * The limit Swift takes for one expression. Swift 6.0 knows no such option and stops at it, having read nothing: it
 * then tries as long as it wants.
 * @param {string} help What « swiftc -frontend -help-hidden » prints.
 * @returns {string[]} The arguments to add.
 */
const triesOf = (help) => (help.includes(`${TRIES}=`) ? [`${TRIES}=${MOST_TRIES}`] : []);

/** The names that Apple does not give either, each with where it is used. */
const strangers = (unknown, listed) =>
	unknown.filter(({ name }) => !listed.has(name)).map(({ place, name }) => `${place}: ${name}`);

/**
 * Sorts the listed names Swift did not tell: it also tells none where it gave up a piece of a screen.
 * @param {string[]} listed The names Apple gives.
 * @param {Set<string>} told Those Swift could not find.
 * @param {string[]} sources What the files hold.
 * @returns {{unused: string[], unread: string[]}} Those no file holds, and those of a piece Swift did not read.
 */
function silentOf(listed, told, sources) {
	const words = new Set(sources.flatMap((text) => text.match(/\w+/g) ?? []));
	const silent = listed.filter((name) => !told.has(name));
	return {
		unused: silent.filter((name) => !words.has(name)),
		unread: silent.filter((name) => words.has(name))
	};
}

/** Runs Swift and gives what it said, errors by default: the files with a screen always end with some here. */
const swift = (args, from = 'stderr') =>
	new Promise((resolve, reject) => {
		const child = spawn('swiftc', args, { stdio: ['ignore', 'pipe', 'pipe'] });
		let said = '';
		child[from === 'stderr' ? 'stdout' : 'stderr'].resume();
		child[from].setEncoding('utf8').on('data', (text) => (said += text));
		child.on('error', reject);
		child.on('close', () => resolve(said));
	});

/**
 * Reads every file with a screen.
 * @param {string} modules The folder of the modules our own code was built as.
 * @param {Set<string>} listed The names Apple gives.
 * @returns {Promise<{said: string, texts: string[]}>} The errors of Swift, and what the files hold.
 */
async function readScreens(modules, listed) {
	const filesOf = (folder) =>
		fs
			.readdirSync(path.join(APP, 'src', folder))
			.filter((file) => file.endsWith('.swift'))
			.map((file) => path.join(APP, 'src', folder, file));
	const programs = PROGRAMS.map((folders) => folders.flatMap(filesOf));
	const texts = programs.flat().map((file) => fs.readFileSync(file, 'utf8'));
	const own = fs.readdirSync(modules);
	const box = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ios-names-'));
	try {
		// An empty module in the place of each one Linux lacks: without it, Swift stops at the import.
		const empty = path.join(box, 'Empty.swift');
		fs.writeFileSync(empty, '@_exported import Foundation\n');
		// Empty as well, or what the files add to these would not be read.
		const types = path.join(box, 'Types.swift');
		const extended = extendedOf(texts, listed);
		fs.writeFileSync(types, extended.map((name) => `struct ${name} {}\n`).join(''));
		const missing = importsOf(texts).filter(
			(name) => name !== 'Foundation' && !own.includes(`${name}.swiftmodule`)
		);
		await Promise.all(
			missing.map((name) =>
				swift([
					...['-emit-module', '-parse-as-library', '-module-name', name],
					...['-o', path.join(box, `${name}.swiftmodule`), empty]
				])
			)
		);
		const tries = triesOf(await swift(['-frontend', '-help-hidden'], 'stdout'));
		const said = await Promise.all(
			programs.map((files) =>
				swift([
					...[
						'-frontend',
						'-typecheck',
						'-parse-as-library',
						'-swift-version',
						'5',
						...tries,
						...BUILT
					],
					...['-diagnostic-style', 'llvm', '-module-name', 'Screens', '-I', box, '-I', modules],
					...[...files, types].flatMap((file) => ['-primary-file', file])
				])
			)
		);
		return { said: said.join('\n'), texts };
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
	const { said, texts } = await readScreens(modules, listed);
	const held = heldOf(texts);
	const unknown = unknownOf(said).filter(({ name }) => !held.includes(name));
	const names = new Set(unknown.map(({ name }) => name));
	// Swift that read nothing would find no fault either.
	const { unused, unread } = silentOf(
		[...listed],
		new Set([...names, ...extendedOf(texts, listed)]),
		texts
	);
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
	if (unused.length > 0)
		console.log(`no longer used, to take out of the list: ${unused.join(', ')}`);
	if (unread.length > 0)
		console.log(
			`Swift gave up where these are, and read no name beside them: ${unread.join(', ')}`
		);
}

module.exports = Object.freeze({
	checkNames,
	extendedOf,
	heldOf,
	importsOf,
	readScreens,
	silentOf,
	strangers,
	triesOf,
	unknownOf
});
