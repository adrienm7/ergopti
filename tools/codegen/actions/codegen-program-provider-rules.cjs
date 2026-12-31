// tools/codegen/actions/codegen-program-provider-rules.cjs

/**
 * ==============================================================================
 * MODULE: Program Provider Rules Codegen
 * DESCRIPTION:
 * Projects program_provider_rules.json (actions catalog) onto the two readers of
 * the provider catalogue: program_providers.lua (macOS and Linux) and
 * program_providers.ahk (Windows). It holds the characters of each text of the
 * catalogue, how much a discovery counts and admits and the ports it needs. The
 * size of the catalogue file itself is in the timing registry ([limits]).
 *
 * WHY THIS EXISTS:
 * Each reader typed its own patterns, and they had drifted: the `$` of
 * AutoHotkey also accepts a text followed by a line break, which Lua refuses.
 * One rule gives each language the anchors it needs.
 *
 * USAGE:  npm run codegen:program-provider-rules
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { luaLiteral } = require('../../lib/lua-literal.cjs');

const SOURCE = repoPaths.abs('actions.catalog', 'common', 'program_provider_rules.json');
const LUA_OUTPUT = repoPaths.abs(
	'apps.package',
	'_generated',
	'engine',
	'program_provider_rules_data.lua'
);
const AHK_OUTPUT = repoPaths.abs('ergoptia.windows', '_generated', 'program_provider_rules.ahk');
const RUN_HINT = 'npm run codegen:program-provider-rules';
const VERSION = 1;
const TEXTS = ['command', 'extension', 'provider_id'];
const COUNTS = [
	'arguments_bytes',
	'choices',
	'folder_entries',
	'name_bytes',
	'path_bytes',
	'path_folders'
];
/** Characters both languages read alike inside brackets: ranges, then plain ones, a dash last. */
const CHARACTERS = /^(?:a-z|A-Z|0-9)*[\w.]*-?$/;
const PORT = /^[a-z]+$/;

/**
 * The rules, checked.
 * @param {{version: number, texts: object, counts: object, ports: string[]}} rules Decoded source.
 * @returns {{texts: Record<string, string>, counts: Record<string, number>, ports: string[]}}
 *   Each text's pattern without its anchors, the counts and the ports.
 * @throws {Error} On a rule the two languages would not read alike.
 */
function rulesOf({ version, texts, counts, ports }) {
	const name = path.basename(SOURCE);
	if (version !== VERSION) throw new Error(`${name}: version must be ${VERSION}`);
	for (const [member, table, expected] of [
		['texts', texts, TEXTS],
		['counts', counts, COUNTS]
	])
		if (
			Object.keys(table ?? {})
				.sort()
				.join() !== expected.join()
		)
			throw new Error(`${name}: ${member} must hold exactly ${expected.join(', ')}`);
	for (const [key, count] of Object.entries(counts))
		if (!Number.isSafeInteger(count) || count < 1)
			throw new Error(`${name}: ${key} must be a positive whole number`);
	for (const [text, { first, rest }] of Object.entries(texts))
		if (![first, rest].every((set) => set && CHARACTERS.test(set)))
			throw new Error(`${name}: ${text} needs « first » and « rest », each a set of characters`);
	if (!Array.isArray(ports) || !ports.length || !ports.every((port) => PORT.test(port)))
		throw new Error(`${name}: ports must be a list of names`);
	return {
		texts: Object.fromEntries(
			Object.entries(texts).map(([text, { first, rest }]) => [text, `[${first}][${rest}]*`])
		),
		counts,
		ports
	};
}

/**
 * Renders both generated files without writing them.
 * @param {object} source Decoded program_provider_rules.json.
 * @returns {{path: string, content: string}[]}
 */
function renderOutputs(source) {
	const { texts, counts, ports } = rulesOf(source);
	const origin = `actions/catalog/common/${path.basename(SOURCE)}`;
	const anchored = Object.fromEntries(
		Object.entries(texts).map(([text, pattern]) => [text, `^${pattern}$`])
	);
	const lua = `--- common/apps/engine/program_provider_rules_data.lua
--- AUTO-GENERATED from ${origin}.
--- DO NOT EDIT BY HAND — run \`${RUN_HINT}\` to refresh.

return ${luaLiteral({ texts: anchored, counts, ports })}
`;
	const rows = Object.entries(texts).map(([text, pattern]) => `"${text}", "^${pattern}\\z"`);
	const counted = Object.entries(counts).map(([key, count]) => `"${key}", ${count}`);
	const ahk = `\uFEFF; _generated/program_provider_rules.ahk
; AUTO-GENERATED from ${origin}.
; DO NOT EDIT BY HAND — run \`${RUN_HINT}\` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Program Provider Rules (Windows)
; DESCRIPTION:
; What a text of the provider catalogue may hold, how much a discovery counts and
; the ports it needs (program_providers.ahk). Functions, so include order cannot matter.
; ==============================================================================

; @returns {Map} The expression of each text of the catalogue.
ProgramProviderTextRules() {
	static Rules := Map(${rows.join(', ')})
	return Rules
}

; @returns {Map} The largest number of each thing a discovery counts, and of bytes it admits.
ProgramProviderCounts() {
	static Counts := Map(${counted.join(', ')})
	return Counts
}

; @returns {Array} The names of the ports every system gives a session.
ProgramProviderPorts() {
	static Ports := [${ports.map((port) => `"${port}"`).join(', ')}]
	return Ports
}
`;
	return [
		{ path: LUA_OUTPUT, content: lua },
		{ path: AHK_OUTPUT, content: ahk }
	];
}

// An unreadable or refused source throws: the build stops on its message.
if (require.main === module)
	for (const { path: file, content } of renderOutputs(JSON.parse(fs.readFileSync(SOURCE, 'utf8'))))
		fs.writeFileSync(file, content, 'utf8');

module.exports = Object.freeze({ renderOutputs });
