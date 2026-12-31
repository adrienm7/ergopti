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
const { allOutputs } = require('../../build/generators/generators.cjs');
const { formerFolders, makeFinder, manifestValues } = require('./hits.cjs');
const { withoutHistory } = require('./history.cjs');

const { manifest, ids, rel } = repoPaths;

const EXEMPT_GLOBS = Object.freeze([
	`${path.posix.dirname(repoPaths.MANIFEST_REL)}/**`,
	...manifest.literal_holders,
	...manifest.history,
	'**/package-lock.json',
	'uv.lock',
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
	// The application is one of them, wherever the path manifest puts it.
	repoPaths.rel(repoPaths.APP_ID, 'module.json'),
	repoPaths.rel(repoPaths.APP_ID, 'package.json'),
	// A Swift package names its targets' folders relative to itself, as its
	// format requires, and can read no other file while it is loaded.
	'**/Package.swift'
]);

/** What no rule reads: every generated file. */
const exemptFiles = () => allOutputs();

const finder = (options) => {
	const find = makeFinder(
		manifestValues(manifest, ids),
		Object.keys(manifest.roots).map((id) => ids[id]),
		manifest.independent_projects,
		{ ...options, former: formerFolders(manifest, ids) }
	);
	return (rel, text) => find(rel, withoutHistory(rel, text));
};

/** Finds the literal repository paths of one file, those after a root variable included. */
const find = finder({ rooted: true });

module.exports = { EXEMPT_GLOBS, exemptFiles, find };
