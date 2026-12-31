// tools/codegen/menu/codegen-window-titles.cjs

/**
 * Emits native title composers from the shared UI policy. An empty prefix
 * removes branding on every host without changing callers or translations.
 */
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { fillCatalogue } = require('../../lib/product/products.cjs');
const ROOT = path.resolve(__dirname, '../../..');
const SOURCE = repoPaths.rel('lab.ui', 'apps.manifest.json');
const LUA_OUTPUT = repoPaths.expand('{ergoptia.shared}/core/ui/_generated/window_titles.lua');
const AHK_OUTPUT = repoPaths.expand('{ergoptia.windows}/_generated/window_titles.ahk');
const SWIFT_OUTPUT = repoPaths.expand(
	'{ergoptia.macos}/launcher/Sources/ErgoptiPlus/_generated/WindowTitles.generated.swift'
);

/** Validate both fields, including intentionally empty strings. */
function validate(policy) {
	if (!policy || typeof policy.prefix !== 'string' || typeof policy.separator !== 'string')
		throw new TypeError('apps.manifest.json window_title requires string prefix and separator.');
	for (const value of [policy.prefix, policy.separator])
		if (/[\x00-\x1F\x7F\u2028\u2029]/.test(value) || !value.isWellFormed())
			throw new TypeError(
				'Window title policy must fit on one line using valid Unicode without control characters.'
			);
	// A product name is a whole window title, shown without the prefix
	// (« Ergopti Studio », maintainer 2026-11-14).
	const names = Object.hasOwn(policy, 'product_names') ? policy.product_names : [];
	if (
		!Array.isArray(names) ||
		!names.every(
			(name) =>
				typeof name === 'string' &&
				name !== '' &&
				name.trim() === name &&
				name.isWellFormed() &&
				!/[\x00-\x1F\x7F\u2028\u2029"`;\\]/.test(name)
		) ||
		new Set(names).size !== names.length
	)
		throw new TypeError(
			'apps.manifest.json window_title.product_names must list distinct plain one-line names.'
		);
	return { ...policy, product_names: names };
}

/** Quote one AHK expression without turning policy data into executable code. */
function ahkString(value) {
	return '"' + value.replaceAll('`', '``').replaceAll('"', '`"').replaceAll(';', '`;') + '"';
}

/** Validate explicit app contexts without substituting a generic title. */
function validatePresentations(presentations) {
	if (!presentations || typeof presentations !== 'object' || Array.isArray(presentations))
		throw new TypeError('Window presentations require an app-keyed object.');
	for (const [app, variants] of Object.entries(presentations)) {
		if (
			!/^[a-z][a-z0-9_]*$/.test(app) ||
			!variants ||
			typeof variants !== 'object' ||
			Array.isArray(variants)
		)
			throw new TypeError('Window presentations require canonical app contexts.');
		for (const [id, entry] of Object.entries(variants)) {
			if (
				/^[a-z][a-z0-9_]*$/.test(id) &&
				entry &&
				typeof entry === 'object' &&
				!Array.isArray(entry) &&
				entry.kind === 'contextual_title'
			) {
				if (
					Object.keys(entry).sort().join(',') !== 'kind,platforms,title_key' ||
					typeof entry.title_key !== 'string' ||
					!/^[a-z][a-z0-9_.]*$/.test(entry.title_key) ||
					!Array.isArray(entry.platforms) ||
					entry.platforms.length === 0 ||
					Object.keys(entry.platforms).length !== entry.platforms.length ||
					Object.keys(entry.platforms).some((key, index) => key !== String(index)) ||
					new Set(entry.platforms).size !== entry.platforms.length ||
					!entry.platforms.every((platform) => ['ahk', 'hs', 'linux'].includes(platform))
				)
					throw new TypeError('Contextual-title context fields and platforms must be explicit.');
				continue;
			}
			if (
				/^[a-z][a-z0-9_]*$/.test(id) &&
				entry &&
				typeof entry === 'object' &&
				!Array.isArray(entry) &&
				entry.kind === 'window_title'
			) {
				if (
					Object.keys(entry).sort().join(',') !== 'kind,platforms,title_key' ||
					typeof entry.title_key !== 'string' ||
					!/^[a-z][a-z0-9_.]*$/.test(entry.title_key) ||
					!Array.isArray(entry.platforms) ||
					entry.platforms.length === 0 ||
					Object.keys(entry.platforms).length !== entry.platforms.length ||
					Object.keys(entry.platforms).some((key, index) => key !== String(index)) ||
					new Set(entry.platforms).size !== entry.platforms.length ||
					!entry.platforms.every((platform) => ['ahk', 'hs', 'linux'].includes(platform))
				)
					throw new TypeError('Window-title context fields and platforms must be explicit.');
				continue;
			}
			if (
				!/^[a-z][a-z0-9_]*$/.test(id) ||
				!entry ||
				typeof entry !== 'object' ||
				Array.isArray(entry) ||
				Object.keys(entry).sort().join(',') !== 'label_key,platforms,title_key' ||
				!['title_key', 'label_key'].every(
					(key) => typeof entry[key] === 'string' && /^[a-z][a-z0-9_.]*$/.test(entry[key])
				) ||
				!Array.isArray(entry.platforms) ||
				entry.platforms.length === 0 ||
				Object.keys(entry.platforms).length !== entry.platforms.length ||
				Object.keys(entry.platforms).some((key, index) => key !== String(index)) ||
				new Set(entry.platforms).size !== entry.platforms.length ||
				!entry.platforms.every((platform) => ['ahk', 'hs', 'linux'].includes(platform))
			)
				throw new TypeError('Window presentation fields and platforms must be explicit.');
		}
	}
	return presentations;
}

/** Validate native notification/dialog declarations without webview app metadata. */
function validateNativePresentations(presentations) {
	if (!presentations || typeof presentations !== 'object' || Array.isArray(presentations))
		throw new TypeError('Native presentations require an explicitly keyed object.');
	for (const [id, entry] of Object.entries(presentations)) {
		if (
			!/^[a-z][a-z0-9_]*$/.test(id) ||
			!entry ||
			typeof entry !== 'object' ||
			Array.isArray(entry) ||
			Object.keys(entry).sort().join(',') !== 'kind,platforms,title_key' ||
			!['notification', 'dialog'].includes(entry.kind) ||
			typeof entry.title_key !== 'string' ||
			!/^[a-z][a-z0-9_.]*$/.test(entry.title_key) ||
			!Array.isArray(entry.platforms) ||
			entry.platforms.length === 0 ||
			Object.keys(entry.platforms).length !== entry.platforms.length ||
			Object.keys(entry.platforms).some((key, index) => key !== String(index)) ||
			new Set(entry.platforms).size !== entry.platforms.length ||
			!entry.platforms.every((platform) => ['ahk', 'hs', 'linux'].includes(platform))
		)
			throw new TypeError('Native presentations require explicit kind, title key and platforms.');
	}
	return presentations;
}

/** Project only declared contexts from the same canonical app registry. */
function projectPresentations(apps) {
	const result = Object.create(null);
	for (const [app, entry] of Object.entries(apps))
		if (Object.hasOwn(entry, 'presentations')) result[app] = entry.presentations;
	return validatePresentations(result);
}

/** Build equivalent native host composers from one validated policy. */
function render(policy, titleKeys = {}, presentations = {}, nativePresentations = {}) {
	validateNativePresentations(nativePresentations);
	validatePresentations(presentations);
	policy = validate(policy);
	for (const [app, key] of Object.entries(titleKeys)) {
		if (
			!/^[a-z][a-z0-9_]*$/.test(app) ||
			typeof key !== 'string' ||
			!/^[a-z][a-z0-9_.]*$/.test(key)
		)
			throw new TypeError(
				'Window title translation entries require canonical app IDs and locale keys.'
			);
	}
	const appConstants = Object.keys(titleKeys)
		.sort()
		.map((app) => [app.toUpperCase(), app]);
	const lua = `--- common/core/ui/_generated/window_titles.lua

--- Generated by ${repoPaths.expand('{tools.codegen}')}/menu/codegen-window-titles.cjs; do not edit.
--- Source: common/ui/apps.manifest.json window_title.
local M = {}
local PREFIX = ${JSON.stringify(policy.prefix)}
local SEPARATOR = ${JSON.stringify(policy.separator)}
-- Whole window titles the composer shows without the prefix.
local PRODUCT_NAMES = { ${policy.product_names.map((name) => `[${JSON.stringify(name)}] = true, `).join('')}}
local TITLE_KEYS = {
${Object.entries(titleKeys)
	.sort(([a], [b]) => a.localeCompare(b))
	.map(([app, key]) => `\t[${JSON.stringify(app)}] = ${JSON.stringify(key)},`)
	.join('\n')}
}
local PRESENTATIONS = {
${Object.entries(presentations)
	.sort(([a], [b]) => a.localeCompare(b))
	.map(
		([app, variants]) =>
			`\t[${JSON.stringify(app)}] = {\n${Object.entries(variants)
				.sort(([a], [b]) => a.localeCompare(b))
				.map(([id, entry]) =>
					entry.kind === 'contextual_title'
						? `\t\t[${JSON.stringify(id)}] = { kind = "contextual_title", title_key = ${JSON.stringify(entry.title_key)}, platforms = {${entry.platforms.map((platform) => JSON.stringify(platform)).join(', ')}} },`
						: entry.kind === 'window_title'
							? `\t\t[${JSON.stringify(id)}] = { kind = "window_title", title_key = ${JSON.stringify(entry.title_key)}, platforms = {${entry.platforms.map((platform) => JSON.stringify(platform)).join(', ')}} },`
							: `\t\t[${JSON.stringify(id)}] = { title_key = ${JSON.stringify(entry.title_key)}, label_key = ${JSON.stringify(entry.label_key)}, platforms = {${entry.platforms.map((platform) => JSON.stringify(platform)).join(', ')}} },`
				)
				.join('\n')}\n\t},`
	)
	.join('\n')}
}

local NATIVE_PRESENTATIONS = {
${Object.entries(nativePresentations)
	.sort(([a], [b]) => a.localeCompare(b))
	.map(
		([id, entry]) =>
			`\t[${JSON.stringify(id)}] = { kind = ${JSON.stringify(entry.kind)}, title_key = ${JSON.stringify(entry.title_key)}, platforms = {${entry.platforms.map((platform) => JSON.stringify(platform)).join(', ')}} },`
	)
	.join('\n')}
}

--- The id of every UI app (its folder under common/ui), by constant name.
--- An unknown name raises instead of reading as nil.
M.APP = setmetatable({
${appConstants.map(([name, app]) => `\t${name} = ${JSON.stringify(app)},`).join('\n')}
}, {
	__index = function(_, name) error("window_titles: no UI app " .. tostring(name), 2) end,
	__newindex = function() error("window_titles: the UI app ids are read-only", 2) end,
})

--- Compose a native caption from an already-translated, brandless label.
--- @param label string|nil
--- @return string
function M.compose(label)
\tif type(label) ~= "string" or label == "" then return PREFIX end
\tif PRODUCT_NAMES[label] then return label end
\tif PREFIX == "" then return label end
\treturn PREFIX .. SEPARATOR .. label
end

--- Returns the shared, brandless translation key for a supported UI app.
--- @param app_id string
--- @return string|nil
function M.key_for_app(app_id)
	return TITLE_KEYS[app_id]
end

--- Returns a bounded projection from the private compiled declaration.
--- @param app_id string Existing UI app identity.
--- @param presentation_id string Explicit contextual identity.
--- @param platform string Native platform id.
--- @return table|nil
function M.presentation_for_app(app_id, presentation_id, platform)
	if type(app_id) ~= "string" or type(presentation_id) ~= "string" or type(platform) ~= "string" then return nil end
	local app = rawget(PRESENTATIONS, app_id)
	if type(app) ~= "table" or getmetatable(app) ~= nil then return nil end
	local entry = rawget(app, presentation_id)
	if type(entry) ~= "table" or getmetatable(entry) ~= nil then return nil end
	local platforms = rawget(entry, "platforms")
	if type(platforms) ~= "table" or getmetatable(platforms) ~= nil then return nil end
	for _, native in ipairs(platforms) do
		if native == platform then
			local declared_platforms = {}
			for index, value in ipairs(platforms) do declared_platforms[index] = value end
			if rawget(entry, "kind") == "contextual_title" then
		return { kind = "contextual_title", title_key = rawget(entry, "title_key"), platforms = declared_platforms }
	end
	if rawget(entry, "kind") == "window_title" then
				return { kind = "window_title", title_key = rawget(entry, "title_key"), platforms = declared_platforms }
			end
			return { title_key = rawget(entry, "title_key"), label_key = rawget(entry, "label_key"), platforms = declared_platforms }
		end
	end
	return nil
end

--- Projects a declared native notification/dialog title without app geometry.
--- @param presentation_id string Exact native presentation identity.
--- @param kind string Notification or dialog identity.
--- @param platform string Native platform identity.
--- @return table|nil Fresh source projection without branding or a page label.
function M.native_presentation(presentation_id, kind, platform)
	if type(presentation_id) ~= "string" or type(kind) ~= "string" or type(platform) ~= "string" then return nil end
	local entry = rawget(NATIVE_PRESENTATIONS, presentation_id)
	if type(entry) ~= "table" or getmetatable(entry) ~= nil or rawget(entry, "kind") ~= kind then return nil end
	local platforms = rawget(entry, "platforms")
	if type(platforms) ~= "table" or getmetatable(platforms) ~= nil then return nil end
	for _, native in ipairs(platforms) do
		if native == platform then
			local declared_platforms = {}
			for index, value in ipairs(platforms) do declared_platforms[index] = value end
			return { kind = rawget(entry, "kind"), title_key = rawget(entry, "title_key"), platforms = declared_platforms }
		end
	end
	return nil
end

return M
`;
	const ahk = `; _generated/window_titles.ahk

; Generated by ${repoPaths.expand('{tools.codegen}')}/menu/codegen-window-titles.cjs; do not edit.
; Source: common/ui/apps.manifest.json window_title.

/**
 * Composes a native caption from an already-translated, brandless label.
 * @param {string} Label - The window's translated name.
 * @returns {string} The shared-policy caption.
 */
WindowTitle(Label := "") {
\tPrefix := ${ahkString(policy.prefix)}
\tSeparator := ${ahkString(policy.separator)}
\t; Whole window titles shown without the prefix.
\tProductNames := Map(${policy.product_names.map((name) => `${ahkString(name)}, true`).join(', ')})
\tif Label == ""
\t\treturn Prefix
\tif ProductNames.Has(Label)
\t\treturn Label
\treturn ${policy.prefix === '' ? 'Label' : 'Prefix . Separator . Label'}
}

/**
 * The id of every UI app (its folder under common/ui), by constant name; an
 * unknown name raises, as a class property does.
 */
class WindowApp {
${appConstants.map(([name, app]) => `\tstatic ${name} := ${ahkString(app)}`).join('\n')}
}
`;
	const swift = `// Sources/ErgoptiPlus/_generated/WindowTitles.generated.swift
// Generated by ${repoPaths.expand('{tools.codegen}')}/menu/codegen-window-titles.cjs; do not edit.
// Source: common/ui/apps.manifest.json window_title.

/// Native launcher captions use the same policy as all three runtime hosts.
enum WindowTitles {
	/// Composes a native caption from an already-translated, brandless label.
	static func compose(_ label: String? = nil) -> String {
		let prefix = ${JSON.stringify(policy.prefix)}
		let separator = ${JSON.stringify(policy.separator)}
		let productNames: Set<String> = [${policy.product_names.map((name) => JSON.stringify(name)).join(', ')}]
		guard let label, !label.isEmpty else { return prefix }
		if productNames.contains(label) { return label }
		guard !prefix.isEmpty else { return label }
		return prefix + separator + label
	}
}
`;
	return { lua, ahk, swift };
}

/** Regenerate both outputs from the canonical UI manifest. */
function main(root = ROOT) {
	const manifest = JSON.parse(fs.readFileSync(path.join(root, SOURCE), 'utf8'));
	const titleKeys = {};
	if (!manifest.apps || typeof manifest.apps !== 'object' || Array.isArray(manifest.apps))
		throw new TypeError('apps.manifest.json requires an apps object.');
	for (const [app, entry] of Object.entries(manifest.apps)) {
		if (typeof entry.title_key !== 'string' || entry.title_key === '')
			throw new TypeError(`apps.manifest.json ${app} requires a non-empty title_key.`);
		titleKeys[app] = entry.title_key;
	}
	const presentations = projectPresentations(manifest.apps);
	const nativePresentations = validateNativePresentations(
		Object.hasOwn(manifest, 'native_presentations') ? manifest.native_presentations : {}
	);
	if (Object.keys(presentations).length > 0 || Object.keys(nativePresentations).length > 0) {
		const localeRoot = path.join(root, repoPaths.expand('{ergoptia.shared}'));
		const order = JSON.parse(
			fs.readFileSync(path.join(localeRoot, 'core/i18n/data/locale_order.json'), 'utf8')
		).order;
		if (
			!Array.isArray(order) ||
			order.length === 0 ||
			new Set(order).size !== order.length ||
			!order.every((code) => typeof code === 'string' && /^[a-z]{2}$/.test(code))
		)
			throw new TypeError('Window presentations require the canonical locale inventory.');
		for (const code of order) {
			const strings = fillCatalogue(
				JSON.parse(
					fs.readFileSync(path.join(localeRoot, 'core/i18n/data/locales', code + '.json'), 'utf8')
				)
			);
			for (const variants of Object.values(presentations))
				for (const entry of Object.values(variants))
					for (const field of entry.kind === 'contextual_title'
						? ['title_key']
						: entry.kind === 'window_title'
							? ['title_key']
							: ['title_key', 'label_key']) {
						const value = strings[entry[field]];
						if (
							typeof value !== 'string' ||
							value === '' ||
							!value.isWellFormed() ||
							/[\x00-\x1F\x7F\u2028\u2029]/.test(value)
						)
							throw new TypeError(
								`Window presentation ${code}:${entry[field]} requires its original plain caption.`
							);
					}
			for (const entry of Object.values(nativePresentations)) {
				const value = strings[entry.title_key];
				if (
					typeof value !== 'string' ||
					value === '' ||
					!value.isWellFormed() ||
					/[\x00-\x1F\x7F\u2028\u2029]/.test(value)
				)
					throw new TypeError(
						`Native presentation ${code}:${entry.title_key} requires its original plain caption.`
					);
			}
		}
	}
	const outputs = render(manifest.window_title, titleKeys, presentations, nativePresentations);
	for (const [file, content] of [
		[LUA_OUTPUT, outputs.lua],
		[AHK_OUTPUT, '\uFEFF' + outputs.ahk],
		[SWIFT_OUTPUT, outputs.swift]
	]) {
		const target = path.join(root, file);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.writeFileSync(target, content, 'utf8');
	}
}
module.exports = {
	render,
	main,
	validatePresentations,
	validateNativePresentations,
	projectPresentations,
	SOURCE,
	LUA_OUTPUT,
	AHK_OUTPUT,
	SWIFT_OUTPUT
};
if (require.main === module) main();
