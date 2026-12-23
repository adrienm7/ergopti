// apps/site/src/web/lib/islands/keyviz/index.js

import { GEOMETRIES, getGeometry, mountKeyviz, parseKeylayout } from '@ergopti/keyviz';
import { SITE_GEOMETRY } from '../../keyboard/siteGeometry.js';
import keylayout from '#layouts-registry/ergopti/ergopti.keylayout?raw';

/**
 * Put a live board in the page, drawn by the package as its readers would mount
 * it: its own look, its own selectors, the layout the site is about.
 * @param {HTMLElement} target The box it fills.
 * @param {string} name The layout's name.
 */
export function start(target, name) {
	target.replaceChildren();
	// The package's own words, whatever the language of the page.
	target.lang = 'en';
	mountKeyviz(target, {
		model: parseKeylayout(keylayout, { convention: 'iso' }),
		geometry: getGeometry(SITE_GEOMETRY),
		options: { name },
		controls: { layers: true, geometries: Object.keys(GEOMETRIES) },
		exports: true,
		colorLegend: 'fingers'
	});
}
