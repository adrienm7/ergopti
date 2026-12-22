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
 * The counter's script element, for the end of a page's body.
 * @param {Readonly<object>} config The validated configuration.
 * @param {string} source The address of js/statistics.js.
 * @returns {string} The element, or nothing while no code is set.
 */
export function statisticsScript(config, source) {
	const endpoint = statisticsEndpoint(config);
	return endpoint === null
		? ''
		: `<script type="module" src="${source}" data-endpoint="${endpoint}"></script>`;
}
