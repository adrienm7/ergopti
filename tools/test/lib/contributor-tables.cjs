// tools/test/lib/contributor-tables.cjs

/**
 * ==============================================================================
 * MODULE: The Feature Tables No Package Carries
 * DESCRIPTION:
 * The tables beside the feature manifest that only the generators, the checks and the
 * documentation read. The payload checks of the three systems refuse a package that
 * carries one.
 *
 * ROOT CAUSE ENCODED:
 * Only behaviors.json was left out. The parity tables shipped in every package without
 * a reader, and the phone table, 76 KB of it, took the Flatpak over its size budget.
 * ==============================================================================
 */

'use strict';

const TABLES = new Set([
	'behaviors.json',
	'linux_evidence.json',
	'phone_parity.toml',
	'platform_parity.toml',
	'requirements.toml'
]);

/**
 * Whether a file is one of these tables.
 * @param {string} file A path of the repository or of a package.
 * @returns {boolean}
 */
function isContributorTable(file) {
	const parts = file.split('/');
	return parts.slice(-4, -1).join('/') === 'settings/data/features' && TABLES.has(parts.at(-1));
}

module.exports = { isContributorTable };
