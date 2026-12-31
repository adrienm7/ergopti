// tools/lib/site/competitors/competitors-site.cjs

/**
 * ==============================================================================
 * MODULE: Competitors Site Projection
 * DESCRIPTION:
 * Projects the competitors registry into the website's content model, which
 * codegen-site-content.cjs writes under `comparisons`.
 * ==============================================================================
 */

'use strict';

const { loadUserFeatures } = require('../../features/user-features.cjs');
const { loadModules } = require('../../modules/modules.cjs');
const competitors = require('./competitors.cjs');
const { ownSide } = require('./own-side.cjs');

/**
 * Projects every product for the website's model: the product's facts, then
 * what each module says about it. No revision of ours is included, so the
 * committed model changes only with the files.
 * @param {ReturnType<typeof competitors.validateCompetitors>} files The parsed files.
 * @returns {object[]} One row per product id, sorted by id.
 */
function siteProducts(files) {
	return [...competitors.products(files)]
		.sort(([a], [b]) => (a < b ? -1 : 1))
		.map(([id, product]) => ({ id, ...product, modules: siteModules(files, id, product) }));
}

/**
 * Our own side of each module that compares: its answers, and what the page of a family says of
 * ours where the module describes it.
 * @param {ReturnType<typeof competitors.validateCompetitors>} files The parsed files.
 * @param {ReturnType<typeof loadUserFeatures>} model What our products do on each system.
 * @param {ReturnType<typeof loadModules>} modules The module registry.
 * @returns {object[]} One row per module, sorted by folder.
 */
function siteOurs(files, model = loadUserFeatures(), modules = loadModules()) {
	const described = new Map(files.map(({ module, file }) => [module, file.ours]));
	return ownSide(files, model, modules).map((side) => ({ ...side, ...described.get(side.module) }));
}

/**
 * Lists what each module says about one product.
 * @param {ReturnType<typeof competitors.validateCompetitors>} files The parsed files.
 * @param {string} id The product id.
 * @param {object} product Its product block.
 * @returns {object[]} One row per module comparing with it.
 */
function siteModules(files, id, product) {
	return files.flatMap(({ module, file }) =>
		file.competitors
			.filter((entry) => entry.id === id)
			.map((entry) => ({
				module,
				...(entry.summary ? { summary: entry.summary } : {}),
				features: entry.features.map((f) => ({ ...f, ...competitors.factContext(f, product) })),
				they_do_better: entry.better,
				we_differ: entry.differences
			}))
	);
}

module.exports = Object.freeze({ siteOurs, siteProducts });
