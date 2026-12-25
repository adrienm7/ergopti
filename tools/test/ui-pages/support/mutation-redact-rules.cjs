// tools/test/ui-pages/support/mutation-redact-rules.cjs

/**
 * ==============================================================================
 * MODULE: Synthetic Redaction Rules
 * DESCRIPTION:
 * Rules with every list empty, so a test activates one redaction rule alone,
 * and the ASCII sweeps those tests run.
 * ==============================================================================
 */

'use strict';

const ASCII = Array.from({ length: 0x80 }, (_, code) => String.fromCharCode(code));
const ALNUM = ASCII.filter((ch) => /[A-Za-z0-9]/.test(ch));

/**
 * Rules where only the named keys are active.
 * @param {object} [changes] Keys to set.
 * @returns {object}
 */
function rules(changes = {}) {
	return {
		home_placeholder: '~',
		account_placeholder: '<user>',
		secret_placeholder: '<secret>',
		email_placeholder: '<email>',
		foreign_home_markers: [],
		shared_profile_names: [],
		path_name_max_words: 3,
		config_placeholder: '<config>',
		config_name_placeholder: '<name>',
		config_known_names: [],
		min_account_name_length: 3,
		token_prefixes: [],
		bearer_min_length: 8,
		secret_keys: [],
		secret_value_min_length: 6,
		...changes
	};
}

module.exports = { ALNUM, ASCII, rules };
