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
 * 3. The first build of the widgets asked for an initializer the core keeps for itself, and called what
 *    throws without « try ». Swift said both here too, among what the lack of SwiftUI makes it say
 *    (run 53046304560).
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const YAML = require('yaml');
const { abs } = require('./repo-paths.cjs');

const APP = abs('ergoptia.ios');
/** The programs of the Xcode project that are not its tests. */
const PROGRAMS = ['application', 'app-extension'];
/** The names Apple gives, one on each line. */
const LISTED = path.join(APP, 'tests', 'apple-names.txt');
const IMPORT = /^(?:@\w+ )?import (\w+)$/gm;
/** What SwiftUI makes of a property it holds: « $text » and « _text » for « @State private var text »,
 * and « model.$text » where another type holds it. */
const HELD = /@\w+(?:\([^)\n]*\))?(?: private)?(?:\(set\))? var (\w+)/g;
/** How much Swift tries for one expression: with types it does not know, one took 19 s; its names are read before. */
const TRIES = '-solver-scope-threshold=20000';
const FAULT = /^(.+\.swift):(\d+):\d+: error: cannot find (?:type )?'([^']+)' in scope/;
/** What a type lacks: a name of ours that is elsewhere, or what the type has from Apple. */
const LACKS = /^(.+\.swift):(\d+):\d+: error: (?:value of )?type '.+' has no member '([^']+)'/;

/** What is wrong whatever Apple gives: a part of the core it shows to nobody, and an error nobody handles. « private » is
 * left out: a view whose « @State » is unknown seems to have a private initializer. */
const WRONG =
	/^(.+\.swift):(\d+):\d+: error: (.+ is inaccessible due to 'internal' protection level|call can throw.* not marked with 'try'.*)/;

/** The modules the sources ask for. */
const importsOf = (sources) =>
	[
		...new Set(sources.flatMap((text) => [...text.matchAll(IMPORT)].map(([, name]) => name)))
	].toSorted();

/** The names SwiftUI makes of those the sources give it to hold. */
const heldOf = (sources) =>
	sources.flatMap((text) =>
		[...text.matchAll(HELD)].flatMap(([, name]) => [`$${name}`, `_${name}`, `.$${name}`])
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

/** Reads what is wrong without a name being unknown, each once with where it is. */
const wrongOf = (said) => [
	...new Set(
		said.split('\n').flatMap((line) => {
			const [, file, number, why] = WRONG.exec(line) ?? [];
			return file ? [`${path.basename(file)}:${number}: ${why}`] : [];
		})
	)
];

/** The names that Apple does not give either, each with where it is used. */
const strangers = (unknown, listed) =>
	unknown.filter(({ name }) => !listed.has(name)).map(({ place, name }) => `${place}: ${name}`);

/** The Swift files of a place, which is one of them or a folder. */
const filesAt = (place) =>
	place.endsWith('.swift')
		? [place]
		: fs
				.readdirSync(place)
				.filter((file) => file.endsWith('.swift'))
				.map((file) => path.join(place, file));

/**
 * What each program is made of, as the Xcode project says it.
 * @param {string} project The text of project.yml.
 * @returns {Array<{files: string[], conditions: string[]}>} Its Swift files, and what « #if » finds in them.
 */
function programsOf(project) {
	const { targets } = YAML.parse(project.replaceAll('${APP_ROOT}', APP));
	return Object.values(targets)
		.filter(({ type }) => PROGRAMS.includes(type))
		.map(({ sources, settings }) => ({
			files: sources
				.map((source) => source.path)
				.filter((place) => place.startsWith(path.join(APP, 'src')) && !place.endsWith('.xcprivacy'))
				.flatMap(filesAt),
			conditions: (settings.base.SWIFT_ACTIVE_COMPILATION_CONDITIONS ?? '')
				.split(' ')
				.filter((name) => name && name !== '$(inherited)')
		}));
}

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
	const programs = programsOf(fs.readFileSync(path.join(APP, 'project.yml'), 'utf8'));
	const texts = programs.flatMap(({ files }) => files).map((file) => fs.readFileSync(file, 'utf8'));
	const own = fs.readdirSync(modules);
	const box = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ios-names-'));
	try {
		// An empty module in the place of each one Linux lacks: without it, Swift stops at the import.
		const empty = path.join(box, 'Empty.swift');
		fs.writeFileSync(empty, '@_exported import Foundation\n');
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
		const said = await Promise.all(
			programs.map(({ files, conditions }) =>
				swift([
					...['-frontend', '-typecheck', '-parse-as-library', '-swift-version', '5', TRIES],
					...['-diagnostic-style', 'llvm', '-module-name', 'Screens', '-I', box, '-I', modules],
					...conditions.flatMap((name) => ['-D', name]),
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
	const wrong = wrongOf(said);
	if (wrong.length > 0)
		throw new Error(`Swift refuses this whatever Apple gives:\n${wrong.join('\n')}`);
	console.log(`names of the screens: ${names.size} of Apple, none unknown`);
	if (unread.length > 0)
		console.log(`no longer used, to take out of the list: ${unread.join(', ')}`);
}

module.exports = Object.freeze({
	checkNames,
	heldOf,
	importsOf,
	programsOf,
	readScreens,
	strangers,
	unknownOf,
	wrongOf
});
