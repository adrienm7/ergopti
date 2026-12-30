// tools/codegen/actions/codegen-shortcut-sequences.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Grammar Generator
 * DESCRIPTION:
 * Projects the shortcut sequence grammar data file (the grammar of
 * the double-tap and chord-sequence triggers, ADR 013) with the key space of
 * `modifier_chords.json` and `slot_roles.json` to its four twins: the Lua
 * table of the macOS and Linux engine, the AutoHotkey table of the Windows
 * port, the script the shortcut pages load and the Java constants of Android.
 *
 * FEATURES & RATIONALE:
 * 1. One source: the separator, the kinds, the cancel key, the step limit,
 *    the closed setting values, the key space and the reserved chords are
 *    typed once; every engine reads its projection. The most taps a trigger
 *    counts is the tap dance's own maximum, read from its file.
 * 2. Fails on a reserved chord that is not a valid neutral slot, on a key id
 *    that carries the separator and on a repeated key id.
 * 3. Output is deterministic and carries no timestamp, so the drift gate holds.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const toml = require('smol-toml');
const { shared, SHARED_DIR, REPO_ROOT } = require('../../lib/paths.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const DRIVERS = ['windows', 'macos', 'linux'];

/** @param {string[]} parts @returns {object} The parsed JSON file. */
const readShared = (...parts) => JSON.parse(fs.readFileSync(shared(...parts), 'utf8'));

const grammar = readShared('shortcuts', 'data', 'shortcut_sequences.json');
const chords = readShared('shortcuts', 'data', 'actions', 'modifier_chords.json');
const roles = readShared('shortcuts', 'data', 'actions', 'slot_roles.json');
// The most taps any key counts: written once, for the tap dance and these triggers.
const SHARED_FILE = shared('tap_hold', 'data', 'shared_file.toml');
const maxTaps = toml.parse(fs.readFileSync(SHARED_FILE, 'utf8')).tap_dance?.max_tap_count;
if (!Number.isInteger(maxTaps) || maxTaps < 2)
	throw new Error('[tap_dance] max_tap_count must be a whole number of at least 2');
if (!/^[a-z]+\{n\}$/.test(grammar.kinds.taps))
	throw new Error('kinds.taps must be a lower-case word followed by {n}');

const separator = grammar.separator;
if (typeof separator !== 'string' || separator.length !== 1 || separator === '_')
	throw new Error('separator must be one character other than the slot underscore');

const keys = [];
const seen = new Set();
for (const id of [
	...chords.keys.map((key) => key.id),
	...DRIVERS.flatMap((driver) => (roles.extra_keys[driver] || []).map((key) => key.id))
]) {
	if (seen.has(id)) continue;
	if (id.includes(separator) || id.includes('_'))
		throw new Error(`key id "${id}" carries a separator`);
	seen.add(id);
	keys.push(id);
}
const order = roles.modifier_order;
for (const driver of DRIVERS) {
	for (const slot of grammar.os_reserved[driver] || []) {
		const tokens = slot.split('_');
		const key = tokens.pop();
		let last = -1;
		for (const role of tokens) {
			const rank = order.indexOf(role);
			if (rank <= last) throw new Error(`reserved ${driver} chord "${slot}" is misordered`);
			if (roles.roles[role][driver] === null)
				throw new Error(`reserved ${driver} chord "${slot}" uses ${role}, absent there`);
			last = rank;
		}
		if (tokens.length === 0 || !seen.has(key))
			throw new Error(`reserved ${driver} chord "${slot}" is not a neutral slot`);
	}
}
if (!Number.isInteger(grammar.max_steps) || grammar.max_steps < 2)
	throw new Error('max_steps must be a whole number of at least 2');
for (const key of grammar.release_keys)
	if (key.includes(separator) || seen.has(key))
		throw new Error(`release key "${key}" is not a physical modifier key`);
for (const key of Object.keys(grammar.key_signs))
	if (!seen.has(key)) throw new Error(`key_signs names "${key}", which is no step key`);
for (const name of ['text_max', 'apps_max'])
	if (!Number.isInteger(grammar.editor?.[name]) || grammar.editor[name] < 1)
		throw new Error(`editor.${name} must be a whole number of at least 1`);
if (!/^[a-z_]+$/.test(grammar.no_action)) throw new Error('no_action must name an action');
if (!/^[a-z_]+$/.test(grammar.no_modifier_reason))
	throw new Error('no_modifier_reason must be a reason code');

const model = {
	separator,
	// The head of each number of taps, from two: "double", then "tap3" and on.
	tap_kinds: Array.from({ length: maxTaps - 1 }, (_, index) =>
		index === 0 ? grammar.kinds.double : grammar.kinds.taps.replace('{n}', String(index + 2))
	),
	tap_kind_prefix: grammar.kinds.taps.replace('{n}', ''),
	max_taps: maxTaps,
	sequence_kind: grammar.kinds.sequence,
	release_kind: grammar.kinds.release,
	release_keys: grammar.release_keys,
	leader_token: grammar.leader_token,
	cancel_key: grammar.cancel_key,
	max_steps: grammar.max_steps,
	no_action: grammar.no_action,
	no_modifier_reason: grammar.no_modifier_reason,
	editor: grammar.editor,
	unknown_continuation: grammar.unknown_continuation,
	scope_modes: grammar.scope_modes,
	keys,
	key_signs: grammar.key_signs,
	// What each role's key is called on each driver; a role with no key is absent.
	role_keys: Object.fromEntries(
		DRIVERS.map((d) => [
			d,
			Object.fromEntries(
				roles.modifier_order
					.filter((role) => roles.roles[role][d] !== null)
					.map((role) => [role, roles.roles[role][d]])
			)
		])
	),
	os_reserved: Object.fromEntries(DRIVERS.map((d) => [d, grammar.os_reserved[d] || []]))
};

// The generator and its sources, named from where they are, never spelled.
const SELF = path.relative(REPO_ROOT, __filename).split(path.sep).join('/');
const below = (file) => path.relative(SHARED_DIR, file).split(path.sep).join('/');
const SOURCES = [
	'common/' + below(shared('shortcuts', 'data', 'shortcut_sequences.json')),
	path.basename(SHARED_FILE),
	'modifier_chords.json',
	'slot_roles.json'
].join(', ');
const LUA_OUT = repoPaths.abs(
	'shortcuts',
	'_generated',
	'common',
	'sequences',
	'sequences_data.lua'
);
/** The place the drivers load it from, a mount of the package. */
const LUA_MOUNT = shared('shortcuts', 'engine', 'sequences', 'sequences_data.lua');
const AHK_OUT = shared('..', 'windows', '_generated', 'shortcut_sequences.ahk');
const JS_OUT = shared('ui', '_generated', 'shortcut_sequences_data.js');
const JAVA_OUT = repoPaths.abs('shortcuts', '_generated', 'android', 'engine', 'SequenceData.java');

const q = (value) => JSON.stringify(value);
const luaList = (list) => `{ ${list.map(q).join(', ')} }`;
// prettier-ignore
const LUA_RESERVED = new Set(['and', 'break', 'do', 'else', 'elseif', 'end', 'false', 'for',
	'function', 'goto', 'if', 'in', 'local', 'nil', 'not', 'or', 'repeat', 'return', 'then',
	'true', 'until', 'while']);
/** A table key: bare when it is a Lua name, bracketed for a digit or a reserved word. */
const luaKey = (key) =>
	/^[A-Za-z_][A-Za-z0-9_]*$/.test(key) && !LUA_RESERVED.has(key) ? key : `[${q(key)}]`;
const lua = [
	`--- common/${below(LUA_MOUNT)}`,
	'',
	`--- Generated by ${SELF}; do not edit.`,
	`--- Source: ${SOURCES}.`,
	'return {',
	`\tseparator = ${q(model.separator)},`,
	`\ttap_kinds = ${luaList(model.tap_kinds)},`,
	`\ttap_kind_prefix = ${q(model.tap_kind_prefix)},`,
	`\tmax_taps = ${model.max_taps},`,
	`\tsequence_kind = ${q(model.sequence_kind)},`,
	`\trelease_kind = ${q(model.release_kind)},`,
	`\trelease_keys = ${luaList(model.release_keys)},`,
	`\tleader_token = ${q(model.leader_token)},`,
	`\tcancel_key = ${q(model.cancel_key)},`,
	`\tmax_steps = ${model.max_steps},`,
	`\tno_action = ${q(model.no_action)},`,
	`\tno_modifier_reason = ${q(model.no_modifier_reason)},`,
	`\teditor = { text_max = ${model.editor.text_max}, apps_max = ${model.editor.apps_max} },`,
	`\tunknown_continuation = ${luaList(model.unknown_continuation)},`,
	`\tscope_modes = ${luaList(model.scope_modes)},`,
	`\tkeys = ${luaList(model.keys)},`,
	`\tkey_signs = { ${Object.entries(model.key_signs)
		.map(([key, sign]) => `${luaKey(key)} = ${q(sign)}`)
		.join(', ')} },`,
	'\tos_reserved = {',
	...DRIVERS.map((d) => `\t\t${d} = ${luaList(model.os_reserved[d])},`),
	'\t},',
	'}',
	''
].join('\n');

const ahkString = (value) => '"' + String(value).replace(/`/g, '``').replace(/"/g, '`"') + '"';
const ahkArray = (list) => `[${list.map(ahkString).join(', ')}]`;
const ahk = [
	`\uFEFF; _generated/${path.basename(AHK_OUT)}`,
	'',
	`; Generated by ${SELF}; do not edit.`,
	`; Source: ${SOURCES}.`,
	'',
	'ShortcutSequencesData() {',
	'\tstatic Data := {',
	`\t\tSeparator: ${ahkString(model.separator)},`,
	`\t\tTapKinds: ${ahkArray(model.tap_kinds)},`,
	`\t\tTapKindPrefix: ${ahkString(model.tap_kind_prefix)},`,
	`\t\tMaxTaps: ${model.max_taps},`,
	`\t\tSequenceKind: ${ahkString(model.sequence_kind)},`,
	`\t\tReleaseKind: ${ahkString(model.release_kind)},`,
	`\t\tReleaseKeys: ${ahkArray(model.release_keys)},`,
	`\t\tLeaderToken: ${ahkString(model.leader_token)},`,
	`\t\tCancelKey: ${ahkString(model.cancel_key)},`,
	`\t\tMaxSteps: ${model.max_steps},`,
	`\t\tNoAction: ${ahkString(model.no_action)},`,
	`\t\tNoModifierReason: ${ahkString(model.no_modifier_reason)},`,
	`\t\tEditorTextMax: ${model.editor.text_max},`,
	`\t\tEditorAppsMax: ${model.editor.apps_max},`,
	`\t\tUnknownContinuation: ${ahkArray(model.unknown_continuation)},`,
	`\t\tScopeModes: ${ahkArray(model.scope_modes)},`,
	`\t\tKeys: ${ahkArray(model.keys)},`,
	`\t\tKeySigns: Map(${Object.entries(model.key_signs).flat().map(ahkString).join(', ')}),`,
	`\t\tOsReserved: Map(${DRIVERS.map((d) => `${ahkString(d)}, ${ahkArray(model.os_reserved[d])}`).join(', ')})`,
	'\t}',
	'\treturn Data',
	'}',
	''
].join('\n');

const js = [
	`// common/${below(JS_OUT)}`,
	'',
	`// Generated by ${SELF}; do not edit.`,
	`// Source: ${SOURCES}.`,
	`window.SHORTCUT_SEQUENCES_DATA = Object.freeze(${JSON.stringify(model)});`,
	''
].join('\n');

const javaText = (name, value) => `\tpublic static final String ${name} = ${q(value)};`;
const javaList = (name, list) =>
	`\tpublic static final List<String> ${name} = Arrays.asList(\n${list.map((item) => `\t\t${q(item)}`).join(',\n')}\n\t);`;
const java = [
	`// ${path.basename(JAVA_OUT)}`,
	'package ergopti.shortcuts;',
	'',
	'import java.util.Arrays;',
	'import java.util.List;',
	'',
	'/**',
	` * GENERATED by ${path.basename(__filename)}. Do not edit: change its sources, then run npm run gen.`,
	` * Source: ${SOURCES}.`,
	' */',
	'public final class SequenceData {',
	javaText('SEPARATOR', model.separator),
	'\t/** The head of each number of taps, from two. */',
	javaList('TAPS', model.tap_kinds),
	javaText('TAPS_PREFIX', model.tap_kind_prefix),
	`\tpublic static final int MOST_TAPS = ${model.max_taps};`,
	javaText('SEQUENCE', model.sequence_kind),
	javaText('RELEASE', model.release_kind),
	javaList('RELEASED', model.release_keys),
	javaText('LEADER', model.leader_token),
	javaText('CANCEL', model.cancel_key),
	`\tpublic static final int MOST_STEPS = ${model.max_steps};`,
	javaList('SCOPES', model.scope_modes),
	'\t/** The modifiers by what they do, in the order a step names them. */',
	javaList('ROLES', order),
	javaList('KEYS', model.keys),
	'',
	'\tprivate SequenceData() {}',
	'}',
	''
].join('\n');

/** @param {string} file @param {string} text */
const write = (file, text) => {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, text, 'utf8');
};
write(LUA_OUT, lua);
write(AHK_OUT, ahk);
write(JS_OUT, js);
write(JAVA_OUT, java);
