// apps/site/src/web/lib/js/shareImage.js

/**
 * ==============================================================================
 * MODULE: Share Image
 * DESCRIPTION:
 * The picture each home page gives when a link to it is shared, with the title in
 * its language: its path, size and type, and its words with the products named.
 * The social preview tool draws it and writes share-image.json.
 * ==============================================================================
 */

import products from '#manifest/products.json' with { type: 'json' };
import { fillProducts, productNames } from '../i18n/core.js';
import pictures from '../share-image.json' with { type: 'json' };

/**
 * The picture of each language of the site.
 * @type {Readonly<Record<string, Readonly<{path: string, width: number, height: number,
 *   type: string, alt: string}>>>}
 */
export const shareImages = Object.freeze(
	Object.fromEntries(
		Object.entries(pictures).map(([language, picture]) => [
			language,
			Object.freeze({ ...picture, alt: fillProducts(picture.alt, productNames(products)) })
		])
	)
);
