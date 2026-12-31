// tools/build/generators/metrics-generators.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Generators
 * DESCRIPTION:
 * The generators that project the shared metrics tables to the drivers and the
 * pages, in the order gen-all.cjs runs them. generators.cjs lists them among
 * the others and describes the format.
 * ==============================================================================
 */

'use strict';

/** @type {{script: string, outputs: string[]}[]} */
const METRICS_GENERATORS = [
	{
		script: 'codegen/metrics/codegen-finger-map.cjs',
		outputs: ['{ergoptia.windows}/_generated/finger_map.ahk']
	},
	{
		script: 'codegen/metrics/codegen-ledger-rows.cjs',
		outputs: [
			'{metrics}/_generated/journal/row_format_data.lua',
			'{ergoptia.windows}/_generated/ledger_rows.ahk'
		]
	},
	{
		script: 'codegen/metrics/codegen-metrics-vault.cjs',
		outputs: [
			'{metrics}/_generated/privacy/vault_data.lua',
			'{ergoptia.windows}/_generated/metrics_vault.ahk'
		]
	},
	{
		script: 'codegen/metrics/codegen-wpm-canon.cjs',
		outputs: ['{ergoptia.windows}/_generated/wpm_canon.ahk']
	},
	{
		script: 'codegen/metrics/codegen-keystats-tokens.cjs',
		outputs: [
			'{metrics}/_generated/privacy/tokens_data.lua',
			'{ergoptia.windows}/_generated/keystats_tokens.ahk',
			'{metrics}/_generated/web/metrics_typing/keystats_tokens.js'
		]
	},
	{
		script: 'codegen/metrics/codegen-log-export.cjs',
		outputs: [
			'{ergoptia.shared}/core/logger/_generated/log_export_data.lua',
			'{ergoptia.windows}/_generated/log_export_data.ahk'
		]
	}
];

module.exports = { METRICS_GENERATORS };
