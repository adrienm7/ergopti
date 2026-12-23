// apps/site/src/web/routes/ergoptia/site-data.server.js

/**
 * ==============================================================================
 * MODULE: Ergoptia Pages — Build-Time Data Loader
 * DESCRIPTION:
 * Parses the REAL driver data files under apps/ergoptia/src/_shared/ at build
 * time and exposes compact summaries to the Ergoptia pages; each sub-page's
 * +page.server.js takes only the summaries its sections show. Nothing on the page is
 * hand-maintained: add a model, a provider, a profile or a hotstring to the
 * driver and the page refreshes itself on the next deploy.
 *
 * FEATURES & RATIONALE:
 * 1. Single Source of Truth: the drivers read these same JSON/TOML files at
 *    boot, so the page can never drift from what users actually install.
 * 2. Build-Time Only: the raw catalogs weigh hundreds of KB; parsing them here
 *    keeps the client bundle small — only trimmed summaries are serialized.
 * ==============================================================================
 */

import { readFileSync, readdirSync } from 'node:fs';
import { resolve } from 'node:path';
import { parse as parseToml } from 'smol-toml';
import siteEnglish from '#lib/i18n/locales/en.json' with { type: 'json' };
import siteFrench from '#lib/i18n/locales/fr.json' with { type: 'json' };
import { aiModelCount } from '#lib/server/ai-catalogue.server.js';
import { readJson, readLocale, repoPaths } from '#lib/server/driver-files.server.js';
import { HOTSTRINGS_ROOT } from '#lib/server/hotstring-catalogue.server.js';

// Repo-rooted paths (process.cwd() is the repo root at build time).
const SHARED_ROOT = resolve(process.cwd(), 'apps/ergoptia/src/_shared');
// The Ergopti layout extension carries the hotstrings written for its key
// positions (SFB reduction, rolls, repeat corrections), bound to their
// historical categories by its manifest; every driver ships it installed.
const ERGOPTI_EXTENSION_ROOT = repoPaths.abs('layouts.registry', 'ergopti');
const UI_ROOT = resolve(SHARED_ROOT, 'ui');
const LOCALES_ROOT = resolve(SHARED_ROOT, 'core/i18n/data/locales');
// Canonical language display order — single source shared with the drivers.
const LOCALE_ORDER_PATH = resolve(SHARED_ROOT, 'core/i18n/data/locale_order.json');
// What the site generates from the drivers and the manifests.
const SITE_CONTENT = repoPaths.abs('site', 'content/data/_generated/site_content.json');
const LOCALE_NAMES_PATH = resolve(SHARED_ROOT, 'core/i18n/data/locale_names.json');

// ================================================
// ================================================
// ======= 3/ Hotstrings — Measured Counts ========
// ================================================
// ================================================

/**
 * Count the shipped hotstring entries per category by parsing the same TOML
 * files both drivers load at boot. An entry is any trigger mapped to a table
 * containing an "output" key inside a [[section]] array.
 * @returns {{categories: Array<{id: string, label: string, labelEn: string, count: number, color: string, delaySec: number}>, total: number}}
 */
function loadHotstringCategories() {
	const index = parseToml(readFileSync(resolve(HOTSTRINGS_ROOT, '_index.toml'), 'utf-8'));
	const defaults = parseToml(readFileSync(resolve(HOTSTRINGS_ROOT, 'defaults.toml'), 'utf-8'));
	const fallbackColor = defaults.colors?.global_default ?? '#1e88e5';
	const order = index.menu?.categories_order ?? [];

	// Language packs (e.g. french/autocorrection.toml) extend the category their
	// file is named after, so the page counts them with it.
	const languages = index.languages?.order ?? [];
	const countEntries = (doc) => {
		let n = 0;
		for (const [key, value] of Object.entries(doc)) {
			if (key === '_meta' || !Array.isArray(value)) continue;
			for (const table of value) {
				for (const entry of Object.values(table)) {
					if (entry && typeof entry === 'object' && 'output' in entry) n++;
				}
			}
		}
		return n;
	};

	// Where each bound category or section lives in the Ergopti extension.
	const bindings =
		parseToml(readFileSync(resolve(ERGOPTI_EXTENSION_ROOT, 'manifest.toml'), 'utf-8')).extension
			?.hotstring_bindings ?? {};
	const readBound = (stem) =>
		parseToml(readFileSync(resolve(ERGOPTI_EXTENSION_ROOT, 'hotstrings', `${stem}.toml`), 'utf-8'));
	const wholeBound = Object.entries(bindings)
		.filter(([, binding]) => binding.sections === undefined)
		.map(([stem, binding]) => ({ id: binding.category, stem }));
	const sectionBound = Object.entries(bindings).filter(
		([, binding]) => binding.sections !== undefined
	);

	const categories = [...order, ...wholeBound.map((bound) => bound.id)].map((id) => {
		const bound = wholeBound.find((candidate) => candidate.id === id);
		const doc = bound
			? readBound(bound.stem)
			: parseToml(readFileSync(resolve(HOTSTRINGS_ROOT, `${id}.toml`), 'utf-8'));
		let count = countEntries(doc);
		for (const [stem, binding] of sectionBound) {
			if (binding.category === id) count += countEntries(readBound(stem));
		}
		for (const lang of languages) {
			if (!(index.languages[lang]?.categories_order ?? []).includes(id)) continue;
			count += countEntries(
				parseToml(readFileSync(resolve(HOTSTRINGS_ROOT, lang, `${id}.toml`), 'utf-8'))
			);
		}
		const meta = doc._meta ?? {};
		return {
			id,
			label: meta.description?.fr ?? id,
			labelEn: meta.description?.en ?? id,
			count,
			color: meta.color ?? fallbackColor,
			delaySec: meta.delay ?? defaults.delays?.default_sec ?? 0.75
		};
	});

	return { categories, total: categories.reduce((s, c) => s + c.count, 0) };
}

// ==============================================
// ==============================================
// ======= 4/ Locales — Native Names ============
// ==============================================
// ==============================================

/**
 * List the UI locales shipped with the drivers — flags and native names come
 * from the shared canonical locale_names.json table, cross-checked
 * against the locale JSON files actually present. Sorted the way the driver
 * menus present them: Latin-script names alphabetically first, non-Latin
 * scripts at the bottom. Fully automated: a locale added to the driver
 * appears here on the next deploy.
 * @returns {Array<{code: string, name: string, flag: string}>}
 */
function loadLocales() {
	const available = new Set(
		readdirSync(LOCALES_ROOT)
			.filter((f) => f.endsWith('.json'))
			.map((f) => f.replace(/\.json$/, ''))
	);

	// Read the same native names and flags used to generate every driver table.
	const known = new Map(Object.entries(readJson(LOCALE_NAMES_PATH).locales));

	const locales = [...available].map((code) => {
		const entry = known.get(code);
		let name = entry?.name ?? code.toUpperCase();
		if (!entry) {
			try {
				const display = new Intl.DisplayNames([code], { type: 'language' });
				name = display.of(code) ?? name;
				name = name.charAt(0).toUpperCase() + name.slice(1);
			} catch (_) {
				/* Unknown code — the uppercase code is a readable fallback. */
			}
		}
		return { code, name, flag: entry?.flag ?? '' };
	});

	// Single source of truth for row order: _shared/core/i18n/data/locale_order.json,
	// read the same way by the Linux driver and pinned by the macOS/Windows
	// tables. Codes absent from it (shouldn't happen — a parity test enforces
	// coverage) fall to the end alphabetically, so a new locale still appears.
	const order = readJson(LOCALE_ORDER_PATH).order;
	const rank = (code) => {
		const i = order.indexOf(code);
		return i === -1 ? order.length : i;
	};
	return locales.sort((a, b) => rank(a.code) - rank(b.code) || a.code.localeCompare(b.code));
}

// ==================================================
// ==================================================
// ======= 5/ Gestures — Shared Action Catalog ======
// ==================================================
// ==================================================

const ACTIONS_ROOT = resolve(SHARED_ROOT, 'shortcuts/data/actions');

/**
 * Load the shared action catalog (the single source of truth each driver's
 * generated _generated/action_catalogue.* is built from, by
 * tools/codegen/codegen-action-catalogue.cjs), grouped like the picker:
 * sg_order.items uses "#key" for group headers, "##key" for sub-headers and
 * "--" for separators. Headers resolve through the same locale keys the
 * picker uses. Axis actions form a final dedicated group.
 * @returns {Array<{title: string, titleEn: string, sections: Array<{title: string, titleEn: string, actions: Array<{id: string, label: string, labelEn: string, platform: string, axis: boolean}>}>}>}
 */
function loadActionGroups() {
	// The file carries a (doubled) UTF-8 BOM that smol-toml rejects.
	const raw = readFileSync(resolve(ACTIONS_ROOT, 'actions.toml'), 'utf-8').replace(/^﻿+/, '');
	const doc = parseToml(raw);
	const fr = readLocale('fr');
	const en = readLocale('en');
	// Locale values keep the picker's leading "#" formatting marker — strip it.
	const header = (catalog, key) =>
		(catalog[`sg_actions.sg_order.header.${key}`] ?? key).replace(/^#+\s*/, '');
	const headerLabel = (key) => ({ title: header(fr, key), titleEn: header(en, key) });
	const action = (id, def, group, axis) => ({
		id,
		label: fr[`${group}.${id}`] ?? id,
		labelEn: en[`${group}.${id}`] ?? id,
		platform: def?.platform ?? 'all',
		axis
	});

	const groups = [];
	let currentGroup = null;
	let currentSection = null;
	for (const item of doc.sg_order?.items ?? []) {
		if (item === '--' || item === 'none') continue;
		if (item.startsWith('##')) {
			currentSection = { ...headerLabel(item.slice(2)), actions: [] };
			currentGroup?.sections.push(currentSection);
		} else if (item.startsWith('#')) {
			currentGroup = { ...headerLabel(item.slice(1)), sections: [] };
			currentSection = null;
			groups.push(currentGroup);
		} else if (doc.sg_actions?.[item] && !doc.sg_actions[item].is_header) {
			if (!currentSection) {
				currentSection = { title: '', titleEn: '', actions: [] };
				currentGroup?.sections.push(currentSection);
			}
			currentSection.actions.push(action(item, doc.sg_actions[item], 'sg_actions', false));
		}
	}

	const axisActions = Object.entries(doc.ax_actions ?? {}).map(([id, def]) =>
		action(id, def, 'ax_actions', true)
	);
	if (axisActions.length > 0) {
		groups.push({
			title: 'Axes continus',
			titleEn: 'Continuous axes',
			sections: [{ title: '', titleEn: '', actions: axisActions }]
		});
	}
	return groups;
}

// ====================================================
// ====================================================
// ======= 6/ macOS Bundled Apps — Descriptions =======
// ====================================================
// ====================================================

const MACOS_APPS_ROOT = resolve(process.cwd(), 'apps/ergoptia/src/macos/apps');

/**
 * Extract the value of a top-level plist string key.
 * @param {string} xml
 * @param {string} key
 * @returns {string}
 */
function plistString(xml, key) {
	const m = xml.match(new RegExp(`<key>${key}</key>\\s*<string>([^<]*)</string>`));
	return m ? m[1] : '';
}

/**
 * List the extra .app bundles shipped with the macOS driver, with the pitch
 * each bundle carries in its own Info.plist (ErgoptiDescription dict) and its
 * icon inlined as SVG (the bundles ship a web-friendly AppIcon.svg).
 * Fully automated: drop a described .app into macos/apps/ and it appears on
 * the page at the next deploy.
 * @returns {Array<{id: string, name: string, description: string, descriptionEn: string, icon: string|null}>}
 */
function loadMacosApps() {
	return readdirSync(MACOS_APPS_ROOT, { withFileTypes: true })
		.filter((e) => e.isDirectory() && e.name.endsWith('.app'))
		.map((e) => {
			const xml = readFileSync(resolve(MACOS_APPS_ROOT, e.name, 'Contents/Info.plist'), 'utf-8');
			const descBlock = xml.match(/<key>ErgoptiDescription<\/key>\s*<dict>([\s\S]*?)<\/dict>/)?.[1];
			// Inline the bundle's own icon; small hand-authored SVGs, so this
			// stays cheap and needs no extra asset request or URL-encoding of
			// the space-containing .app path.
			let icon = null;
			try {
				icon = readFileSync(
					resolve(MACOS_APPS_ROOT, e.name, 'Contents/Resources/AppIcon.svg'),
					'utf-8'
				).replace(/<\?xml[^>]*\?>\s*/, '');
			} catch (_) {
				/* No SVG icon shipped — the card falls back to a monogram. */
			}
			return {
				id: e.name.replace(/\.app$/, ''),
				name: plistString(xml, 'CFBundleDisplayName') || plistString(xml, 'CFBundleName') || e.name,
				description: descBlock ? plistString(descBlock, 'fr') : '',
				descriptionEn: descBlock ? plistString(descBlock, 'en') : '',
				icon
			};
		})
		.sort((a, b) => a.name.localeCompare(b.name, 'fr'));
}

// ==========================================
// ==========================================
// ======= 7/ Driver UI — Webviews ==========
// ==========================================
// ==========================================

/**
 * List the shared webview apps shipped with the drivers, with the window
 * geometry the drivers themselves use (apps.manifest.json — read by the
 * macOS, Windows and Linux hosts). These are the same HTML/JS bundles the
 * drivers open in native windows — and since they live under static/, the
 * site serves them as-is at /ergopti_plus/_shared/ui/<id>/.
 * @returns {Array<{id: string, width: number, height: number}>}
 */
function loadWebviews() {
	const manifest = readJson(resolve(UI_ROOT, 'apps.manifest.json'));
	const dirs = readdirSync(UI_ROOT, { withFileTypes: true })
		.filter((e) => e.isDirectory())
		.map((e) => e.name)
		.sort();
	return dirs.map((id) => {
		const geo = manifest.apps?.[id] ?? {};
		return { id, width: geo.width ?? 800, height: geo.height ?? 600 };
	});
}

// ===============================
// ===============================
// ======= 8/ Page Load ==========
// ===============================
// ===============================

/**
 * SvelteKit build-time load — every number the page displays is measured
 * here from the driver's own data files.
 * @returns {object}
 */
/** Window geometry and ids of the embedded driver frames, shared by several sub-pages. */
function frames() {
	return { webviews: loadWebviews() };
}

/** Overview: the key figures of the KPI strip. */
export function overviewData() {
	return {
		hotstringTotal: loadHotstringCategories().total,
		aiTotalModels: aiModelCount(),
		localesCount: loadLocales().length
	};
}

/** The catalogue's categories and their total, for the promotional film. */
export function hotstringsData() {
	const hotstrings = loadHotstringCategories();
	return {
		hotstringCategories: hotstrings.categories,
		hotstringTotal: hotstrings.total
	};
}

/** Features sub-page: the dispatchable actions and the metrics frames. */
export function featuresData() {
	return { actionGroups: loadActionGroups(), ...frames() };
}

/** Installation sub-page: the bundled macOS apps of the platform list. */
export function installationData() {
	const { status } = readJson(SITE_CONTENT).platforms.linux;
	return {
		macosApps: loadMacosApps(),
		linuxStage: status && { fr: siteFrench.stages[status], en: siteEnglish.stages[status] }
	};
}
