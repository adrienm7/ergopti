// tools/lib/site/competitors/competitors-judgement.cjs

/**
 * ==============================================================================
 * MODULE: Competitors Judgement
 * DESCRIPTION:
 * What the page of a family of tools says of each product, ours included: what
 * it does, its strengths, its weaknesses and the use it is right for. A product
 * with a description is on such a page, so it needs all of it.
 * ==============================================================================
 */

'use strict';

/**
 * Lists what a described product lacks.
 * @param {object} [product] A product block, none for an entry that references one.
 * @returns {string[]} The missing keys, none for a product without a description.
 */
function undescribed(product) {
	if (!product?.description) return [];
	return ['strengths', 'weaknesses', 'best_for'].filter((key) => !product[key]?.length);
}

/**
 * The sentences a family's page says of a product.
 * @param {object} [product] A product block, or our own side of a file.
 * @returns {string[]} None for a product without a description.
 */
function judgement({ description, strengths, weaknesses, best_for: best } = {}) {
	return description ? [description, ...strengths, ...weaknesses, best] : [];
}

module.exports = Object.freeze({ judgement, undescribed });
