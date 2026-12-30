// tools/ci/scope/site-matrix.cjs

/** Transport the complete authored site map through adjacent Build and Testbuild stages. */
'use strict';

const { expand: repoPath } = require('../../lib/repo-paths.cjs');
const fs = require('node:fs');
const { siteLots, selectSiteLot } = require('../../dev/site/site-context.cjs');
const { planShards } = require('../../test/browser/site-accessibility.playwright.cjs');

/**
 * Both Build cells forward the same whole admitted map, never a row-dependent
 * output, with the accessibility scan's matrix: every site lot times every
 * shard of the scan (planShards), all of which Install and launch requires.
 */
function planSiteLots(mode, env) {
	if (!['plan', 'admit'].includes(mode)) throw new Error('Unknown site matrix operation');
	const metadata = siteLots();
	if (mode === 'admit') {
		const row = selectSiteLot(env.SITE_LOT, env.SITE_METADATA);
		if (row.target !== env.ERGOPTI_SITE_TARGET || row.base_path !== env.BASE_PATH)
			throw new Error('Selected site lot differs from the actual build target and base');
	}
	const lot = Object.keys(metadata);
	return { matrix: { lot }, metadata, a11yMatrix: { lot, shard: Object.keys(planShards()) } };
}

if (require.main === module) {
	if (process.argv.length !== 3 || !process.env.GITHUB_OUTPUT)
		throw new Error(
			repoPath('Usage: node {tools.ci}/scope/site-matrix.cjs plan|admit with GITHUB_OUTPUT')
		);
	const { matrix, metadata, a11yMatrix } = planSiteLots(process.argv[2], process.env);
	fs.appendFileSync(
		process.env.GITHUB_OUTPUT,
		'matrix=' +
			JSON.stringify(matrix) +
			'\nmetadata=' +
			JSON.stringify(metadata) +
			'\na11y_matrix=' +
			JSON.stringify(a11yMatrix) +
			'\n'
	);
}

module.exports = { planSiteLots };
