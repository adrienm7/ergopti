// tools/audit/structure/rules.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan Target Rules (Rule B, feature-first)
 * DESCRIPTION:
 * The target tree of docs/design/structure-plan.md, written as data so the
 * move map is computed rather than typed. The top level of every driver and
 * of _shared is one folder per feature a user can name (hotstrings, layouts,
 * ai, metrics, …), plus core/ for the foundations every feature uses and
 * platform/ for OS bindings no single feature owns. Inside a feature the
 * same sub-folders, layered: engine/ (the feature's logic), adapters/ (its OS
 * bindings), ui/ (what the user looks at), data/ (its data files), native/
 * (compiled sources). Tests mirror the tree under tests/<kind>/.
 *
 * Decided by the maintainer on 2026-11-11: feature-first. The vocabulary
 * below was decided by the coordinator on 2026-11-11, to review by the
 * maintainer.
 *
 * WHY RULES AND NOT A HAND-WRITTEN MAP:
 * About ten thousand files are concerned and several sessions keep adding
 * new ones. Rules give the same answer for a file born tomorrow, and the
 * plan regenerates its appendices from them in about a minute.
 *
 * HOW A PATH IS CLASSIFIED:
 * Today's trees are layer-first (infra/, adapters/, modules/, platform/,
 * ui/). The layer gives the sub-folder (modules and infra → engine, adapters
 * and platform → adapters, ui → ui, data → data); the first segment after
 * the layer, a folder name or a file stem, gives the feature through the
 * tables below. The rest of the path is kept, so tests/unit/infra/config/…
 * lands at tests/unit/settings/engine/… beside the code it covers.
 * ==============================================================================
 */

'use strict';

const { readTables } = require('./migration.cjs');

// ──────────────────────────────────────────────────────────────────────────────
// Vocabulary of the migration (docs/design/structure-plan/, rules.json)
// ──────────────────────────────────────────────────────────────────────────────

const Tables = readTables('rules');

// The user-visible features, the same names on every tree, then the domains of
// the two cross-cutting roots, `core/<domain>` and `platform/<domain>`.
const { features: FEATURES, coreDomains: CORE_DOMAINS, platformDomains: PLATFORM_DOMAINS } = Tables;
// The sub-folders a feature (or a core domain) may hold, in this order.
const SUBS = Tables.subs;
// Today's folder names that already name a feature or a domain: the folder
// is absorbed into that root instead of nesting under it.
const ALIASES = Tables.aliases;
// The aliases that are mere synonyms of their root: their folder dissolves
// into it. Any other alias (healthcheck, sqlite, tooltip, …) names a
// sub-module and stays as a folder under its root.
const SYNONYMS = new Set(Tables.synonyms);
// Ordered [root, pattern] pairs matched against a file stem or a folder name,
// the first match wins: today's infra/ and modules/ trees, the OS bindings of
// adapters/ and platform/, the windows of ui/, the shared data files, then the
// test data folders, split by the feature their file names start with.
const {
	logicFeatures: LOGIC_FEATURES,
	adapterFeatures: ADAPTER_FEATURES,
	uiFeatures: UI_FEATURES,
	dataFeatures: DATA_FEATURES,
	testDataFeatures: TEST_DATA_FEATURES
} = Tables;
// File stems inside today's modules/<feature>/ that bind the OS.
const OS_BINDING = Tables.osBinding;
// The sections of the tray menu that belong to one feature, by the name of
// the section (menu_<name>, or a row builder named after the feature).
const MENU_SECTIONS = Tables.menuSections;
// Second-level splits of oversized sub-folders.
const SPLITS = Tables.splits;
// OS-specific folders allowed on one driver only, with the reason.
const OS_SPECIFIC = Tables.osSpecific;

// ──────────────────────────────────────────────────────────────────────────────
// Path mapping
// ──────────────────────────────────────────────────────────────────────────────

const DRIVERS = ['windows', 'macos', 'linux'];

/** The stem used for classification: no extension, test markers or prefixes. */
function classStem(name, strip) {
	let stem = name.replace(/\.[^.]+$/, '').replace(/\.[^.]+$/, '');
	stem = stem.replace(/^(test|run|fixture|spec)_/, '').replace(/_(test|spec)$/, '');
	if (strip) stem = stem.replace(strip, '');
	return stem;
}

function classify(table, stem) {
	const hit = table.find(([, re]) => re.test(stem));
	return hit ? hit[0] : null;
}

/** True when a root is a cross-cutting domain, which has no feature sub-folders. */
const isPlatform = (root) => root.startsWith('platform/');

/**
 * Builds a target from a feature root, a sub-folder and the remaining path.
 * platform/ roots are OS bindings throughout and take no sub-folder.
 */
function place(root, sub, rest) {
	const parts = isPlatform(root) ? [root, ...rest] : [root, sub, ...rest];
	return applySplits(parts.join('/'));
}

/**
 * Classifies the segment that follows a layer: a folder name or a file stem.
 * @returns {{root: string, absorb: boolean}|null}
 */
function rootOf(table, segment, isFile) {
	const stem = isFile ? classStem(segment) : segment;
	if (!isFile && ALIASES[stem]) return { root: ALIASES[stem], absorb: SYNONYMS.has(stem) };
	const root = classify(table, stem) || (isFile ? null : classify(table, classStem(segment)));
	return root ? { root, absorb: false } : null;
}

/**
 * Maps the code part of a driver path (tests prefix removed).
 * @param {string} rel e.g. "infra/logger.lua" or "ui/changelog/bridge.lua".
 * @param {string} tree The driver.
 * @returns {string} The target path relative to the driver root.
 */
function mapCode(rel, tree) {
	const parts = rel.split('/');
	const [layer, segment] = parts;
	if (parts.length < 2) return rel;
	const isFile = parts.length === 2;
	const rest = parts.slice(2);
	const keep = (hit) => (hit.absorb || isFile ? (isFile ? [segment] : rest) : [segment, ...rest]);

	if (layer === 'modules') {
		// keymap holds the hotstring expander on macOS and the layout code on
		// every driver: each file goes to its own feature.
		if (segment === 'keymap' && !isFile) {
			if (rest[0] === 'layout' && rest.length > 1) return place('layouts', 'engine', rest.slice(1));
			if (rest[0] === 'keylayout') return place('layouts', 'engine', rest);
			const own = rest.length === 1 ? classify(LOGIC_FEATURES, classStem(rest[0])) : null;
			// keymap/registry.lua is the hotstring registry beside registry_groups
			// and registry_index, not the settings registry the stem names on
			// Windows (infra/registry.ahk).
			const hotstringRegistry = own === 'settings' && classStem(rest[0]) === 'registry';
			if (own && own !== 'hotstrings' && !hotstringRegistry) return place(own, 'engine', rest);
			// The rest of keymap is the macOS hotstring expander: a sub-module of
			// hotstrings, kept apart from modules/hotstrings so the two never meet.
			return place('hotstrings', 'engine', ['expander', ...rest]);
		}
		if (segment === 'dynamic_hotstrings' && !isFile)
			return place('hotstrings', 'engine', ['dynamic', ...rest]);
		// The Linux auto-click and OCR capture actions sit loose in modules/,
		// the last files keeping that folder alive; their macOS counterparts are
		// shortcut actions under shortcuts/engine/actions/. Named here, not in
		// LOGIC_FEATURES, which would move the shared engines of the same stems
		// again; actions/ keeps them off shortcuts.engine.ocr_capture, the
		// shared engine's module name.
		if (isFile && /^(auto_click|ocr_capture)\.lua$/.test(segment))
			return place('shortcuts', 'engine', ['actions', segment]);
		const hit = rootOf(LOGIC_FEATURES, segment, isFile);
		if (!hit || !hit.root) return rel;
		// A flat module file is the feature's entry point and stays at its root.
		if (isFile && ALIASES[classStem(segment)]) return `${hit.root}/${segment}`;
		// Inside a feature module, a file whose name says it binds the OS goes
		// to the feature's adapters/, the rest to its engine/.
		const leaf = parts[parts.length - 1];
		const sub = OS_BINDING.test(classStem(leaf)) ? 'adapters' : 'engine';
		return place(hit.root, sub, keep(hit));
	}
	if (layer === 'infra' || layer === 'adapters' || layer === 'platform') {
		const sub = layer === 'infra' ? 'engine' : 'adapters';
		if (layer === 'platform' && !isFile) {
			if (segment === 'remap') {
				const leaf = rest[rest.length - 1];
				const stem = classStem(leaf);
				if (rest.length === 1 && /^tap_hold/.test(stem)) return place('tap_hold', 'engine', rest);
				if (rest[0] === 'data') return place('keyboard', 'data', rest.slice(1));
				if (
					rest.length === 1 &&
					/^(runtime_|ke_|lease_|deploy_pacing|managed_rule|token_reuse|guardian)/.test(stem)
				)
					return place('keyboard', 'adapters', rest);
				return place('keyboard', 'engine', rest);
			}
			if (segment === 'network') return place('core/network', 'adapters', rest);
			if (segment === 'tray') return place('tray', 'adapters', rest);
		}
		const table = layer === 'infra' ? LOGIC_FEATURES : ADAPTER_FEATURES;
		// A file no table places (mostly cross-port tests such as the adapter
		// compliance suite) goes to the layer's default domain, never back to a
		// layer folder that no longer exists.
		const hit = rootOf(table, segment, isFile) ||
			rootOf(layer === 'infra' ? ADAPTER_FEATURES : LOGIC_FEATURES, segment, isFile) || {
				root: layer === 'infra' ? 'core/lifecycle' : 'platform/system',
				absorb: false
			};
		return place(hit.root, sub, keep(hit));
	}
	if (layer === 'ui') {
		const stem = isFile ? classStem(segment) : segment;
		const root =
			classify(UI_FEATURES, stem) || (ALIASES[stem] && !isFile ? ALIASES[stem] : null) || 'core/ui';
		const absorbed = !isFile && ALIASES[stem] === root && SYNONYMS.has(stem);
		// The tray menu's builder stays in menu/; each feature's own section of
		// the menu moves to that feature's ui/menu/, beside its other windows.
		if (absorbed && root === 'menu' && rest[0] === 'menu_llm')
			return place('ai', 'ui', ['menu', ...rest.slice(1)]);
		if (absorbed && root === 'menu' && rest.length === 1) {
			const section = classStem(rest[0]).replace(/^menu_/, '');
			const owner = MENU_SECTIONS.find(([, re]) => re.test(section));
			if (owner) return place(owner[0], 'ui', ['menu', rest[0]]);
		}
		return place(root, 'ui', isFile || absorbed ? (isFile ? [segment] : rest) : [segment, ...rest]);
	}
	if (layer === 'native') {
		if (segment === 'keyboard_layout') return ['layouts', 'native', ...parts.slice(1)].join('/');
		if (segment === 'archive_output') return ['updater', 'native', ...parts.slice(1)].join('/');
		if (segment === 'nav_event_owner') return ['platform', 'native', ...parts.slice(1)].join('/');
		// The C# the Windows build compiles into the workers' assemblies is one
		// build input: it keeps its folder and moves with the flat native
		// sources beside it, in the step that already numbers them.
		if (segment === 'script_assemblies') return place('shortcuts', 'native', parts.slice(1));
		if (isFile) return place('shortcuts', 'native', [segment]);
	}
	if (layer === 'data' && isFile) {
		const stem = classStem(segment);
		const root =
			classify(
				[
					['diagnostics', /^field_/],
					['onboarding', /^privacy_panes/],
					['ai', /^generate_models/]
				],
				stem
			) || 'settings';
		return place(root, 'data', [segment]);
	}
	return rel;
}

/** Applies the second-level split of the folder a file sits directly in. */
function applySplits(rel) {
	const parts = rel.split('/');
	const name = parts[parts.length - 1];
	const folder = parts.slice(0, -1).join('/');
	const split = SPLITS[folder];
	if (!split || /^(README\.md|init\.(lua|ahk)|_index\.ahk)$/.test(name)) return rel;
	if (split.keep && split.keep.test(name)) return rel;
	const sub = classify(split.table, classStem(name, split.strip));
	return sub ? applySplits(`${folder}/${sub}/${name}`) : rel;
}

/**
 * True when a path already has the target shape: a feature folder, a
 * core/<domain> or platform/<domain> folder, or (in _shared) the folders that
 * keep their place. Today's homonyms are told apart: _shared/tap_hold/data/ held
 * flat data files, _shared/core/ held config_schema/ and domain/, and the
 * drivers' platform/ held remap/, network/, tray/ and flat files.
 */
function isTargetShaped(tree, parts) {
	let p = parts;
	if (p[0] === 'tests') {
		if (tree === '_shared')
			return ['lua', 'corpus', 'fixtures', 'conformance'].includes(p[1]) && p[1] !== 'lua'
				? true
				: p[1] === 'lua' && p.length > 3;
		if (!/^(unit|meta|integration|contract|e2e|fixtures|support|hardware)$/.test(p[1] || ''))
			return false;
		p = p.slice(2);
	}
	const [first, second] = p;
	if (p.length < 2) return false;
	if (first === 'core') {
		if (tree === '_shared' && (second === 'ports' || second === 'features.json')) return true;
		return CORE_DOMAINS.includes(second) && p.length > 2;
	}
	if (first === 'platform') return PLATFORM_DOMAINS.includes(second) && p.length > 2;
	if (!FEATURES.includes(first)) return false;
	if (tree === '_shared' && first === 'tap_hold' && p.length === 2) return false;
	return true;
}

/**
 * Maps one tree-relative path ("linux/core/logger/engine/sink.lua") to its target,
 * before the singleton pass.
 */
function mapPath(treeRel) {
	const [tree, ...restParts] = treeRel.split('/');
	const rest = restParts.join('/');
	// Already in the target tree: the rules are idempotent, so a step
	// recomputed after its predecessors have landed moves nothing twice.
	if (isTargetShaped(tree, restParts)) return treeRel;
	if (tree === '_shared') return `_shared/${mapShared(rest)}`;
	if (!DRIVERS.includes(tree)) return treeRel;

	// Linux-only folders folded into their roots (see OS_SPECIFIC).
	if (tree === 'linux' && rest.startsWith('desktop_focus/')) return `linux/platform/${rest}`;
	if (tree === 'linux' && rest.startsWith('bin/')) return `linux/install/${rest.slice(4)}`;
	if (tree === 'macos' && rest.startsWith('apps/')) return `macos/apps/bundled/${rest.slice(5)}`;

	const test = rest.match(/^tests\/(unit|meta|integration|contract|e2e)\/(.+)$/);
	if (test) return `${tree}/tests/${test[1]}/${mapCode(test[2], tree)}`;
	// Support and fixture folders that mirror a code layer follow that layer.
	const mirrored = rest.match(
		/^tests\/(fixtures|support)\/((?:infra|adapters|modules|platform|ui)\/.+)$/
	);
	if (mirrored) return `${tree}/tests/${mirrored[1]}/${mapCode(mirrored[2], tree)}`;
	const data = rest.match(/^tests\/(fixtures|support|hardware)\/([^/]+)$/);
	if (data) {
		const feature = classify(TEST_DATA_FEATURES, classStem(data[2]));
		return feature ? `${tree}/tests/${data[1]}/${feature}/${data[2]}` : treeRel;
	}
	if (rest.startsWith('tests/')) return treeRel;
	return `${tree}/${mapCode(rest, tree)}`;
}

/** _shared: the same feature roots; Lua under engine/, pages under ui/, data under data/. */
function mapShared(rest) {
	const parts = rest.split('/');
	const [root, segment] = parts;
	const isFile = parts.length === 2;
	const tail = parts.slice(2);
	if (root === 'lua') {
		if (segment === 'test') {
			const leaf = parts[2];
			if (parts.length !== 3) return ['tests', 'lua', ...parts.slice(2)].join('/');
			const f =
				classify(TEST_DATA_FEATURES, classStem(leaf)) || classify(LOGIC_FEATURES, classStem(leaf));
			return ['tests', 'lua', ...(f ? [f.replace(/\//g, '_')] : []), leaf].join('/');
		}
		if (segment === 'test_support' || segment === 'tests') return rest;
		if (segment === 'keymap' && !isFile) return place('layouts', 'engine', tail);
		// The same sub-module names the drivers use for these.
		if (segment === 'dynamic_hotstrings' && !isFile)
			return place('hotstrings', 'engine', ['dynamic', ...tail]);
		if (segment === 'hotstring_engine' && !isFile)
			return place('hotstrings', 'engine', ['matcher', ...tail]);
		const hit =
			rootOf(LOGIC_FEATURES, segment, isFile) ||
			(isFile ? null : rootOf(LOGIC_FEATURES, segment, true));
		if (!hit) return rest;
		const kept = isFile ? [segment] : hit.absorb ? tail : [segment, ...tail];
		return place(hit.root, 'engine', kept);
	}
	// _shared/ui/ is the webview document root: hosts build _shared/ui/<page>
	// at runtime, pages import ../dom_utils.js, and the WebViews are allowed
	// to read that one tree. It keeps its place (decided by the coordinator on
	// 2026-11-11, to review by the maintainer); its page names already name
	// their feature.
	if (root === 'ui') return rest;
	// The hotstring catalogue is read as a directory tree (every pack under it
	// loads), so it keeps a folder of its own instead of absorbing the
	// feature's data folder, where personal_info/ and autocorrection/ land.
	if (root === 'modules' && segment === 'hotstrings' && !isFile)
		return place('hotstrings', 'data', ['catalogue', ...tail]);
	if (root === 'modules' || root === 'data') {
		const stem = isFile ? classStem(segment) : segment;
		const feature = classify(DATA_FEATURES, stem);
		if (!feature) return rest;
		// modules/<feature>/ is the feature's data folder and dissolves into it;
		// a data/<folder>/ beside it keeps a name, so the two never meet.
		const absorbed =
			root === 'modules' && !isFile && ALIASES[segment] === feature && SYNONYMS.has(segment);
		const named = root === 'data' && segment === 'hotstrings' ? 'autocorrection' : segment;
		return place(feature, 'data', isFile || !absorbed ? [named, ...tail] : tail);
	}
	if (root === 'core') {
		if (segment === 'config_schema') return place('settings', 'data', ['config_schema', ...tail]);
		if (segment === 'domain') return place('core/text', 'data', ['domain', ...tail]);
		return rest; // core/ports and core/features.json keep their place
	}
	if (root === 'keymap') return place('layouts', 'data', [segment]);
	if (root === 'tap_hold') return place('tap_hold', 'data', parts.slice(1));
	if (root === 'ahk')
		return segment === 'tap_hold'
			? place('tap_hold', 'engine', tail)
			: place('settings', 'engine', [segment]);
	if (root === 'assets') return place('tray', 'data', [segment]);
	if (root === 'python')
		return place(/^network_proxy/.test(segment) ? 'core/network' : 'ai', 'adapters', [
			'python',
			segment
		]);
	if (root === 'go') return place('core/network', 'native', ['go', ...parts.slice(1)]);
	if (root === 'native') return place('core/network', 'native', parts.slice(2));
	return rest;
}

// ──────────────────────────────────────────────────────────────────────────────
// Module names built at runtime
// ──────────────────────────────────────────────────────────────────────────────

// A Lua module name completed at runtime ("modules.llm." .. name) cannot be
// found by a token scan. Each such site is listed with the names it builds,
// so the plan can prove the new prefix reaches every one of them, and the
// applier rewrites the prefix in that file only.
const RUNTIME_PREFIXES = Tables.runtimePrefixes;
// A runtime-built name whose modules land under different prefixes: the site
// is rewritten by a literal edit, and the plan checks that each old module
// name reaches the new one the edit spells.
const RUNTIME_EDITS = Tables.runtimeEdits;

/** The old module names a runtime site builds: they keep their file names. */
function pinnedModules() {
	const out = new Set();
	// By old module name, and by file stem in its tree, so a step recomputed
	// after the move (where the old name is gone) keeps the pin.
	for (const r of RUNTIME_PREFIXES)
		for (const n of r.names)
			out.add(`${r.file.split('/')[0]}|${r.old}${n}`).add(`${r.file.split('/')[0]}|stem:${n}`);
	for (const e of RUNTIME_EDITS) for (const [tree, old] of e.expect) out.add(`${tree}|${old}`);
	return out;
}

// ──────────────────────────────────────────────────────────────────────────────
// Prefix renames (decided by the maintainer on 2026-11-11)
// ──────────────────────────────────────────────────────────────────────────────

// Names a file keeps whatever prefix it carries: an entry point a loader looks
// for by name, or a name too short to say anything once stripped.
const RESERVED_STEMS = new Set(Tables.reservedStems);

// Only source files are renamed: data files, pages and assets are read by name.
const RENAMED_EXTENSIONS = new Set(Tables.renamedExtensions);

/** The singular a feature name has as a file prefix (layouts → layout_). */
function singular(name) {
	return name.endsWith('s') ? name.slice(0, -1) : name;
}

/**
 * The prefixes a file's name may repeat once it sits in its feature folder:
 * the feature (and its singular), every old folder name that is a synonym
 * of that feature (keystats, llm, …), and each folder between the feature
 * and the file. A prefix whose folder was folded away stays: menu_x.lua that
 * lands directly in <feature>/ui/ keeps saying it is a menu section.
 * @param {string} oldRel Path relative to its tree today.
 * @param {string} newRel Path relative to its tree after the move.
 */
function redundantPrefixes(oldRel, newRel) {
	const target = newRel.split('/');
	const isTest = target[0] === 'tests';
	const inner = isTest ? target.slice(2) : target;
	// Only files inside a feature, core/<domain> or platform/<domain> folder.
	const cross = ['core', 'platform'].includes(inner[0]);
	if (inner.length < (cross ? 3 : 2) || (!cross && !FEATURES.includes(inner[0]))) return [];
	const root = cross ? inner.slice(0, 2).join('/') : inner[0];
	const out = new Set();
	const last = root.split('/').pop();
	out.add(last).add(singular(last));
	for (const [alias, value] of Object.entries(ALIASES))
		if (value === root && SYNONYMS.has(alias)) out.add(alias).add(singular(alias));
	for (const folder of inner.slice(root.split('/').length, -1)) {
		if (!SUBS.includes(folder)) out.add(folder).add(singular(folder));
	}
	return [...out].filter((p) => p.length >= 2).sort((a, b) => b.length - a.length);
}

/**
 * The name a moved source file takes: its leading redundant prefixes
 * stripped (keystats_walker.ahk in metrics/engine/walker/ → walker.ahk), as
 * long as something meaningful remains. A test keeps its test_ marker. The
 * caller keeps the old name when the new one is not unique in its folder.
 * @returns {string} The file name, unchanged when nothing applies.
 */
function strippedName(oldRel, newRel) {
	const name = newRel.split('/').pop();
	const ext = name.slice(name.lastIndexOf('.'));
	if (!RENAMED_EXTENSIONS.has(ext) || /(^|\/)(_generated|vendor|data)\//.test(newRel)) return name;
	let stem = name.slice(0, -ext.length);
	const marker = (stem.match(/^(test_|run_)/) || [''])[0];
	stem = stem.slice(marker.length);
	const prefixes = redundantPrefixes(oldRel, newRel);
	for (let changed = true; changed; ) {
		changed = false;
		for (const p of prefixes) {
			if (!stem.startsWith(`${p}_`)) continue;
			const rest = stem.slice(p.length + 1);
			if (rest.length < 2 || /^\d/.test(rest) || RESERVED_STEMS.has(rest)) continue;
			stem = rest;
			changed = true;
			break;
		}
	}
	return `${marker}${stem}${ext}`;
}

module.exports = {
	FEATURES,
	PLATFORM_DOMAINS,
	SUBS,
	ALIASES,
	OS_SPECIFIC,
	SPLITS,
	strippedName,
	RUNTIME_PREFIXES,
	RUNTIME_EDITS,
	pinnedModules,
	mapPath
};
