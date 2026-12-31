// src/session.cjs

/**
 * ==============================================================================
 * MODULE: One Use Of A Repository
 * DESCRIPTION:
 * Opens a repository for one command: its configuration, its files, its record, and
 * the change it holds since it left the base.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { ConfigurationError, loadConfiguration } = require('./config.cjs');
const { isolatedGitEnvironment } = require('./git_environment.cjs');
const { trackedFiles } = require('./guard.cjs');
const { createPlanner } = require('./planner.cjs');
const { createSources } = require('./sources.cjs');

// A check nobody timed is taken for a short one.
const UNKNOWN_SECONDS = 1;
// A file just written counts before it is staged.
const PRESENT = ['--cached', '--others', '--exclude-standard'];

/** Runs Git in a checkout and returns what it prints. */
const gitIn = (root) => (args) =>
	execFileSync('git', args, {
		cwd: root,
		env: isolatedGitEnvironment(),
		encoding: 'utf8',
		maxBuffer: Number.POSITIVE_INFINITY,
		stdio: 'pipe',
		windowsHide: true
	});

/** The record of the repository; an empty one before the first. */
function readRecord(file) {
	if (!fs.existsSync(file)) return { known: [], checks: {} };
	try {
		const { known, checks } = JSON.parse(fs.readFileSync(file));
		return { known: [...known], checks: { ...checks } };
	} catch (error) {
		throw new ConfigurationError(`The record ${file} cannot be read: ${error.message}`);
	}
}

/** The seconds each check took, when the repository keeps them. */
function readDurations(root, { durations }) {
	if (durations === null) return {};
	const file = path.join(root, durations);
	if (!fs.existsSync(file)) return {};
	try {
		return { ...JSON.parse(fs.readFileSync(file)) };
	} catch (error) {
		throw new ConfigurationError(`The durations ${file} cannot be read: ${error.message}`);
	}
}

/**
 * Opens a repository.
 * @param {string} root Its checkout.
 * @param {string} [base] The branch the change will join, instead of the configured one.
 */
function openSession(root, base) {
	const configuration = loadConfiguration(root);
	const durations = readDurations(root, configuration);
	for (const check of configuration.checks)
		check.seconds ??= durations[check.id] ?? UNKNOWN_SECONDS;
	const git = gitIn(root);
	const tracked = [...trackedFiles(root, PRESENT)];
	const recordFile = path.join(root, configuration.record);
	const record = readRecord(recordFile);
	const sourcesOf = createSources(root, tracked);
	const planner = createPlanner(configuration, record, { root, sourcesOf });
	const trunk = base ?? configuration.base;
	return {
		root,
		configuration,
		durations,
		git,
		tracked,
		record,
		recordFile,
		sourcesOf,
		planner,
		trunk,
		/** Where the branch left its base, and every file that differs since. */
		change() {
			let start;
			try {
				start = git(['merge-base', '--end-of-options', trunk, 'HEAD']).trim();
			} catch {
				throw new ConfigurationError(`This checkout has no history in common with ${trunk}.`);
			}
			const paths = (args) => git(args).split('\0').filter(Boolean);
			const files = new Set([
				...paths(['diff', '--name-only', '--no-renames', '-z', start]),
				...paths(['ls-files', '--others', '--exclude-standard', '-z'])
			]);
			return { start, files: [...files].sort() };
		}
	};
}

module.exports = { openSession };
