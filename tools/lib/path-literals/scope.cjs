// tools/lib/path-literals/scope.cjs

/**
 * ==============================================================================
 * MODULE: Scope Of The Path Rule
 * DESCRIPTION:
 * The files the rule « no repository path is written in code » covers, and the
 * finder set up on the manifest. The path ratchet and the codemod read both
 * here, so they judge the same files by the same patterns.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');
const { allOutputs } = require('../../build/generators.cjs');
const { makeFinder, manifestValues } = require('./hits.cjs');
const { withoutHistory } = require('./history.cjs');

const { manifest, ids, rel } = repoPaths;
const BASELINE_REL = rel('tools.lint', 'baselines/repo-path-literal-baseline.json');

const EXEMPT_GLOBS = Object.freeze([
	`${path.posix.dirname(repoPaths.MANIFEST_REL)}/**`,
	...manifest.literal_holders,
	...manifest.history,
	'**/package-lock.json',
	'uv.lock',
	// The JS suite registry lists each test by its path: a sanctioned consumer.
	`${rel('tools.test')}/features/*/suite.json`,
	'.claude/**',
	// A self-contained package names its own files relative to itself, and
	// may not read the manifest (it imports nothing of the repository).
	`${rel('keyviz')}/**`,
	// The browser hotstring engine names its own files the same way; its tests
	// reach repository folders only through manifest ids (repository_root.ts).
	`${rel('hotstrings_web')}/**`,
	// A module's manifests name its files relative to the module folder by
	// their schema (module.json entry and where, package.json main, exports
	// and files), never a folder of the repository.
	`${rel('packages')}/**/module.json`,
	`${rel('packages')}/**/package.json`,
	'apps/*/module.json',
	'apps/*/package.json',
	// A Swift package names its targets' folders relative to itself, as its
	// format requires, and can read no other file while it is loaded.
	'**/Package.swift'
]);

/** What no rule reads: the baseline itself and every generated file. */
const exemptFiles = () => [BASELINE_REL, ...allOutputs()];

const finder = (options) => {
	const find = makeFinder(
		manifestValues(manifest, ids),
		Object.keys(manifest.roots).map((id) => ids[id]),
		manifest.independent_projects,
		options
	);
	return (rel, text) => find(rel, withoutHistory(rel, text));
};

/** Finds the literal repository paths of one file, as the ratchet counts them. */
const find = finder();
/** The same, with those written after the repository's own folder. */
const findEvery = finder({ rooted: true });

module.exports = { BASELINE_REL, EXEMPT_GLOBS, exemptFiles, find, findEvery };
