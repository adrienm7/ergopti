// tools/test/push_gates/helpers/planner.cjs

/**
 * ==============================================================================
 * MODULE: A Planner Over A Small Repository
 * DESCRIPTION:
 * Loads verify-change.cjs anew with a repository, an inventory and programs of the
 * test's own, so that a test reads what the planner decides without a gate running,
 * and without the thousands of files of this checkout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const Module = require('node:module');
const path = require('node:path');
const Features = require('../../lib/change-features.cjs');
const Evidence = require('../../lib/gate-evidence.cjs');
const { REPO_ROOT } = require('../../../lib/repo-paths.cjs');

const FILE = require.resolve('../../verify-change.cjs');
// The planner reads the text of a change through it, so it meets the same programs.
const DIFF_TEXT = require.resolve('../../lib/diff-text.cjs');
const APP = Features.APP_ROOT;
const own = (file) => path.relative(REPO_ROOT, file).split(path.sep).join('/');

/**
 * The file system with these files in place of the ones of the repository, and these
 * programs installed beside it.
 */
function planted(files, installed) {
	const inside = (file) => typeof file === 'string' && !own(file).startsWith('..');
	const names = Object.keys(files);
	const below = (folder) => names.filter((name) => name.startsWith(`${folder}/`));
	return {
		...fs,
		existsSync(file) {
			if (!inside(file) || installed.includes(file))
				return installed.includes(file) || fs.existsSync(file);
			return Object.hasOwn(files, own(file)) || below(own(file)).length > 0;
		},
		readFileSync(file, encoding) {
			if (!inside(file)) return fs.readFileSync(file, encoding);
			assert.equal(encoding, 'utf8');
			if (!Object.hasOwn(files, own(file))) throw new Error(`no ${own(file)}`);
			return files[own(file)];
		},
		readdirSync(folder, options) {
			assert.deepEqual(options, { withFileTypes: true });
			if (below(own(folder)).length === 0) throw new Error(`no ${own(folder)}`);
			const rest = below(own(folder)).map((name) => name.slice(own(folder).length + 1));
			return [...new Set(rest.map((name) => name.split('/')[0]))].map((name) => ({
				name,
				isDirectory: () => !rest.includes(name)
			}));
		}
	};
}

/**
 * Loads a planner of its own.
 * @param {object} [options]
 * @param {Record<string, string>} [options.files] The files of the repository.
 * @param {string[]} [options.installed] Programs of the host, by their path.
 * @param {object[]} [options.checks] The JS inventory.
 * @param {string[]} [options.domains] The features.
 * @param {Record<string, object>} [options.doubles] Other modules by their require name.
 * @returns {object} The exports of verify-change.cjs.
 */
function loadPlanner({ files = {}, installed = [], checks = [], domains = [], doubles = {} } = {}) {
	const loads = {
		'node:fs': planted(files, installed),
		'node:child_process': {
			execFileSync: () => assert.fail('no program is started'),
			spawn: () => assert.fail('no program is started'),
			spawnSync: () => assert.fail('no program is started')
		},
		'../lib/drivers/driver-files.cjs': {
			filesUnder: (folder, isSkipped) =>
				Object.keys(files)
					.filter((name) => name.startsWith(`${own(folder)}/`) && !name.split('/').some(isSkipped))
					.map((name) => path.join(REPO_ROOT, name))
		},
		'./lib/change-features.cjs': {
			...Features,
			featureDomains: () => domains,
			loadInventory: () => ({ checks })
		},
		'./lib/check-scans.cjs': { checksScanning: () => [] },
		...doubles
	};
	for (const name of ['node:child_process', './lib/change-features.cjs'])
		if (doubles[name])
			loads[name] = { ...(name.startsWith('.') ? Features : childProcess), ...doubles[name] };
	const forget = () => [FILE, DIFF_TEXT].forEach((file) => delete require.cache[file]);
	forget();
	const load = Module._load;
	Module._load = function (request, parent, isMain) {
		const isDoubled =
			parent?.filename === FILE ||
			(parent?.filename === DIFF_TEXT && request === 'node:child_process');
		if (isDoubled && Object.hasOwn(loads, request)) return loads[request];
		return load.call(this, request, parent, isMain);
	};
	try {
		return require(FILE);
	} finally {
		Module._load = load;
		forget();
	}
}

module.exports = { APP, Evidence, loadPlanner };
