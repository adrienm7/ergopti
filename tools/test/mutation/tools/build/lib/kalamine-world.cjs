// tools/test/mutation/tools/build/lib/kalamine-world.cjs

/**
 * ==============================================================================
 * MODULE: Kalamine Import Test World
 * DESCRIPTION:
 * The fake checkouts, git and kalamine the Kalamine import suites run over.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../../../../lib/repo-paths.cjs');
const { loadTool, memoryFs } = require('./tool-loader.cjs');

const TOOL = 'imports/import-kalamine-layouts.cjs';
const LIBRARY = repoPaths.abs('analyzer', 'catalog', 'common', 'layout_library.json');
const COMMITTED = JSON.parse(fs.readFileSync(LIBRARY, 'utf8'));
const FOLDER = path.resolve('/checkouts');
const EXPOSE = [
	'REPOSITORIES',
	'DUPLICATES',
	'gitShow',
	'kalamineBuild',
	'checkKalamine',
	'readSource',
	'sortedRules',
	'sourcePath',
	'merge'
];
const git = (repository) => path.join(FOLDER, repository, '.git');

/** The files a full set of checkouts holds, with the small library given. */
const disk = (library) => ({
	...Object.fromEntries(
		[
			'ergol',
			'erglace_cmoinard',
			'erglace_lysquid',
			'erglace_ng',
			'ergaie',
			'colemak_french_touch',
			'x_keyboard'
		].map((name) => [git(name), ''])
	),
	[path.join(repoPaths.REPO_ROOT, '.git')]: '',
	...(library ? { [LIBRARY]: JSON.stringify(library) } : {})
});

/**
 * The tool with fake processes: git shows `show(commit:path)`, and kalamine
 * writes what `build(source text)` gives.
 * @param {object} options - loadTool's options, with files, show, build, stubs.
 * @returns {object} loadTool's result, with memory and calls.
 */
function load({ files = disk(), show, build, stubs, ...options } = {}) {
	const memory = memoryFs(files);
	const calls = [];
	const tool = loadTool(TOOL, {
		expose: EXPOSE,
		...options,
		stubs: {
			'node:fs': memory,
			'node:child_process': {
				execFileSync(command, args, settings) {
					calls.push([command, args, settings]);
					if (command === 'git') return Buffer.from(show(args[3]));
					memory.writeFileSync(args[3], build(memory.readFileSync(args[1], 'utf8')));
					return null;
				}
			},
			...stubs
		}
	});
	return { ...tool, memory, calls };
}

module.exports = {
	TOOL,
	LIBRARY,
	COMMITTED,
	FOLDER,
	git,
	disk,
	load
};
