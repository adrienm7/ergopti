// tools/migrate/migrate.cjs

/**
 * ==============================================================================
 * MODULE: Migrate Command Line
 * DESCRIPTION:
 * `npm run migrate -- <file or folder>…` imports snippets from another text
 * expander into Ergoptia's personal hotstrings without the application, on
 * Windows, macOS and Linux. It runs the shared parser the editor runs
 * (tools/lib/hotstring-import.cjs) and writes the file the drivers read.
 *
 * USAGE:
 *   npm run migrate -- --detect                 list the tools found on this computer
 *   npm run migrate -- <path>…                  preview the import (writes nothing)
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
const Loader = require('../lib/hotstring-import.cjs');
const File = require('../lib/hotstring-import-file.cjs');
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
		const resolution = row.status === 'conflict' ? `  [${row.resolution}]` : '';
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

/**
 * Runs the command line.
 * @param {string[]} argv - The arguments after the script.
 * @param {function(string): void} out - Where to print.
 * @returns {number} The exit code.
 */
function main(argv, out) {
	const { options, paths } = parseArguments(argv);
	const Import = Loader.load();
	const catalogue = JSON.parse(
		fs.readFileSync(shared('hotstrings', 'data', 'import_sources.json'), 'utf8')
	);
	if (options.help || (!paths.length && !options.detect && !options.formats && !options.undo)) {
		out(
			fs
				.readFileSync(__filename, 'utf8')
				.split('USAGE:')[1]
				.split(' * ====')[0]
				.replace(/^ \* ?/gm, '')
		);
		return paths.length || options.help ? 0 : 2;
	}
	if (options.formats) {
		for (const format of Import.formats)
			out(`${format.id.padEnd(26)} ${Import.catalogueEntry(format.id).name}`);
		return 0;
	}
	const target =
		typeof options.target === 'string' ? path.resolve(options.target) : File.personalFile();
	if (options.undo) {
		out(File.undo(target));
		return 0;
	}
	if (options.detect) {
		const found = File.detectInstalled(catalogue);
		if (!found.length)
			out(
				'No supported tool keeps its data in its default folder here; export from the tool instead.'
			);
		for (const entry of found) out(`${entry.name}: ${entry.path}`);
		return 0;
	}
	const before = fs.existsSync(target) ? fs.readFileSync(target, 'utf8') : '';
	const model = File.readModel(before);
	const results = paths.map((given) => {
		const { name, entries } = Loader.readEntries(path.resolve(given));
		return Import.parse(
			Import.makeSource(name, entries),
			typeof options.format === 'string' ? options.format : undefined
		);
	});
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
	if (!options.write) {
		out(`Preview only: add --write to import into ${target}.`);
		return 0;
	}
	if (!applied.changes.length) {
		out('Nothing to write.');
		return 0;
	}
	const after = File.editText(before, applied.changes, Import);
	File.verify(after, applied.data);
	const written = File.writeImport(target, before, after, new Date());
	out(
		`Imported into ${target}${written.backup ? ` (backup: ${written.backup})` : ''}. Undo with: npm run migrate -- --undo`
	);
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
