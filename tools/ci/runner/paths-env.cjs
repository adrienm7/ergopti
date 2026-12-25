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
const lines = Object.entries(ids).map(([id, value]) => `P_${envName(id)}=${value}`);
lines.push(`PRODUCT_REVERSE_DNS=${products.manifest.reverse_dns.current}`);
for (const [id, product] of Object.entries(products.manifest.products))
	for (const [field, value] of Object.entries(product.current))
		lines.push(`PRODUCT_${envName(id)}_${envName(field)}=${value}`);
process.stdout.write(`${lines.join('\n')}\n`);
