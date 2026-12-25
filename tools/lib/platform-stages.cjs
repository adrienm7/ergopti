// tools/lib/platform-stages.cjs

/**
 * ==============================================================================
 * MODULE: Platform Release Stages
 * DESCRIPTION:
 * Serves the release stage of the app on each system (alpha, beta or stable)
 * from the platforms manifest, its one declaration. The README files said alpha
 * while the site said beta: every surface now asks this module.
 *
 * FEATURES & RATIONALE:
 * 1. A stage with a notice shows; « stable » has none and shows nothing, so no
 *    reader tests for the word itself.
 * 2. Fail fast: an unknown stage or system, a missing text or an extra field
 *    stops the tool that reads it.
 *
 * USAGE:  node {tools.lib}/platform-stages.cjs notice <system>
 * Prints the sentence of the system's stage, or an empty line.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { MANIFEST_REL: PATHS_REL, REPO_ROOT } = require('./repo-paths.cjs');

/** The declaration, beside the other manifests. */
const SOURCE_REL = path.posix.join(path.posix.dirname(PATHS_REL), 'platforms.json');

const isText = (value) => typeof value === 'string' && value.trim() !== '';

/**
 * Refuses a manifest whose stages or systems are incomplete.
 * @param {object} manifest The parsed platforms manifest.
 * @returns {object} The same manifest.
 */
function validate(manifest) {
	const fail = (message) => {
		throw new Error(`${SOURCE_REL}: ${message}`);
	};
	if (manifest.schema !== 1) fail(`unsupported schema ${manifest.schema}`);
	for (const [id, { meaning, notice }] of Object.entries(manifest.stages)) {
		if (!isText(meaning)) fail(`stage ${id} says nothing of what it means`);
		if (notice !== undefined && !(isText(notice) && notice.includes('{system}')))
			fail(`the notice of ${id} does not name the {system}`);
	}
	for (const [id, { name, stage }] of Object.entries(manifest.systems)) {
		if (!isText(name)) fail(`system ${id} has no name`);
		if (!Object.hasOwn(manifest.stages, stage))
			fail(`${id} is « ${stage} », not one of ${Object.keys(manifest.stages).join(', ')}`);
	}
	return manifest;
}

const committed = validate(JSON.parse(fs.readFileSync(path.join(REPO_ROOT, SOURCE_REL), 'utf8')));

/**
 * What a system shows of its stage.
 * @param {string} id The system: windows, macos, linux or android.
 * @param {object} [manifest] A platforms manifest; the committed one by default.
 * @returns {{shown: string|null, notice: string}} The stage to write beside the
 *   name, null for none, and its sentence, empty for none.
 */
function stageOf(id, manifest = committed) {
	if (!Object.hasOwn(manifest.systems, id)) throw new Error(`${SOURCE_REL}: no system « ${id} »`);
	const { name, stage } = manifest.systems[id];
	const { notice } = manifest.stages[stage];
	return notice
		? { shown: stage, notice: notice.replaceAll('{system}', name) }
		: { shown: null, notice: '' };
}

module.exports = Object.freeze({ SOURCE_REL, manifest: committed, stageOf, validate });

if (require.main === module) {
	const [command, system, ...rest] = process.argv.slice(2);
	if (command !== 'notice' || !system || rest.length > 0) {
		console.error('usage: platform-stages.cjs notice <system>');
		process.exitCode = 2;
	} else console.log(stageOf(system).notice);
}
