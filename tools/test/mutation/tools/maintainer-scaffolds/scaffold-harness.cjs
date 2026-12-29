// tools/test/mutation/tools/maintainer-scaffolds/scaffold-harness.cjs

/**
 * ==============================================================================
 * MODULE: Scaffold Harness
 * DESCRIPTION:
 * Loads a `new:*` scaffold with its reads, writes and command-line runner
 * faked, so its command is run without touching the checkout.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const realFs = require('node:fs');

const repoPaths = require('../../../../lib/repo-paths.cjs');
const lib = require('../../../../maintainer/scaffold-lib.cjs');
const { fakeProcess, load } = require('../lib/load.cjs');

/**
 * Loads one scaffold.
 * @param {string} name The file name below {tools.maintainer}.
 * @param {{argv?: string[], texts?: object, existing?: string[], isMain?: boolean,
 *   stubs?: object, readTexts?: Function}} [world] `texts` answers every read by
 *   repository path; `existing` names the files already on the fake disk.
 * @returns {object} The exports, the registered runs, what was read and written.
 */
function scaffold(name, { argv = [], texts = {}, existing = [], isMain = true, stubs = {} } = {}) {
	const reads = [];
	const written = [];
	const runs = [];
	const onDisk = new Set(existing.map((rel) => path.join(repoPaths.REPO_ROOT, rel)));
	const loaded = load(`maintainer/${name}`, {
		isMain,
		process: fakeProcess({ argv: ['node', name, ...argv] }),
		stubs: {
			'node:fs': { ...realFs, existsSync: (file) => onDisk.has(file) },
			'./scaffold-lib.cjs': {
				...lib,
				localeInputs: (root) => {
					reads.push(['locales', root]);
					return ['locale-input'];
				},
				readTexts: (root, rels) => {
					reads.push([root, rels]);
					return texts;
				},
				writeFiles: async (root, files) => written.push([root, files]),
				run: (label, main) => runs.push({ label, main })
			},
			...stubs
		}
	});
	return { ...loaded, reads, written, runs };
}

module.exports = { ROOT: repoPaths.REPO_ROOT, scaffold };
