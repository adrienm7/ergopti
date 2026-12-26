// tools/codegen/hotstrings/codegen-insertion-policy.cjs

/**
 * ==============================================================================
 * MODULE: Insertion Policy Data Generator
 * DESCRIPTION:
 * Projects _shared/hotstrings/data/insertion_policy.json, the one list of the
 * applications that cut typed text or send a message on Enter, into native data
 * for both runtime languages. The policy is read while a key is held back, so no
 * driver may open a file there.
 * ==============================================================================
 */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const GENERATOR = repoPaths.rel('tools.codegen', 'hotstrings', path.basename(__filename));
const SOURCE = repoPaths.rel('hotstrings.catalog', 'common', 'insertion_policy.json');
const LUA_OUTPUT = repoPaths.rel(
	'hotstrings',
	'_generated',
	'engine',
	'matcher',
	'insertion_policy_data.lua'
);
const AHK_OUTPUT = repoPaths.rel('ergoptia.windows', '_generated', 'insertion_policy_data.ahk');

const PLATFORMS = ['windows', 'macos', 'linux'];
const LINE_BREAKS = ['paste', 'soft', 'enter'];
const TYPED_BREAKS = ['enter', 'shift_enter', 'alt_enter', 'ctrl_enter'];
// The fields a host may set; `evidence` stays in the source for its readers.
const RULE_FIELDS = ['paste_above', 'line_breaks', 'typed_break', 'paced'];

/** What each rule field accepts, one value or one per platform. */
const FIELD_ACCEPTS = {
	line_breaks: (value) => LINE_BREAKS.includes(value),
	paced: (value) => typeof value === 'boolean',
	typed_break: (value) =>
		PLATFORMS.every((name) =>
			TYPED_BREAKS.includes(typeof value === 'string' ? value : value[name])
		),
	paste_above: (value) =>
		PLATFORMS.every(
			(name) => value[name] === 'never' || (Number.isInteger(value[name]) && value[name] >= 0)
		)
};

/** Fails on a rule field a driver would refuse at run time. */
function validateRule(id, rule, complete) {
	for (const name of RULE_FIELDS) {
		if (!Object.hasOwn(rule, name)) {
			if (complete) throw new TypeError(`${id} lacks ${name}.`);
		} else if (!FIELD_ACCEPTS[name](rule[name]))
			throw new TypeError(`${id}: invalid ${name} ${JSON.stringify(rule[name])}.`);
	}
}

/** Checks the source and returns the part the drivers read. */
function select(data) {
	for (const name of ['key_delay_ms', 'pre_paste_ms'])
		if (!Number.isInteger(data[name]) || data[name] < 1)
			throw new TypeError(`${name} must be a positive whole number of milliseconds.`);
	validateRule('default', data.default, true);
	const ids = new Set();
	const seen = new Set();
	const hosts = data.hosts.map((host) => {
		if (!/^[a-z][a-z0-9_]*$/.test(host.id) || ids.has(host.id))
			throw new TypeError(`missing or duplicate host id ${host.id}.`);
		ids.add(host.id);
		validateRule(host.id, host, false);
		if (!Array.isArray(host.evidence) || host.evidence.length === 0)
			throw new TypeError(`${host.id} names no evidence.`);
		const picked = { id: host.id };
		for (const platform of PLATFORMS) {
			if (!Array.isArray(host[platform])) throw new TypeError(`${host.id} lacks ${platform}.`);
			picked[platform] = host[platform].map((identity) => {
				if (typeof identity !== 'string' || !/^[\x20-\x7e]+$/.test(identity))
					throw new TypeError(`${host.id}: invalid ${platform} identity.`);
				const key = `${platform}:${identity.toLowerCase()}`;
				if (seen.has(key)) throw new TypeError(`${identity} is declared twice on ${platform}.`);
				seen.add(key);
				return identity.toLowerCase();
			});
		}
		for (const name of RULE_FIELDS) if (name in host) picked[name] = host[name];
		return picked;
	});
	const rule = Object.fromEntries(RULE_FIELDS.map((name) => [name, data.default[name]]));
	return {
		key_delay_ms: data.key_delay_ms,
		pre_paste_ms: data.pre_paste_ms,
		default: rule,
		hosts
	};
}

/** Writes a value as Lua source; the identities are printable ASCII. */
function lua(value, depth = 0) {
	const inner = '\t'.repeat(depth + 1);
	const outer = '\t'.repeat(depth);
	if (Array.isArray(value)) {
		if (value.every((item) => typeof item !== 'object'))
			return value.length === 0 ? '{}' : `{ ${value.map((item) => lua(item)).join(', ')} }`;
		return `{\n${value.map((item) => `${inner}${lua(item, depth + 1)},`).join('\n')}\n${outer}}`;
	}
	if (value && typeof value === 'object')
		return `{\n${Object.entries(value)
			.map(([key, item]) => `${inner}${key} = ${lua(item, depth + 1)},`)
			.join('\n')}\n${outer}}`;
	return JSON.stringify(value);
}

/** Writes a value as an AutoHotkey v2 expression. */
function ahk(value, depth = 1) {
	const inner = '\t'.repeat(depth + 1);
	const outer = '\t'.repeat(depth);
	if (Array.isArray(value)) {
		if (value.every((item) => typeof item !== 'object'))
			return `[${value.map((item) => ahk(item)).join(', ')}]`;
		return `[\n${value.map((item) => `${inner}${ahk(item, depth + 1)}`).join(',\n')}\n${outer}]`;
	}
	if (value && typeof value === 'object')
		return `Map(\n${Object.entries(value)
			.map(([key, item]) => `${inner}"${key}", ${ahk(item, depth + 1)}`)
			.join(',\n')}\n${outer})`;
	if (typeof value === 'string') return `"${value.replaceAll('`', '``').replaceAll('"', '`"')}"`;
	return String(value);
}

/** The windows document: an AutoHotkey driver never reads another OS's names. */
function windowsOnly(data) {
	const platformRule = (rule) => {
		const own = { ...rule };
		for (const name of ['paste_above', 'typed_break'])
			if (own[name] && typeof own[name] === 'object') own[name] = own[name].windows;
		return own;
	};
	return {
		...data,
		default: platformRule(data.default),
		hosts: data.hosts
			.filter((host) => host.windows.length > 0)
			.map(({ macos: _macos, linux: _linux, ...host }) => platformRule(host))
	};
}

/** Renders both native modules. */
function render(source) {
	const data = select(source);
	return {
		lua: `--- _shared/hotstrings/engine/matcher/insertion_policy_data.lua

--- Generated by ${GENERATOR}; do not edit.
--- Source: _shared/hotstrings/data/insertion_policy.json.
return ${lua(data)}
`,
		ahk: `; _generated/insertion_policy_data.ahk

; Generated by ${GENERATOR}; do not edit.
; Source: _shared/hotstrings/data/insertion_policy.json.

/** The shipped insertion policy: thresholds, default rule and Windows hosts. */
InsertionPolicyShippedData() {
	return ${ahk(windowsOnly(data))}
}
`
	};
}

/** Writes one generated file, creating its folder. */
function writeOutput(root, file, content) {
	const target = path.join(root, file);
	fs.mkdirSync(path.dirname(target), { recursive: true });
	fs.writeFileSync(target, content, 'utf8');
}

/** Regenerates both outputs. */
function main(root = ROOT) {
	const outputs = render(JSON.parse(fs.readFileSync(path.join(root, SOURCE), 'utf8')));
	writeOutput(root, LUA_OUTPUT, outputs.lua);
	writeOutput(root, AHK_OUTPUT, `\ufeff${outputs.ahk}`);
}

module.exports = { render, select, main, SOURCE, LUA_OUTPUT, AHK_OUTPUT };
if (require.main === module) main();
