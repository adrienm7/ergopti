// tools/ci/security/download-sites.cjs

/**
 * ==============================================================================
 * MODULE: Download Sites Gate
 * DESCRIPTION:
 * Proves that nothing heavy downloads behind the user's back, on Windows,
 * macOS and Linux: every driver source that can start a download (a model, a
 * runtime, a Python, a release, an installer) is registered in
 * {tools.ci}/security/download-sites.json with the trigger that admits it (an explicit
 * menu action, a consent question, or the AI feature the user enabled) and
 * the guard that enforces that trigger in its own source; and the boot paths
 * of the three drivers keep the guards that make every AI download
 * unreachable while AI is disabled, which the shared default configuration
 * declares.
 *
 * FEATURES & RATIONALE:
 * 1. Closed inventory: each primitive (an owned HTTP download, curl writing a
 *    file, an Ollama pull, a Python package install, a Hugging Face snapshot,
 *    the Windows and macOS native download transports) is a pattern; a match
 *    in a source file the registry does not name fails, so a new download
 *    site cannot ship unreviewed.
 * 2. Ratchet: a registered site names its exact count per primitive; a count
 *    that grows or drops fails until the entry is reviewed again.
 * 3. Guards: every site names a pattern that must occur in its source (or in
 *    the file named by guard_path): the consent question, the enabled check or
 *    the menu callback that admits it. Removing the guard fails the gate.
 * 4. AI off by default: the shared AI default must be disabled and each
 *    driver's boot gate pattern (ai_off) must hold, so with the default
 *    configuration no AI download path is reachable.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath } = require('../../lib/repo-paths.cjs');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { TREES_REL } = require('../../lib/paths.cjs');

const POLICY_PATH = path.join(__dirname, 'download-sites.json');
const SCOPE = `${TREES_REL}/`;
const SOURCE = /\.(lua|ahk|ps1|sh|py|swift|cs)$/;
// Test trees and their fixtures never ship as driver behavior.
const EXCLUDED = /\/(tests|Tests|testdata)\//;
const TRIGGERS = new Set(['user_action', 'consent', 'ai_enabled']);

/**
 * Validates the policy's shape and compiles its patterns.
 * @param {object} policy Parsed download-sites.json.
 * @returns {object} The policy with RegExp objects.
 * @throws {Error} On any malformed entry.
 */
function validatePolicy(policy) {
	if (!policy || policy.schema !== 1) throw new Error('download-sites: schema 1 expected');
	if (!Array.isArray(policy.primitives) || policy.primitives.length === 0)
		throw new Error('download-sites: primitives must be a nonempty array');
	const ids = new Set();
	const primitives = policy.primitives.map((entry) => {
		if (typeof entry.id !== 'string' || ids.has(entry.id))
			throw new Error(`download-sites: primitive id ${entry.id} is missing or repeated`);
		if (typeof entry.why !== 'string' || entry.why === '')
			throw new Error(`download-sites: primitive ${entry.id} needs its why`);
		ids.add(entry.id);
		return { ...entry, regex: new RegExp(entry.pattern, 'g') };
	});
	const paths = new Set();
	const sites = (policy.sites || []).map((site) => {
		if (typeof site.path !== 'string' || paths.has(site.path))
			throw new Error(`download-sites: site path ${site.path} is missing or repeated`);
		paths.add(site.path);
		if (!TRIGGERS.has(site.trigger))
			throw new Error(`download-sites: ${site.path} has an unknown trigger ${site.trigger}`);
		if (typeof site.guard !== 'string' || site.guard === '')
			throw new Error(`download-sites: ${site.path} needs the guard that enforces its trigger`);
		if (typeof site.why !== 'string' || site.why === '')
			throw new Error(`download-sites: ${site.path} needs its why`);
		if (!site.counts || typeof site.counts !== 'object')
			throw new Error(`download-sites: ${site.path} needs its counts`);
		for (const [id, count] of Object.entries(site.counts))
			if (!ids.has(id) || !Number.isInteger(count) || count < 1)
				throw new Error(`download-sites: ${site.path} counts ${id}=${count} is invalid`);
		return { ...site, guardRegex: new RegExp(site.guard) };
	});
	const aiOff = (policy.ai_off || []).map((entry) => {
		if (
			typeof entry.path !== 'string' ||
			typeof entry.pattern !== 'string' ||
			typeof entry.why !== 'string'
		)
			throw new Error('download-sites: every ai_off entry needs path, pattern and why');
		return { ...entry, regex: new RegExp(entry.pattern) };
	});
	for (const os of ['windows', 'macos', 'linux'])
		if (!aiOff.some((entry) => entry.os === os))
			throw new Error(`download-sites: ai_off has no boot gate for ${os}`);
	if (
		!policy.default_ai ||
		typeof policy.default_ai.path !== 'string' ||
		typeof policy.default_ai.key !== 'string'
	)
		throw new Error('download-sites: default_ai must name the shared default and its key');
	return { ...policy, primitives, sites, aiOff };
}

/**
 * The shipped driver sources the gate scans.
 * @returns {string[]} Repository-relative paths.
 */
function listSources() {
	return execFileSync('git', ['ls-files', '-z', SCOPE], {
		cwd: ROOT,
		encoding: 'utf8',
		maxBuffer: 1 << 28
	})
		.split('\0')
		.filter((file) => file && SOURCE.test(file) && !EXCLUDED.test(file));
}

/**
 * Counts each primitive in one source text.
 * @param {object[]} primitives Compiled primitives.
 * @param {string} text Source text.
 * @returns {object} id -> count, only nonzero counts.
 */
function countPrimitives(primitives, text) {
	const counts = {};
	for (const primitive of primitives) {
		primitive.regex.lastIndex = 0;
		const found = (text.match(primitive.regex) || []).length;
		if (found > 0) counts[primitive.id] = found;
	}
	return counts;
}

/**
 * Checks sources against the compiled policy.
 * @param {object} policy Result of validatePolicy().
 * @param {string[]} files Source paths to scan.
 * @param {function(string): (string|null)} read Reads a path; null when absent.
 * @returns {{errors: string[], found: object}} Every violation, and the counts seen.
 */
function check(policy, files, read) {
	const errors = [];
	const found = {};
	const registered = new Map(policy.sites.map((site) => [site.path, site]));
	for (const file of files) {
		const text = read(file);
		if (text === null) continue;
		const counts = countPrimitives(policy.primitives, text);
		if (Object.keys(counts).length === 0) continue;
		found[file] = counts;
		if (!registered.has(file))
			errors.push(
				`${file}: unregistered download site ${JSON.stringify(counts)}; register it in ${repoPath('{tools.ci}')}/security/download-sites.json with the trigger and guard that admit it`
			);
	}
	for (const site of policy.sites) {
		const text = read(site.path);
		if (text === null) {
			errors.push(`${site.path}: registered download site no longer exists; remove its entry`);
			continue;
		}
		const counts = found[site.path] || {};
		const ids = new Set([...Object.keys(counts), ...Object.keys(site.counts)]);
		for (const id of ids)
			if ((counts[id] || 0) !== (site.counts[id] || 0))
				errors.push(
					`${site.path}: ${id} occurs ${counts[id] || 0} times, registered ${site.counts[id] || 0}; review the site and update its entry`
				);
		const guardFile = site.guard_path || site.path;
		const guardText = guardFile === site.path ? text : read(guardFile);
		if (guardText === null || !site.guardRegex.test(guardText))
			errors.push(
				`${site.path}: its ${site.trigger} guard /${site.guard}/ is missing from ${guardFile}`
			);
	}
	for (const gate of policy.aiOff) {
		const text = read(gate.path);
		if (text === null || !gate.regex.test(text))
			errors.push(
				`${gate.path} (${gate.os}): the AI-off boot gate /${gate.pattern}/ is missing: ${gate.why}`
			);
	}
	const defaults = read(policy.default_ai.path);
	let value;
	try {
		value = JSON.parse(defaults)[policy.default_ai.key];
	} catch {
		value = undefined;
	}
	if (value !== false)
		errors.push(
			`${policy.default_ai.path}: ${policy.default_ai.key} must default to false (found ${value})`
		);
	return { errors, found };
}

/**
 * Reads a repository file, or null when absent.
 * @param {string} file Repository-relative path.
 * @returns {string|null}
 */
function readRepo(file) {
	const absolute = path.join(ROOT, file);
	return fs.existsSync(absolute) ? fs.readFileSync(absolute, 'utf8') : null;
}

/** Runs the gate on this checkout; exits 1 on any violation. */
function main() {
	const policy = validatePolicy(require('../../lib/repo-paths.cjs').readData(POLICY_PATH));
	const { errors, found } = check(policy, listSources(), readRepo);
	if (process.argv.includes('--list')) {
		for (const [file, counts] of Object.entries(found)) console.log(file, JSON.stringify(counts));
	}
	if (errors.length > 0) {
		for (const error of errors) console.error(`FAIL ${error}`);
		process.exit(1);
	}
	console.log(
		`download-sites: ${policy.sites.length} registered download sites, ${policy.aiOff.length} AI-off boot gates, AI disabled by default.`
	);
}

if (require.main === module) main();

module.exports = { POLICY_PATH, validatePolicy, listSources, countPrimitives, check, readRepo };
