// tools/ci/runner/paths-env.cjs

/**
 * ==============================================================================
 * MODULE: CI Paths Environment
 * DESCRIPTION:
 * Prints every root and anchor of manifest/paths.json as P_<ID>=<path> and
 * every current product name as PRODUCT_<PRODUCT>_<FIELD>=<value>, one per
 * line, for `node tools/ci/runner/paths-env.cjs >> "$GITHUB_ENV"`. Workflow steps then
 * use ${{ env.P_ERGOPTIA_WINDOWS }} instead of a literal folder.
 * ==============================================================================
 */

'use strict';

const { ids } = require('../../lib/repo-paths.cjs');
const products = require('../../lib/product/products.cjs');

const envName = (id) => id.toUpperCase().replace(/[^A-Z0-9]/g, '_');

/**
 * The environment lines of the path ids and the current product names.
 * @param {Record<string, string>} paths Each path id and its folder.
 * @param {object} naming The product manifest.
 * @returns {string} One NAME=value per line, newline-terminated.
 */
function environmentLines(paths, naming) {
	const lines = Object.entries(paths).map(([id, value]) => `P_${envName(id)}=${value}`);
	lines.push(`PRODUCT_REVERSE_DNS=${naming.reverse_dns.current}`);
	for (const [id, product] of Object.entries(naming.products))
		for (const [field, value] of Object.entries(product.current))
			lines.push(`PRODUCT_${envName(id)}_${envName(field)}=${value}`);
	return `${lines.join('\n')}\n`;
}

if (require.main === module) process.stdout.write(environmentLines(ids, products.manifest));

module.exports = { environmentLines };
