// tools/site-seo/lib/statistics.js

/**
 * ==============================================================================
 * MODULE: Visit Statistics
 * DESCRIPTION:
 * The one setting of the visit counter: the GoatCounter code in
 * seo.config.json (statistics.goatcounter_code). While it is empty no page
 * carries the counter's script, the content policy allows no counter, and the
 * footer does not mention one.
 * ==============================================================================
 */

/**
 * The address a visit is counted at.
 * @param {Readonly<object>} config The validated configuration.
 * @returns {string|null} The address, or null while no code is set.
 */
export function statisticsEndpoint(config) {
	const code = config.statistics.goatcounter_code;
	return code === '' ? null : `https://${code}.goatcounter.com/count`;
}

/**
 * What the pages of one build need to count: the development site, built under
 * a base path, counts nothing.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string} base The build's base path.
 * @returns {{endpoint: string, origin: string}|null} The counter and the only origin it counts.
 */
export function pageCounter(config, base) {
	const endpoint = statisticsEndpoint(config);
	return endpoint === null || base !== '' ? null : { endpoint, origin: config.origin };
}
