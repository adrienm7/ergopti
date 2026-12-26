#!/usr/bin/env node
// scripts/build-features-manifest.js
// Reads the shared features manifest and produces, for each driver, both:
//   1. A native-language manifest module (AHK Map / Lua table) consumed at boot.
//   2. A default config.toml template: one shared file, and each driver's
//      projection of it (tools/lib/features/config-template-projection.cjs).
//
// Inputs:
//   apps/ergoptia/src/_shared/settings/data/features/manifest.toml
//   apps/ergoptia/src/_shared/tap_hold/data/defaults.toml
//
// Outputs:
//   apps/ergoptia/src/_shared/_generated/config_template.toml  (three drivers, once)
//   apps/ergoptia/src/windows/_generated/features_manifest.ahk
//   apps/ergoptia/src/windows/_generated/config_template.toml  (projection)
//   apps/ergoptia/src/_shared/settings/engine/features/manifest_data.lua  (macOS + Linux, once)
//   apps/ergoptia/src/macos/_generated/features_manifest.lua  (projection call)
//   apps/ergoptia/src/macos/_generated/config_template.toml    (projection)
//   apps/ergoptia/src/linux/_generated/features_manifest.lua  (projection call)
//   apps/ergoptia/src/linux/_generated/config_template.toml    (projection)
//
// Usage:
//   npm run build:manifest
//   node ./scripts/build-features-manifest.js

import { parse as parseToml } from 'smol-toml';
import { mkdirSync, readFileSync, writeFileSync } from 'fs';
import { dirname, resolve } from 'path';
import { fileURLToPath } from 'url';
import sharedPaths from '../../lib/paths.cjs';
import scopeMetadata from '../../lib/features/configuration-scopes.cjs';
import configKeys from '../../lib/_generated/config_keys.cjs';
import ConfigTemplate from '../../lib/features/config-template-projection.cjs';
import familyRule from '../../lib/features/feature-family-rule.cjs';

const { KEY } = configKeys;
const { familyRuleViolations, NEUTRAL_VALUES } = familyRule;

const { shared } = sharedPaths;
const __dirname = dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = resolve(__dirname, '..', '..', '..');

const MANIFEST_PATH = shared('settings/data/features/manifest.toml');

const OUT_AHK_DIR = resolve(REPO_ROOT, 'apps/ergoptia/src/windows/_generated');
const OUT_HS_DIR = resolve(REPO_ROOT, 'apps/ergoptia/src/macos/_generated');
const OUT_LINUX_DIR = resolve(REPO_ROOT, 'apps/ergoptia/src/linux/_generated');
const OUT_SHARED_CONFIG_TEMPLATE = shared('_generated/config_template.toml');
const OUT_SHARED_LUA_DATA = resolve(
	REPO_ROOT,
	'apps/ergoptia/src/_shared/settings/engine/features/manifest_data.lua'
);

// The two Lua drivers share one generated manifest table
// (_shared/settings/engine/features/manifest_data.lua); each driver's own file only asks
// _shared/settings/engine/features/manifest.lua for its projection.
const LUA_PLATFORMS = ['hs', 'linux'];

// Ultimate fallback default: a feature that declares no 'platforms' at any
// ancestor level inherits this list. When adding a new driver, this list must
// match the platforms enum in _shared/settings/data/features/manifest.schema.json.
const PLATFORMS = ['ahk', 'hs', 'linux'];

// =================================================
// =================================================
// ======= 1. Manifest parsing + flattening =======
// =================================================
// =================================================

// Pre-process the manifest source so that the nested ``[[features.X.Y.Z]]``
// blocks (which the TOML spec interprets as sub-AoTs of the last parent entry,
// NOT as independent top-level AoTs as we want) are rewritten into a single
// flat ``[[entries]]`` AoT carrying a synthetic ``path_prefix`` field. This
// keeps the source file readable (grouped by section in the original form)
// while sidestepping the AoT-nesting trap.
function preprocessManifestSource(raw) {
	return raw.replace(
		/^\[\[features\.([^\]]+)\]\]\r?$/gm,
		(_match, prefix) => `[[entries]]\npath_prefix = "${prefix}"`
	);
}

function loadManifest() {
	const raw = readFileSync(MANIFEST_PATH, 'utf8');
	const preprocessed = preprocessManifestSource(raw);
	const parsed = parseToml(preprocessed);
	if (!parsed.manifest || !parsed.sections || !parsed.entries) {
		throw new Error(
			'manifest.toml must contain [manifest], [sections], and at least one [[features.*]] block'
		);
	}
	parsed.scopes = scopeMetadata.normalizeScopes(parsed.scopes);
	return parsed;
}

// Each parsed entry carries both ``path_prefix`` (the section path, injected
// by the pre-processor) and ``id`` (declared in the source). The flat entry's
// ``path`` is the concatenation; its ``section`` is the prefix.
function flattenFeatures(entries) {
	const result = [];
	for (const entry of entries) {
		if (!entry.id) {
			throw new Error(`feature entry missing "id" at section [${entry.path_prefix}]`);
		}
		if (!entry.path_prefix) {
			throw new Error(`feature entry missing "path_prefix" (preprocessor bug?) id=${entry.id}`);
		}
		// Strip the synthetic field from the rendered entry.
		const { path_prefix, ...rest } = entry;
		result.push({
			...rest,
			section: path_prefix,
			path: `${path_prefix}.${entry.id}`
		});
	}
	return result;
}

// Walk the nested [sections.X.Y...] tables and emit a flat list of section
// metadata entries, each annotated with its full path.
function flattenSections(node, pathParts = []) {
	const result = [];
	if (!node || typeof node !== 'object') return result;

	// Recognise a metadata leaf by the presence of "description_key" — anything
	// else is a nested sub-section table or the top-level "order" array.
	const isMeta =
		Object.prototype.hasOwnProperty.call(node, 'description_key') ||
		Object.prototype.hasOwnProperty.call(node, 'platforms') ||
		Object.prototype.hasOwnProperty.call(node, 'subsections');

	if (isMeta && pathParts.length > 0) {
		result.push({
			path: pathParts.join('.'),
			description_key: node.description_key || '',
			platforms: node.platforms || PLATFORMS,
			subsections: node.subsections || []
		});
	}

	for (const [key, val] of Object.entries(node)) {
		if (
			key === 'order' ||
			key === 'description_key' ||
			key === 'platforms' ||
			key === 'subsections'
		) {
			continue;
		}
		result.push(...flattenSections(val, [...pathParts, key]));
	}
	return result;
}

// Resolve each feature's effective platforms list. If absent on the feature,
// inherit from the nearest ancestor section that declares "platforms".
function resolvePlatforms(features, sections) {
	const sectionByPath = new Map(sections.map((s) => [s.path, s]));
	for (const f of features) {
		if (f.platforms && f.platforms.length > 0) continue;
		// Walk up the section path looking for an explicit platforms list.
		const parts = f.section.split('.');
		while (parts.length > 0) {
			const ancestor = sectionByPath.get(parts.join('.'));
			if (ancestor && ancestor.platforms && ancestor.platforms.length > 0) {
				f.platforms = [...ancestor.platforms];
				break;
			}
			parts.pop();
		}
		if (!f.platforms || f.platforms.length === 0) {
			f.platforms = [...PLATFORMS];
		}
	}
}

// Pick the appropriate default for a given platform.
function resolveDefault(feature, platform) {
	if (feature.default_per_platform && feature.default_per_platform[platform] !== undefined) {
		return feature.default_per_platform[platform];
	}
	if (feature.default !== undefined) {
		return feature.default;
	}
	throw new Error(
		`feature ${feature.path} has neither default nor default_per_platform.${platform}`
	);
}

function resolveRecommended(feature, platform) {
	const value = feature.recommended_per_platform?.[platform] ?? feature.recommended;
	if (value === undefined)
		throw new Error(`feature ${feature.path} has no recommended value for ${platform}`);
	return value;
}

function validate(features) {
	const violations = familyRuleViolations(features);
	if (violations.length > 0) throw new Error(`feature family rule:\n${violations.join('\n')}`);
	// A feature is addressed by its dotted path, so two blocks sharing one is a
	// silent overwrite, not a merge. This was unenforceable while every driver
	// had its own namespace — [[features.ahk.gestures]] and
	// [[features.hs.gestures]] could both declare "swipe_3_up" without ever
	// meeting. Now that they share an address, uniqueness is the invariant that
	// keeps a per-driver default divergence from being expressed by accident:
	// it has to go through default_per_platform, where it is visible.
	const seen = new Map();
	for (const f of features) {
		const key = `${f.path}.${f.id}`;
		if (seen.has(key)) {
			throw new Error(
				`duplicate feature "${f.path}" — declare one block and use ` +
					`default_per_platform if the drivers disagree on the default`
			);
		}
		seen.set(key, f);
	}
	for (const f of features) {
		if ((f.recommended !== undefined) === (f.recommended_per_platform !== undefined)) {
			throw new Error(`feature ${f.path} needs one recommended source`);
		}
		const hasDefault = f.default !== undefined;
		const hasDefaultPerPlatform = f.default_per_platform !== undefined;
		if (hasDefault === hasDefaultPerPlatform) {
			throw new Error(
				`feature ${f.path} must declare exactly one of default / default_per_platform`
			);
		}
		// The one declared exception to "an empty configuration alters no input":
		// a feature the maintainer switched on starts with its preset, never with
		// a third value only this flag would explain.
		if (f.active_by_default !== undefined) {
			if (f.active_by_default !== true) {
				throw new Error(`feature ${f.path}: active_by_default is only "true"`);
			}
			for (const platform of f.platforms || PLATFORMS) {
				if (
					JSON.stringify(resolveDefault(f, platform)) !==
					JSON.stringify(resolveRecommended(f, platform))
				) {
					throw new Error(
						`feature ${f.path} is active_by_default, so its ${platform} default must be its recommended value`
					);
				}
			}
		}
		// A clear must give the system's behaviour, and deleting the key of an
		// entry that starts on restores its preset: such an entry names the off
		// value a clear writes explicitly. A feature active by default must, a
		// setting that starts on may, and no other entry can.
		const startsOn = !NEUTRAL_VALUES.includes(resolveDefault(f, f.platforms[0]));
		if (f.active_by_default === true && f.cleared === undefined) {
			throw new Error(`feature ${f.path} is active_by_default, so it declares "cleared"`);
		}
		if (
			f.cleared !== undefined &&
			f.active_by_default !== true &&
			!(f.family === 'setting' && startsOn)
		) {
			throw new Error(
				`feature ${f.path} declares "cleared" without being active_by_default or a setting that starts on`
			);
		}
		if (f.cleared !== undefined && !NEUTRAL_VALUES.includes(f.cleared)) {
			throw new Error(`feature ${f.path}: "cleared" must be an off value (false, "none" or "")`);
		}
		// An open catalogue: the menu offers these values and a free entry for any
		// other, so unlike choice_values they need not be contiguous integers.
		if (f.preset_values !== undefined) {
			const presets = f.preset_values;
			if (
				f.type !== 'number' ||
				f.choice_values !== undefined ||
				!Array.isArray(presets) ||
				presets.length < 2 ||
				presets.some(
					(value, index) =>
						typeof value !== 'number' ||
						!Number.isFinite(value) ||
						(index > 0 && value <= presets[index - 1])
				)
			) {
				throw new Error(
					`feature ${f.path}: preset_values must be strictly ascending finite numbers on a number feature without choice_values`
				);
			}
			for (const platform of f.platforms) {
				if (
					!presets.includes(resolveDefault(f, platform)) ||
					!presets.includes(resolveRecommended(f, platform))
				) {
					throw new Error(
						`feature ${f.path}: preset_values must contain default and recommended values`
					);
				}
			}
		}
		if (f.choice_values !== undefined) {
			if (
				f.type !== 'number' ||
				!Array.isArray(f.choice_values) ||
				f.choice_values.length < 2 ||
				f.choice_values.some(
					(value, index) =>
						!Number.isSafeInteger(value) || (index > 0 && value !== f.choice_values[index - 1] + 1)
				)
			) {
				throw new Error(
					`feature ${f.path}: choice_values must be an ordered contiguous integer catalogue on a number feature`
				);
			}
			for (const platform of f.platforms) {
				if (
					!f.choice_values.includes(resolveDefault(f, platform)) ||
					!f.choice_values.includes(resolveRecommended(f, platform))
				) {
					throw new Error(
						`feature ${f.path}: numeric choices must contain default and recommended values`
					);
				}
			}
		}
		if (f.type === 'enum' && (!f.enum_values || f.enum_values.length === 0)) {
			throw new Error(`feature ${f.path} has type=enum but no enum_values`);
		}
		// A trigger id of the shortcut sequences (ADR 013) joins its steps with "-".
		if (!/^(?:[a-z][a-z0-9_]*|(?:double|tap[1-9][0-9]*|seq|release)-[a-z0-9_-]+)$/.test(f.id)) {
			throw new Error(
				`feature ${f.path} has invalid id "${f.id}" (must be snake case or a shortcut sequence trigger)`
			);
		}
		// A reason with nothing to explain is the shape a copied block takes: the
		// key gets carried along, the restriction does not, and the coverage
		// report then has an entry it can never show. Refuse it at build time
		// rather than let it sit in the manifest looking like documentation.
		if (f.reason_key && f.platforms && f.platforms.length === PLATFORMS.length) {
			throw new Error(
				`feature ${f.path} declares reason_key but is available on every platform — ` +
					'there is no absence to explain'
			);
		}
		// degraded: the OS the feature is on but only on some sessions or hardware.
		// A degraded OS the feature is not declared for would be a contradiction.
		if (f.degraded !== undefined) {
			const driverOf = { windows: 'ahk', macos: 'hs', linux: 'linux' };
			const entries =
				f.degraded && typeof f.degraded === 'object' ? Object.entries(f.degraded) : [];
			if (entries.length === 0)
				throw new Error(`feature ${f.path} has an empty or invalid degraded table`);
			for (const [os, key] of entries) {
				if (!driverOf[os] || !(f.platforms || PLATFORMS).includes(driverOf[os]))
					throw new Error(`feature ${f.path} is degraded on ${os}, which it is not declared for`);
				if (typeof key !== 'string' || !/^[a-z][a-z0-9_.]*$/.test(key))
					throw new Error(`feature ${f.path} has an invalid degraded reason for ${os}`);
			}
		}
		// superseded_reason_key: a feature an emulated registry layout replaces
		// (the Ergopti emulation, the digit-row swap). The Windows master gate
		// reads it and can only turn a boolean off; the Lua drivers type the
		// same layers through the shared emulation, so the row may also be
		// declared for them (maintainer, 2026-11-06), never without Windows.
		if (f.superseded_reason_key !== undefined) {
			if (
				typeof f.superseded_reason_key !== 'string' ||
				!/^[a-z][a-z0-9_.]*$/.test(f.superseded_reason_key)
			) {
				throw new Error(`feature ${f.path} has an invalid superseded_reason_key`);
			}
			const helperVariant =
				f.path === KEY.LAYOUT_ERGOPTI_VARIANT &&
				f.type === 'enum' &&
				Array.isArray(f.enum_values) &&
				f.enum_values.join(',') === 'none,ergopti,ergopti_plus' &&
				f.default === 'none' &&
				f.recommended === 'ergopti_plus';
			if (
				(f.type !== 'boolean' && !helperVariant) ||
				!Array.isArray(f.platforms) ||
				!f.platforms.includes('ahk')
			) {
				throw new Error(
					`feature ${f.path} declares superseded_reason_key but is not a Windows boolean or the exact helper-backed variant`
				);
			}
		}
	}
}

// The features a given driver does NOT get, with whatever explains each one.
//
// This has to be emitted explicitly, because each driver's generated manifest
// carries only the features it HAS: a feature restricted to "ahk" simply does
// not appear in features_manifest.lua, so nothing on macOS could enumerate what
// it is missing, let alone say why. That is the gap that made `reason_key` a
// field with no possible reader — the data it describes was never shipped to the
// driver that would display it.
function unavailableFor(features, platform) {
	return features
		.filter((f) => !f.platforms.includes(platform))
		.map((f) => ({
			path: f.path,
			section: f.section,
			reason_key: f.reason_key || '',
			platforms: f.platforms
		}));
	// No description_key here on purpose. The coverage report shows the path and
	// the reason; carrying the label too would emit a field nothing reads — the
	// exact shape description_key already has in the features array, where its own
	// generated header records that no macOS module consumes it. It also made
	// these rows indistinguishable from feature rows to the label-resolution
	// parser, which counted 104 absences as menu labels that fail to translate.
}

// ========================================
// ========================================
// ======= 2. AHK manifest rendering =======
// ========================================
// ========================================

function ahkEscapeString(s) {
	// AHK v2 uses backtick as the escape char; backslash is literal.
	return String(s)
		.replace(/`/g, '``')
		.replace(/"/g, '`"')
		.replace(/\r/g, '`r')
		.replace(/\n/g, '`n')
		.replace(/\t/g, '`t');
}

function ahkLiteral(value) {
	if (value === null || value === undefined) return '""';
	if (typeof value === 'boolean') return value ? 'true' : 'false';
	if (typeof value === 'number') return String(value);
	if (typeof value === 'string') return `"${ahkEscapeString(value)}"`;
	if (Array.isArray(value)) {
		return '[' + value.map(ahkLiteral).join(', ') + ']';
	}
	if (typeof value === 'object') {
		const entries = Object.entries(value)
			.map(([k, v]) => `${ahkLiteral(k)}, ${ahkLiteral(v)}`)
			.join(', ');
		return `Map(${entries})`;
	}
	throw new Error(`cannot represent ${typeof value} in AHK literal`);
}

function renderAhkManifest(manifest, sections, features) {
	const lines = [];
	lines.push('; _generated/features_manifest.ahk');
	lines.push('; AUTO-GENERATED from _shared/settings/data/features/manifest.toml.');
	lines.push('; DO NOT EDIT BY HAND — run `npm run build:manifest` to refresh.');
	lines.push('');
	lines.push('global FEATURES_MANIFEST := Map(');
	lines.push(`    "version", ${ahkLiteral(manifest.manifest.version)},`);

	const topOrder = (manifest.sections && manifest.sections.order) || [];
	lines.push(`    "section_order", ${ahkLiteral(topOrder)},`);
	lines.push(`    "scopes", ${ahkLiteral(manifest.scopes)},`);

	lines.push('    "sections", Map(');
	const sectionLines = sections.map((s) => {
		const meta = {
			description_key: s.description_key,
			platforms: s.platforms,
			subsections: s.subsections
		};
		return `        ${ahkLiteral(s.path)}, ${ahkLiteral(meta)}`;
	});
	lines.push(sectionLines.join(',\n'));
	lines.push('    ),');

	lines.push('    "features", [');
	const platformFeatures = features.filter((f) => f.platforms.includes('ahk'));
	const featLines = platformFeatures.map((f) => {
		const entry = {
			path: f.path,
			id: f.id,
			section: f.section,
			default: resolveDefault(f, 'ahk'),
			type: f.type || '',
			description_key: f.description_key || '',
			platforms: f.platforms,
			recommended: resolveRecommended(f, 'ahk'),
			family: f.family
		};
		if (f.enum_values) entry.enum_values = f.enum_values;
		if (f.choice_values) entry.choice_values = f.choice_values;
		if (f.preset_values) entry.preset_values = f.preset_values;
		if (f.superseded_reason_key) entry.superseded_reason_key = f.superseded_reason_key;
		if (f.cleared !== undefined) entry.cleared = f.cleared;
		return `        ${ahkLiteral(entry)}`;
	});
	lines.push(featLines.join(',\n'));
	lines.push('    ],');

	// What this driver does NOT have. See unavailableFor(): the features array
	// above is filtered to this platform, so without this table the driver has no
	// way to know a feature exists at all, and `reason_key` would stay a field
	// nothing could ever read.
	lines.push('    "unavailable", [');
	const unavailLines = unavailableFor(features, 'ahk').map((u) => `        ${ahkLiteral(u)}`);
	lines.push(unavailLines.join(',\n'));
	lines.push('    ]');
	lines.push(')');
	lines.push('');
	return lines.join('\n');
}

// ========================================
// ========================================
// ======= 3. Lua manifest rendering =======
// ========================================
// ========================================

function luaEscapeString(s) {
	return String(s)
		.replace(/\\/g, '\\\\')
		.replace(/"/g, '\\"')
		.replace(/\r/g, '\\r')
		.replace(/\n/g, '\\n')
		.replace(/\t/g, '\\t');
}

// Renders a JS value as an inline Lua literal (objects and arrays stay on one
// line). loadfile parses inline tables identically to multi-line ones, so this
// only affects the committed file's size/readability, never the resolved data.
function luaLiteral(value) {
	if (value === null || value === undefined) return 'nil';
	if (typeof value === 'boolean') return value ? 'true' : 'false';
	if (typeof value === 'number') return String(value);
	if (typeof value === 'string') return `"${luaEscapeString(value)}"`;
	if (Array.isArray(value)) {
		return `{ ${value.map((v) => luaLiteral(v)).join(', ')} }`;
	}
	if (typeof value === 'object') {
		const entries = Object.entries(value).map(([k, v]) => {
			const keyLit = /^[a-zA-Z_][a-zA-Z0-9_]*$/.test(k) ? k : `["${luaEscapeString(k)}"]`;
			return `${keyLit} = ${luaLiteral(v)}`;
		});
		return `{ ${entries.join(', ')} }`;
	}
	throw new Error(`cannot represent ${typeof value} in Lua literal`);
}

/**
 * The manifest row one Lua driver sees for a feature.
 * @param {object} f Flattened feature.
 * @param {string} platform Driver key ("hs" or "linux").
 * @returns {object}
 */
function luaFeatureEntry(f, platform) {
	const entry = {
		path: f.path,
		id: f.id,
		section: f.section,
		default: resolveDefault(f, platform),
		type: f.type || '',
		description_key: f.description_key || '',
		platforms: f.platforms,
		recommended: resolveRecommended(f, platform),
		family: f.family
	};
	if (f.enum_values) entry.enum_values = f.enum_values;
	if (f.choice_values) entry.choice_values = f.choice_values;
	if (f.preset_values) entry.preset_values = f.preset_values;
	if (f.cleared !== undefined) entry.cleared = f.cleared;
	return entry;
}

/**
 * The table one Lua driver loads from its features_manifest.lua. The shared
 * generated data and its projection (_shared/settings/engine/features/manifest.lua) must
 * produce exactly this; test-lua-features-manifest-projection.cjs loads the
 * real Lua files and compares.
 * @returns {object} { version, section_order, scopes, sections, features, unavailable }
 */
function luaManifestModel(manifest, sections, features, platform) {
	return {
		version: manifest.manifest.version,
		section_order: (manifest.sections && manifest.sections.order) || [],
		scopes: manifest.scopes,
		sections: sections.map((s) => ({
			path: s.path,
			description_key: s.description_key,
			platforms: s.platforms,
			subsections: s.subsections
		})),
		features: features
			.filter((f) => f.platforms.includes(platform))
			.map((f) => luaFeatureEntry(f, platform)),
		unavailable: unavailableFor(features, platform)
	};
}

/**
 * The full text a Lua driver's manifest had when each driver carried its own
 * copy. Nothing is written from it any more: the parity tests that read the
 * manifest as text (tools/lib/features/lua-manifest-view.cjs) still parse this layout,
 * and the projection test proves it equals what the real Lua files produce.
 */
function renderLuaManifest(manifest, sections, features, platform) {
	const model = luaManifestModel(manifest, sections, features, platform);
	const lines = [];
	lines.push('--- _generated/features_manifest.lua');
	lines.push('--- AUTO-GENERATED from _shared/settings/data/features/manifest.toml.');
	lines.push('--- DO NOT EDIT BY HAND — run `npm run build:manifest` to refresh.');
	lines.push('---');
	lines.push('--- NOTE (F-LOW-15): description_key is emitted here for structural');
	lines.push('--- parity with the AHK twin (features_manifest.ahk) and because');
	lines.push('--- test-manifest-parity.cjs cross-checks it between the two generated');
	lines.push('--- files — but no Lua module on macOS reads entry.description_key today');
	lines.push("--- (confirmed via a repo-wide grep; infra/manifest_reader.lua's own");
	lines.push('--- docstring documents it as exposing only what macOS modules actually');
	lines.push('--- consume). The AHK driver genuinely resolves every description_key via');
	lines.push('--- its menu builder. Removing the field from this side alone would break');
	lines.push('--- the shared parity-test regex parsers, which require it to even match a');
	lines.push('--- section/feature block — left as-is rather than touching that shared path.');
	lines.push('');
	lines.push('local M = {}');
	lines.push('');
	lines.push(`M.version = ${luaLiteral(model.version)}`);
	lines.push('');
	lines.push(`M.section_order = ${luaLiteral(model.section_order)}`);
	lines.push(`M.scopes = ${luaLiteral(model.scopes)}`);
	lines.push('');
	lines.push('M.sections = {');
	for (const s of model.sections) {
		const { path, ...meta } = s;
		lines.push(`\t["${luaEscapeString(path)}"] = ${luaLiteral(meta)},`);
	}
	lines.push('}');
	lines.push('');
	lines.push('M.features = {');
	for (const entry of model.features) pushLuaRow(lines, entry);
	lines.push('}');
	lines.push('');

	// What this driver does NOT have. See unavailableFor(): M.features above is
	// filtered to this platform, so without this table the driver cannot know a
	// feature exists at all, and `reason_key` would stay a field nothing could
	// ever read.
	lines.push('M.unavailable = {');
	for (const u of model.unavailable) pushLuaRow(lines, u);
	lines.push('}');
	lines.push('');
	lines.push('return M');
	lines.push('');
	return lines.join('\n');
}

// Emits one row compactly: opening brace, all fields on one line, then the
// closing brace. ~3 lines/row instead of ~9, while keeping the row's opening
// "{" on its own line so the regex manifest parsers (parseLuaFeatures,
// depth-based) still walk each block correctly.
function pushLuaRow(lines, row) {
	const fields = Object.entries(row)
		.map(([k, v]) => `${k} = ${luaLiteral(v)}`)
		.join(', ');
	lines.push('\t{');
	lines.push(`\t\t${fields},`);
	lines.push('\t},');
}

/**
 * One row of the data the two Lua drivers share. A feature a Lua driver has
 * carries every field once; where the drivers disagree the default or the
 * recommendation moves into `default_by` / `recommended_by`. A feature neither
 * Lua driver has stays as the short row each driver lists as unavailable.
 * `reason_key` rides on the row so a driver that lacks the feature can name why.
 */
function sharedLuaRow(f) {
	const have = LUA_PLATFORMS.filter((p) => f.platforms.includes(p));
	if (have.length === 0) {
		const row = { path: f.path, section: f.section };
		if (f.reason_key) row.reason_key = f.reason_key;
		row.platforms = f.platforms;
		return row;
	}
	const perPlatform = new Map(have.map((p) => [p, luaFeatureEntry(f, p)]));
	const first = perPlatform.get(have[0]);
	const differs = (field) =>
		have.some((p) => JSON.stringify(perPlatform.get(p)[field]) !== JSON.stringify(first[field]));
	const by = (field) => Object.fromEntries(have.map((p) => [p, perPlatform.get(p)[field]]));
	const row = {};
	for (const [field, value] of Object.entries(first)) {
		if ((field === 'default' || field === 'recommended') && differs(field)) {
			row[`${field}_by`] = by(field);
		} else {
			row[field] = value;
		}
	}
	if (f.reason_key) row.reason_key = f.reason_key;
	return row;
}

function renderSharedLuaData(manifest, sections, features) {
	const lines = [];
	lines.push('--- _shared/settings/engine/features/manifest_data.lua');
	lines.push('--- AUTO-GENERATED from _shared/settings/data/features/manifest.toml.');
	lines.push('--- DO NOT EDIT BY HAND — run `npm run build:manifest` to refresh.');
	lines.push('---');
	lines.push('--- The features manifest both Lua drivers load, written once. A driver does');
	lines.push('--- not read this table: its _generated/features_manifest.lua asks');
	lines.push('--- features.manifest for the projection that names it. The two drivers');
	lines.push('--- shared two thirds of their former copies line for line, so only what');
	lines.push('--- differs (a feature one driver lacks, a default or recommendation that');
	lines.push('--- differs) is marked per driver, in `default_by` and `recommended_by`.');
	lines.push('---');
	lines.push('--- `features` lists every manifest feature in manifest order: the full row for');
	lines.push('--- one a Lua driver has, the short row (no `id`) for one only Windows has.');
	lines.push('--- `reason_key` is the reason a driver without the feature gives.');
	lines.push('');
	lines.push('local M = {}');
	lines.push('');
	lines.push(`M.version = ${luaLiteral(manifest.manifest.version)}`);
	lines.push('');
	lines.push(
		`M.section_order = ${luaLiteral((manifest.sections && manifest.sections.order) || [])}`
	);
	lines.push(`M.scopes = ${luaLiteral(manifest.scopes)}`);
	lines.push('');
	lines.push('M.sections = {');
	for (const s of sections) {
		const meta = {
			description_key: s.description_key,
			platforms: s.platforms,
			subsections: s.subsections
		};
		lines.push(`\t["${luaEscapeString(s.path)}"] = ${luaLiteral(meta)},`);
	}
	lines.push('}');
	lines.push('');
	lines.push('M.features = {');
	for (const f of features) pushLuaRow(lines, sharedLuaRow(f));
	lines.push('}');
	lines.push('');
	lines.push('return M');
	lines.push('');
	return lines.join('\n');
}

function renderLuaDriverManifest(platform) {
	return [
		'--- _generated/features_manifest.lua',
		'--- AUTO-GENERATED from _shared/settings/data/features/manifest.toml.',
		'--- DO NOT EDIT BY HAND — run `npm run build:manifest` to refresh.',
		'---',
		"--- This driver's features manifest: the table the macOS and Linux drivers share",
		'--- (_shared/settings/engine/features/manifest_data.lua), projected for this driver when it',
		'--- loads. Nothing else is declared here.',
		'',
		`return require("settings.engine.features.manifest").for_platform("${platform}")`,
		''
	].join('\n');
}

// ======================================================
// ======================================================
// ======= 4. config.toml template rendering =======
// ======================================================
// ======================================================

function tomlValueLiteral(value) {
	if (typeof value === 'boolean') return value ? 'true' : 'false';
	if (typeof value === 'number') {
		if (Number.isInteger(value)) return String(value);
		return value.toString();
	}
	if (typeof value === 'string') {
		const escaped = value
			.replace(/\\/g, '\\\\')
			.replace(/"/g, '\\"')
			.replace(/\n/g, '\\n')
			.replace(/\t/g, '\\t');
		return `"${escaped}"`;
	}
	if (Array.isArray(value)) {
		return '[' + value.map(tomlValueLiteral).join(', ') + ']';
	}
	if (value && typeof value === 'object') {
		const entries = Object.entries(value)
			.map(([k, v]) => `${k} = ${tomlValueLiteral(v)}`)
			.join(', ');
		return `{ ${entries} }`;
	}
	throw new Error(`cannot represent value in TOML literal: ${typeof value}`);
}

// Group features by section path into the tables of one driver's template.
// Features whose default is a table become their own sub-section
// [section.id]. Features whose default is a primitive become a flat key
// inside [section]. Each table and key carries its rank in the manifest's
// authored order, the same on every driver, so the three views merge into
// the shared template (tools/lib/features/config-template-projection.cjs).
function driverTemplateSections(features, platform) {
	const rankOf = new Map(features.map((f, index) => [f, index]));
	const platformFeatures = features.filter((f) => f.platforms.includes(platform));

	// Index features by section for stable emission order.
	const bySection = new Map();
	for (const f of platformFeatures) {
		if (!bySection.has(f.section)) bySection.set(f.section, []);
		bySection.get(f.section).push(f);
	}

	const sections = [];
	// Iterate sections in flatten order so the rendered TOML reflects the
	// manifest's authored order. We render sections that have at least one
	// feature for this platform; pure-metadata sections (no features) are
	// skipped.
	for (const sectionPath of Array.from(bySection.keys())) {
		const entries = bySection.get(sectionPath);

		// First pass: primitive defaults → flat keys under [section].
		const flatEntries = entries.filter((e) => {
			const def = resolveDefault(e, platform);
			// Presence reserves a personal chord, including an explicit none. Fresh
			// templates leave neutral ordinary slots absent instead of fabricating
			// personal intent that would block the physical contextual default.
			if (sectionPath === KEY.SHORTCUTS_KEYBOARD && def === 'none') return false;
			return typeof def !== 'object' || def === null || Array.isArray(def);
		});
		const tableEntries = entries.filter((e) => {
			const def = resolveDefault(e, platform);
			return typeof def === 'object' && def !== null && !Array.isArray(def);
		});

		if (flatEntries.length > 0) {
			sections.push({
				header: sectionPath,
				rank: [rankOf.get(flatEntries[0])],
				rows: flatEntries.map((e) => ({
					key: e.id,
					literal: tomlValueLiteral(resolveDefault(e, platform)),
					rank: [rankOf.get(e)]
				}))
			});
		}

		for (const e of tableEntries) {
			sections.push({
				header: `${sectionPath}.${e.id}`,
				rank: [rankOf.get(e)],
				rows: Object.entries(resolveDefault(e, platform)).map(([k, v], position) => ({
					key: k,
					literal: tomlValueLiteral(v),
					rank: [rankOf.get(e), position]
				}))
			});
		}
	}
	return sections;
}

/**
 * One driver's config template, rendered straight from the manifest. The
 * shared template's projection must spell exactly this.
 * @param {object[]} features Flattened features.
 * @param {string} platform "ahk", "hs" or "linux".
 * @returns {string}
 */
function renderDriverConfigTemplate(features, platform) {
	const sections = driverTemplateSections(features, platform).map(({ header, rows }) => ({
		header,
		rows: rows.map((row) => [row.key, row.literal])
	}));
	return ConfigTemplate.renderDriverTemplate(platform, sections);
}

/**
 * The shared config template and each driver's projection of it. Throws when
 * a projection does not spell the template rendered for that driver from the
 * manifest, so a lossy merge never reaches a user's first config.
 * @param {object[]} features Flattened features.
 * @returns {{shared: string, drivers: Record<string, string>}}
 */
function configTemplates(features) {
	const views = Object.fromEntries(
		PLATFORMS.map((platform) => [platform, driverTemplateSections(features, platform)])
	);
	const shared = ConfigTemplate.renderSharedTemplate(views);
	const drivers = {};
	for (const platform of PLATFORMS) {
		drivers[platform] = ConfigTemplate.projectDriverTemplate(shared, platform);
		if (drivers[platform] !== renderDriverConfigTemplate(features, platform)) {
			throw new Error(`the shared config template does not project to the ${platform} template`);
		}
	}
	return { shared, drivers };
}

// ========================================
// ========================================
// ======= 5. Driver dispatch + IO =======
// ========================================
// ========================================

function ensureDir(p) {
	mkdirSync(p, { recursive: true });
}

function writeOutput(absPath, content) {
	ensureDir(dirname(absPath));
	// AHK source retains UTF-8 BOM and follows the repository-wide LF convention.
	const payload = absPath.endsWith('.ahk') ? '﻿' + content.replace(/\r\n?/g, '\n') : content;
	writeFileSync(absPath, payload, 'utf8');
	console.log(`Wrote ${absPath} (${content.length} chars)`);
}

/**
 * Loads, flattens and validates the shared manifest.
 * @returns {{manifest: object, sections: object[], features: object[]}}
 */
export function loadFeatureModel() {
	const manifest = loadManifest();
	const sections = flattenSections(manifest.sections);
	const features = flattenFeatures(manifest.entries);
	resolvePlatforms(features, sections);
	validate(features);
	return { manifest, sections, features };
}

/**
 * What a Lua driver must load from its features_manifest.lua, and the layout
 * of the full text that file had before the drivers shared one table.
 * @param {string} platform "hs" or "linux".
 * @returns {{model: object, source: string}}
 */
export function luaDriverManifest(platform) {
	const { manifest, sections, features } = loadFeatureModel();
	return {
		model: luaManifestModel(manifest, sections, features, platform),
		source: renderLuaManifest(manifest, sections, features, platform)
	};
}

/**
 * Each driver's config template rendered from the manifest without the shared
 * template, for the test that proves the projection loses nothing.
 * @returns {Record<string, string>}
 */
export function directDriverConfigTemplates() {
	const { features } = loadFeatureModel();
	return Object.fromEntries(
		PLATFORMS.map((platform) => [platform, renderDriverConfigTemplate(features, platform)])
	);
}

function main() {
	console.log('Loading manifest…');
	const { manifest, sections, features } = loadFeatureModel();
	console.log(`Parsed ${sections.length} section(s), ${features.length} feature(s).`);
	// The one default config of the three drivers. Each driver's template is a
	// projection of it, kept as a file because packaging ships it byte for byte:
	// the Linux packages copy it to /etc/ergopti/config.toml, every macOS .app
	// carries it, and the Windows startup smoke test seeds its neutral run with it.
	const templates = configTemplates(features);
	writeOutput(OUT_SHARED_CONFIG_TEMPLATE, templates.shared);

	// AHK outputs
	writeOutput(
		resolve(OUT_AHK_DIR, 'features_manifest.ahk'),
		renderAhkManifest(manifest, sections, features)
	);
	writeOutput(resolve(OUT_AHK_DIR, 'config_template.toml'), templates.drivers.ahk);
	// HS outputs
	writeOutput(OUT_SHARED_LUA_DATA, renderSharedLuaData(manifest, sections, features));
	writeOutput(resolve(OUT_HS_DIR, 'features_manifest.lua'), renderLuaDriverManifest('hs'));
	writeOutput(resolve(OUT_HS_DIR, 'config_template.toml'), templates.drivers.hs);
	// Linux outputs. The driver went without a features manifest for a long
	// time, which is why its keystats had none of the privacy toggles the
	// other two read from the shared source — it had nowhere to read them from.
	writeOutput(resolve(OUT_LINUX_DIR, 'features_manifest.lua'), renderLuaDriverManifest('linux'));
	writeOutput(resolve(OUT_LINUX_DIR, 'config_template.toml'), templates.drivers.linux);
	console.log('Done.');
}

// Importing this file (the tests do) must not rewrite the generated outputs.
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) main();
