// tools/maintainer/windows-live-checks-config.cjs

/**
 * ==============================================================================
 * MODULE: Windows Live Checks, the configuration
 * DESCRIPTION:
 * Reads the configuration a driver under check wrote, as dotted keys, alone or over
 * the manifest's defaults, and compares two moments of it.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const { parse: parseToml } = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');

/**
 * Flattens a parsed TOML value into dotted-key to JSON text pairs.
 * @param {*} value A parsed value.
 * @param {string} [prefix] Key path so far.
 * @param {object} [out] Accumulator.
 * @returns {Object<string, string>}
 */
function flattenToml(value, prefix = '', out = {}) {
	if (value && typeof value === 'object' && !Array.isArray(value)) {
		for (const [key, inner] of Object.entries(value))
			flattenToml(inner, prefix ? prefix + '.' + key : key, out);
	} else out[prefix] = JSON.stringify(value);
	return out;
}

/**
 * The driver's configuration as dotted keys, `{}` when there is none yet.
 * @param {object} session The session.
 * @returns {Object<string, string>}
 */
function configSnapshot(session) {
	const text = session.configText();
	return text ? flattenToml(parseToml(text)) : {};
}

/**
 * The configuration the driver acts on: the stored keys over the manifest
 * defaults. The driver stores sparsely, so a choice equal to its default
 * removes the key instead of writing it.
 * @param {object} session The session.
 * @returns {Object<string, string>}
 */
function effectiveConfig(session) {
	const template = repoPaths.abs('ergoptia.windows', '_generated', 'config_template.toml');
	const defaults = flattenToml(parseToml(fs.readFileSync(template, 'utf8')));
	return { ...defaults, ...configSnapshot(session) };
}

/**
 * The keys whose value differs between two snapshots.
 * @param {Object<string, string>} before Earlier snapshot.
 * @param {Object<string, string>} after Later snapshot.
 * @returns {{key: string, before: string|undefined, after: string|undefined}[]}
 */
function diffSnapshots(before, after) {
	const keys = new Set([...Object.keys(before), ...Object.keys(after)]);
	return [...keys]
		.sort()
		.filter((key) => before[key] !== after[key])
		.map((key) => ({ key, before: before[key], after: after[key] }));
}

module.exports = { configSnapshot, diffSnapshots, effectiveConfig };
