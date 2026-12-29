// tools/codegen/app/codegen-sent-secret-limits.cjs

/**
 * ==============================================================================
 * MODULE: Sent Secrets Masking Limits Codegen
 * DESCRIPTION:
 * Projects the sent_secrets limits and the secret_placeholder of
 * _shared/diagnostics/data/redaction.json onto the two masks of a secret a
 * service repeats: _shared/diagnostics/engine/reports/sent_secrets.lua (macOS and
 * Linux) and Redact_MaskSent of windows/diagnostics/engine/reports/redact.ahk.
 *
 * WHY THIS EXISTS:
 * The masks run on every refusal a provider answers. Were the limits read from the
 * JSON file then, an unreadable file would leave a key unmasked; a committed table
 * cannot fail to load.
 *
 * USAGE:  npm run codegen:sent-secret-limits
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { luaLiteral } = require('../../lib/lua-literal.cjs');

const SOURCE = repoPaths.abs('ergoptia.shared', 'diagnostics', 'data', 'redaction.json');
const LUA_OUTPUT = repoPaths.abs(
	'ergoptia.shared',
	'diagnostics',
	'engine',
	'reports',
	'sent_secret_limits.lua'
);
const AHK_OUTPUT = repoPaths.abs('ergoptia.windows', '_generated', 'sent_secret_limits.ahk');
const KEYS = ['long_piece', 'max_text', 'min_piece', 'min_whole'];
const RUN_HINT = 'npm run codegen:sent-secret-limits';

/**
 * The limits of the redaction rules, checked.
 * @param {{sent_secrets?: object, secret_placeholder?: string}} rules Decoded redaction.json.
 * @returns {object} The four limits and the placeholder.
 * @throws {Error} On a limit that would switch the masking off or blank ordinary words.
 */
function limitsOf(rules) {
	const raw = rules.sent_secrets;
	if (
		Object.keys(raw || {})
			.sort()
			.join() !== KEYS.join()
	)
		throw new Error(`redaction.json: sent_secrets must hold exactly ${KEYS.join(', ')}`);
	for (const key of KEYS)
		if (!Number.isSafeInteger(raw[key]) || raw[key] < 1)
			throw new Error(`redaction.json: sent_secrets.${key} must be a positive whole number`);
	if (
		!(
			raw.min_whole < raw.min_piece &&
			raw.min_piece < raw.long_piece &&
			raw.long_piece < raw.max_text
		)
	)
		throw new Error(
			'redaction.json: sent_secrets needs min_whole < min_piece < long_piece < max_text'
		);
	const placeholder = rules.secret_placeholder;
	if (typeof placeholder !== 'string' || !/^[\x20\x21\x23-\x5f\x61-\x7e]+$/.test(placeholder))
		throw new Error('redaction.json: secret_placeholder must be plain text without quotes');
	return { ...Object.fromEntries(KEYS.map((key) => [key, raw[key]])), placeholder };
}

/**
 * Renders both generated files without writing them.
 * @param {object} rules Decoded redaction.json.
 * @returns {{path: string, content: string}[]}
 */
function renderOutputs(rules) {
	const limits = limitsOf(rules);
	const lua = `--- _shared/diagnostics/engine/reports/sent_secret_limits.lua
--- AUTO-GENERATED from _shared/diagnostics/data/redaction.json (sent_secrets, secret_placeholder).
--- DO NOT EDIT BY HAND — run \`${RUN_HINT}\` to refresh.

return ${luaLiteral(limits)}
`;
	const rows = Object.entries(limits)
		.map(([key, value]) => `"${key}", ${typeof value === 'number' ? value : `"${value}"`}`)
		.join(', ');
	const ahk = `\uFEFF; _generated/sent_secret_limits.ahk
; AUTO-GENERATED from _shared/diagnostics/data/redaction.json (sent_secrets, secret_placeholder).
; DO NOT EDIT BY HAND — run \`${RUN_HINT}\` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Sent Secrets Masking Limits (Windows)
; DESCRIPTION:
; What Redact_MaskSent (diagnostics/engine/reports/redact.ahk) masks of a secret a
; service repeats, and by what. A function, so include order cannot matter.
; ==============================================================================

; @returns {Map} long_piece, max_text, min_piece, min_whole and placeholder.
SentSecretLimits() {
	static Limits := Map(${rows})
	return Limits
}
`;
	return [
		{ path: LUA_OUTPUT, content: lua },
		{ path: AHK_OUTPUT, content: ahk }
	];
}

if (require.main === module) {
	try {
		for (const output of renderOutputs(JSON.parse(fs.readFileSync(SOURCE, 'utf8')))) {
			fs.writeFileSync(output.path, output.content, 'utf8');
			console.log(`[OK] ${path.basename(output.path)}`);
		}
	} catch (error) {
		console.error(`[ERROR] ${error.message}`);
		process.exit(1);
	}
}

module.exports = Object.freeze({ renderOutputs });
