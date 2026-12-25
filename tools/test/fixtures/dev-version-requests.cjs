// tools/test/fixtures/dev-version-requests.cjs

/**
 * ==============================================================================
 * MODULE: Dev Prerelease Version Requests
 * DESCRIPTION:
 * The cases of a `Dev-Prerelease: X.Y.Z` line: which tag the "Compute tag and
 * version" step of ci.yml plans, and which versions it refuses.
 *
 * WHY THIS EXISTS:
 * test-ci-release-reruns.cjs owns the scratch repositories and the runner of
 * that step, and calls this file with them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/**
 * Runs the cases with the helpers of the calling check.
 * @param {Object} tools - The caller's check, repository and plan helpers.
 */
module.exports = function devVersionRequests(tools) {
	const { check, repository, commit, git, plan, releases, refuses, mainBump, REQUEST } = tools;

	/** A dev commit message that requests a prerelease of `version`. */
	const requestOf = (version) => `chore(release): request\n\nDev-Prerelease: ${version}`;

	/** A repository whose last stable tag is v1.2.0 and newest dev tag v1.2.1-dev.7. */
	function versionedSeries(name) {
		const repo = repository(name, 'dev');
		git(repo, 'tag', 'v1.2.0', commit(repo, 'chore: the stable release'));
		git(repo, 'tag', 'v1.2.1-dev.7', commit(repo, 'fix: the last dev prerelease'));
		return repo;
	}

	check('dev: a requested version names the prerelease, and a later yes keeps it', () => {
		const repo = versionedSeries('request-version');
		const first = plan(repo, commit(repo, requestOf('2.0.0')), 'refs/heads/dev');
		assert.equal(first.status, 0, first.stdout + first.stderr);
		assert.deepEqual(first.outputs, {
			release: 'true',
			tag: 'v2.0.0-dev.1',
			version: '2.0.0-dev.1',
			title: 'Ergopti v2.0.0-dev.1',
			prerelease: 'true',
			channel: 'dev'
		});
		// Not published yet: a plain yes pushed after it does not cancel the version.
		releases(plan(repo, commit(repo, 'fix: one' + REQUEST), 'refs/heads/dev'), 'v2.0.0-dev.1');
		git(repo, 'tag', 'v2.0.0-dev.1', 'HEAD');
		releases(plan(repo, commit(repo, 'fix: two' + REQUEST), 'refs/heads/dev'), 'v2.0.0-dev.2');
		git(repo, 'tag', 'v2.0.0-dev.2', 'HEAD');
		// A stable hotfix below the core does not bring the series back down.
		git(repo, 'tag', 'v1.2.1', commit(repo, 'fix: a hotfix'));
		releases(plan(repo, commit(repo, 'fix: three' + REQUEST), 'refs/heads/dev'), 'v2.0.0-dev.3');
		git(repo, 'tag', 'v2.0.0-dev.3', 'HEAD');
		// The core's own stable release ends it.
		git(repo, 'tag', 'v2.0.0', commit(repo, 'chore: the 2.0.0 release'));
		releases(plan(repo, commit(repo, 'fix: four' + REQUEST), 'refs/heads/dev'), 'v2.0.1-dev.1');
	});

	check('dev: a requested version equal to the newest dev core continues its counter', () => {
		const repo = versionedSeries('request-same-core');
		releases(plan(repo, commit(repo, requestOf('1.2.1')), 'refs/heads/dev'), 'v1.2.1-dev.8');
	});

	check(
		'dev: a version the series cannot take fails until a newer commit names a valid one',
		() => {
			const repo = versionedSeries('request-refused');
			for (const [version, reason] of [
				['1.2.0', 'is not greater than the last stable tag v1\\.2\\.0'],
				['1.1.9', 'is not greater than the last stable tag v1\\.2\\.0'],
				['v2.0.0', "is neither 'yes' nor MAJOR"],
				['2.0', "is neither 'yes' nor MAJOR"],
				['2.0.0-dev.1', "is neither 'yes' nor MAJOR"],
				['02.0.0', "is neither 'yes' nor MAJOR"]
			]) {
				refuses(
					plan(repo, commit(repo, requestOf(version)), 'refs/heads/dev'),
					new RegExp(`::error::Dev-Prerelease '${version.replaceAll('.', '\\.')}' ${reason}`)
				);
			}
			releases(plan(repo, commit(repo, requestOf('2.0.0')), 'refs/heads/dev'), 'v2.0.0-dev.1');
			git(repo, 'tag', 'v2.0.0-dev.1', 'HEAD');
			refuses(
				plan(repo, commit(repo, requestOf('1.3.0')), 'refs/heads/dev'),
				/::error::Dev-Prerelease '1\.3\.0' is lower than the newest dev prerelease v2\.0\.0-dev\.1/
			);
		}
	);

	check(
		'main: a Dev-Prerelease version, even a malformed one, never names a stable release',
		() => {
			releases(mainBump('dev-version-on-main', [requestOf('2.0.0')]), 'v1.2.4');
			releases(mainBump('dev-malformed-on-main', [requestOf('v9')]), 'v1.2.4');
		}
	);
};
