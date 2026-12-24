// apps/site/src/web/lib/js/shareImage.js

/**
 * ==============================================================================
 * MODULE: Share Image
 * DESCRIPTION:
 * The picture the home pages and the former pages give when a link to them is
 * shared: its path, size and type, and its words with the products named.
 * The social preview tool draws it and writes share-image.json.
 * ==============================================================================
 */

import products from '#manifest/products.json' with { type: 'json' };
import { fillProducts, productNames } from '../i18n/core.js';
import picture from '../share-image.json' with { type: 'json' };

/** @type {Readonly<{path: string, width: number, height: number, type: string, alt: string}>} */
export const shareImage = Object.freeze({
	...picture,
	alt: fillProducts(picture.alt, productNames(products))
});
