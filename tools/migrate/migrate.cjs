// tools/migrate/migrate.cjs

/**
 * ==============================================================================
 * MODULE: Migrate Command Line
 * DESCRIPTION:
 * `npm run migrate -- <file or folder>…` imports snippets from another text
 * expander into the app's personal hotstrings without the application, on
 * Windows, macOS and Linux. It runs the shared parser the editor runs
 * (hotstring-import.cjs) and writes the file the drivers read.
 *
 * USAGE:
 *   npm run migrate -- --detect                 list the tools found on this computer
 *   npm run migrate -- <path>…                  preview the import (writes nothing);
 *                                               a remap file (Karabiner, Kanata…) gets
 *                                               its tap-hold report and settings
 *   npm run migrate -- <path>… --write          import, keeping a backup
 *   npm run migrate -- --undo                   undo the last import
 * OPTIONS:
 *   --format=<id>          read every path as this tool (see --formats)
 *   --formats              list the readers
 *   --on-conflict=keep|replace|rename   what to do with a trigger already used (keep)
 *   --category=<name>      category of snippets without a folder (Imported)
 *   --target=<file>        another personal_hotstrings.toml
 *   --report=<file.json>   write the full report as JSON (a diagnostic for an
 *                          unknown file holds its structure, never its values)
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const Loader = require('../lib/hotstrings/hotstring-import.cjs');
const File = require('../lib/hotstrings/hotstring-import-file.cjs');
const { shared } = require('../lib/paths.cjs');

const DEFAULT_CATEGORY = 'Imported';
const RESOLUTIONS = ['keep', 'replace', 'rename'];

/** Splits argv into paths and --name[=value] options. */
function parseArguments(argv) {
	const options = {};
	const paths = [];
	for (const argument of argv) {
		const option = /^--([\w-]+)(?:=(.*))?$/.exec(argument);
		if (option) options[option[1]] = option[2] === undefined ? true : option[2];
		else paths.push(argument);
	}
	const known = [
		'detect',
		'formats',
		'write',
		'undo',
		'format',
		'on-conflict',
		'category',
		'target',
		'report',
		'help'
	];
	for (const name of Object.keys(options))
		if (!known.includes(name)) throw new Error(`migrate: unknown option --${name}`);
	if (options['on-conflict'] !== undefined && !RESOLUTIONS.includes(options['on-conflict']))
		throw new Error(`migrate: --on-conflict takes ${RESOLUTIONS.join(', ')}`);
	return { options, paths };
}

/** Prints one parsed group the way the wizard's preview lists it. */
function printGroup(group, Import, out) {
	if (!group.format) {
		out(`\n${group.source}: format not recognized. Structure only (no values):`);
		out(JSON.stringify(group.diagnostic, null, 2));
		return;
	}
	const name = Import.catalogueEntry(group.format).name;
	out(`\n${group.source} — ${name}`);
	for (const row of group.rows) {
		const mark = { new: '+', duplicate: '=', conflict: '!' }[row.status];
		const flags = row.item.lookalikes.length ? `  (check: ${row.item.lookalikes.join(', ')})` : '';
		const target = row.category.existing
			? row.category.existing
			: `${row.category.name} (new category)`;
		const resolution =
			row.status === 'conflict' || row.resolution === 'off' ? `  [${row.resolution}]` : '';
		out(
			`  ${mark} ${row.item.trigger} → ${JSON.stringify(row.item.output)}  #${target}${resolution}${flags}`
		);
	}
	for (const skipped of group.skipped)
		out(
			`  - skipped (${skipped.code}): ${skipped.label || '?'}  ${skipped.where}${skipped.detail ? '  ' + skipped.detail : ''}`
		);
	for (const warning of group.warnings) out(`  ? ${warning.code}: ${warning.where}`);
}

/** Prints a remap file's report and the tap_hold.toml settings that reproduce it. */
function printRemaps(report, Remap, out) {
	out(
		`\n${report.source} — remaps (${report.format}): nothing is written; tap_hold.toml belongs to the drivers' writers.`
	);
	for (const item of report.items) {
		const result = item.maps ? JSON.stringify(item.setting) : `cannot: ${item.reason}`;
		out(`  ${item.maps ? '✓' : '✗'} ${item.key || '?'} (${item.kind}) → ${result}  ${item.where}`);
	}
	const fragment = Remap.fragment(report.items);
	out(
		fragment
			? `\nSettings to copy into tap_hold.toml (or set from the Tap-Hold menu):\n\n${fragment}`
			: '\nThe application has no equivalent for these remaps.'
	);
}

/** Prints the usage of this file's header. */
function printUsage(out) {
	out(
		fs
			.readFileSync(__filename, 'utf8')
			.split('USAGE:')[1]
			.split(' * ====')[0]
			.replace(/^ \* ?/gm, '')
	);
}

/** Prints every format the importers read. */
function printFormats({ Import, Remap }, out) {
	for (const format of Import.formats)
		out(`${format.id.padEnd(26)} ${Import.catalogueEntry(format.id).name}`);
	for (const format of Remap.formats)
		out(`${format.id.padEnd(26)} ${Import.catalogueEntry(format.id).name} (remaps)`);
}

/** Prints the supported tools whose data folder exists here. */
function printDetected(out) {
	const catalogue = JSON.parse(
		fs.readFileSync(shared('hotstrings', 'data', 'import_sources.json'), 'utf8')
	);
	const found = File.detectInstalled(catalogue);
	if (!found.length)
		out(
			'No supported tool keeps its data in its default folder here; export from the tool instead.'
		);
	for (const entry of found) out(`${entry.name}: ${entry.path}`);
}

/**
 * Reads the given sources and prints the report of each remap file.
 * @param {string[]} paths - Files and folders to read.
 * @param {string|undefined} chosen - The format every source has, if given.
 * @param {Object} library - Loader.loadAll().
 * @param {function(string): void} out - Where to print.
 * @returns {Array<Object>} The hotstring results.
 */
function readSources(paths, chosen, { Import, Remap, catalog }, out) {
	const results = [];
	for (const given of paths) {
		const { name, entries } = Loader.readEntries(path.resolve(given));
		const source = Import.makeSource(name, entries);
		const remapChosen = chosen && Remap.formats.some((format) => format.id === chosen);
		const reports = chosen
			? { hotstrings: remapChosen ? null : chosen, remaps: remapChosen ? chosen : null }
			: Remap.reports(source, Import.detect(source), Import.catalogueEntry);
		// A script holding both gets both reports; a source nothing recognizes
		// goes to the hotstring importer, which prints its structure.
		if (reports.remaps) printRemaps(Remap.parse(source, catalog, reports.remaps), Remap, out);
		if (reports.hotstrings) results.push(Import.parse(source, reports.hotstrings));
		else if (!reports.remaps) results.push(Import.parse(source));
	}
	return results;
}

/**
 * Plans the import into a file, prints it and writes it when asked to.
 * @param {string} target - The personal file.
 * @param {Array<Object>} results - The hotstring results.
 * @param {Object} options - The command line's options.
 * @param {Object} Import - HOTSTRING_IMPORT.
 * @param {function(string): void} out - Where to print.
 */
function importInto(target, results, options, Import, out) {
	const before = fs.existsSync(target) ? fs.readFileSync(target, 'utf8') : '';
	const model = File.readModel(before);
	const planned = Import.plan(results, model, {
		defaultCategory: typeof options.category === 'string' ? options.category : DEFAULT_CATEGORY
	});
	const resolution = options['on-conflict'] || 'keep';
	for (const group of planned.groups)
		for (const row of group.rows) if (row.status === 'conflict') row.resolution = resolution;
	planned.groups.forEach((group) => printGroup(group, Import, out));
	const applied = Import.apply(planned, model);
	const { summary } = applied;
	out(
		`\n${summary.added} new, ${summary.replaced} replaced, ${summary.renamed} renamed, ${summary.kept} kept as they are, ${summary.categories} new categories.`
	);
	if (typeof options.report === 'string')
		fs.writeFileSync(
			options.report,
			JSON.stringify({ target, groups: planned.groups, summary }, null, '\t') + '\n'
		);
	if (!options.write) return out(`Preview only: add --write to import into ${target}.`);
	if (!applied.changes.length) return out('Nothing to write.');
	const after = File.editText(before, applied.changes, Import);
	File.verify(after, applied.data);
	const written = File.writeImport(target, before, after, new Date());
	out(
		`Imported into ${target}${written.backup ? ` (backup: ${written.backup})` : ''}. Undo with: npm run migrate -- --undo`
	);
}

/**
 * Runs the command line.
 * @param {string[]} argv - The arguments after the script.
 * @param {function(string): void} out - Where to print.
 * @returns {number} The exit code.
 */
function main(argv, out) {
	const { options, paths } = parseArguments(argv);
	const library = Loader.loadAll();
	if (options.help || (!paths.length && !options.detect && !options.formats && !options.undo)) {
		printUsage(out);
		return paths.length || options.help ? 0 : 2;
	}
	const target =
		typeof options.target === 'string' ? path.resolve(options.target) : File.personalFile();
	if (options.formats) printFormats(library, out);
	else if (options.undo) out(File.undo(target));
	else if (options.detect) printDetected(out);
	else {
		const chosen = typeof options.format === 'string' ? options.format : undefined;
		const results = readSources(paths, chosen, library, out);
		if (results.length) importInto(target, results, options, library.Import, out);
	}
	return 0;
}

if (require.main === module) {
	try {
		process.exitCode = main(process.argv.slice(2), (line) => console.log(line));
	} catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}

module.exports = { main, parseArguments };
