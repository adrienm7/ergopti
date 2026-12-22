// apps/site/src/web/routes/ergoptia/site-data.server.js

/**
 * ==============================================================================
 * MODULE: Ergoptia Pages — Build-Time Data Loader
 * DESCRIPTION:
 * Parses the REAL driver data files under apps/ergoptia/_shared/ at build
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
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { parse as parseToml } from 'smol-toml';

// Repo-rooted paths (process.cwd() is the repo root at build time).
const SHARED_ROOT = resolve(process.cwd(), 'apps/ergoptia/_shared');
const LLM_ROOT = resolve(SHARED_ROOT, 'ai/data');
const HOTSTRINGS_ROOT = resolve(SHARED_ROOT, 'hotstrings/data/catalogue');
// The Ergopti layout extension carries the hotstrings written for its key
// positions (SFB reduction, rolls, repeat corrections), bound to their
// historical categories by its manifest; every driver ships it installed.
// Resolved from the repository root's package.json, whose imports declare #paths:
// this file's own package (apps/site) does not, so a Node script that imports it
// directly (the video's data step) would fail where the built site succeeds.
const repoPaths = createRequire(resolve(process.cwd(), 'package.json'))('#paths');
const ERGOPTI_EXTENSION_ROOT = repoPaths.abs('layouts.registry', 'ergopti');
const UI_ROOT = resolve(SHARED_ROOT, 'ui');
const LOCALES_ROOT = resolve(SHARED_ROOT, 'core/i18n/data/locales');
// Canonical language display order — single source shared with the drivers.
const LOCALE_ORDER_PATH = resolve(SHARED_ROOT, 'core/i18n/data/locale_order.json');
const LOCALE_NAMES_PATH = resolve(SHARED_ROOT, 'core/i18n/data/locale_names.json');
// The products manifest's resolver, loaded by Node itself: the driver catalogues
// name the products through {@app}, {@layout}... placeholders.
const products = createRequire(import.meta.url)(resolve(process.cwd(), 'tools/lib/products.cjs'));

/**
 * Read and parse a JSON file, failing the build loudly on malformed input.
 * @param {string} path - Absolute path of the JSON file.
 * @returns {any} The parsed document.
 */
function readJson(path) {
	return JSON.parse(readFileSync(path, 'utf-8'));
}

/**
 * Read one driver locale catalogue with its product names filled, as the
 * drivers read it ({@app}, {@layout}... from manifest/products.json).
 * @param {string} code - Locale code.
 * @returns {Record<string, unknown>} The filled catalogue.
 */
function readLocale(code) {
	return products.fillCatalogue(readJson(resolve(LOCALES_ROOT, `${code}.json`)));
}

// =========================================
// =========================================
// ======= 1/ LLM — Model Catalog ==========
// =========================================
// =========================================

/**
 * Parse a parameter count string like "30.53B", "350M" or "1.2B" into a
 * numeric value expressed in billions. Returns 0 for malformed inputs.
 * @param {unknown} raw
 * @returns {number}
 */
function parseParams(raw) {
	if (typeof raw !== 'string' || raw === '') return 0;
	const m = raw.match(/([\d.]+)\s*([BMK]?)/i);
	if (!m) return 0;
	const value = parseFloat(m[1]);
	const unit = (m[2] || 'B').toUpperCase();
	if (unit === 'B') return value;
	if (unit === 'M') return value / 1000;
	if (unit === 'K') return value / 1_000_000;
	return value;
}

/**
 * Format a B-value back to a human-readable label.
 * @param {number} b
 * @returns {string}
 */
function fmtParams(b) {
	if (b < 1) return `${Math.round(b * 1000)} M`;
	if (b >= 10) return `${Math.round(b)} B`;
	return `${b.toFixed(1).replace('.0', '')} B`;
}

/**
 * Summarize the local-model catalog (models.json) per provider.
 * @returns {{providers: Array<object>, totals: {providers: number, models: number, families: number}, range: {min: string, max: string}}}
 */
function loadModelCatalog() {
	const catalog = readJson(resolve(LLM_ROOT, 'models.json'));
	let globalMin = Infinity;
	let globalMax = 0;

	const providers = catalog
		.map((provider) => {
			let modelCount = 0;
			let min = Infinity;
			let max = 0;
			const familyLabels = [];
			for (const family of provider.families ?? []) {
				familyLabels.push(family.label);
				for (const model of family.models ?? []) {
					modelCount++;
					const v = parseParams(model.parameters?.total);
					if (v > 0) {
						if (v < min) min = v;
						if (v > max) max = v;
						if (v < globalMin) globalMin = v;
						if (v > globalMax) globalMax = v;
					}
				}
			}
			return {
				name: provider.label,
				modelCount,
				familyCount: familyLabels.length,
				families: familyLabels.join(', '),
				range: min === Infinity ? null : `${fmtParams(min)} → ${fmtParams(max)}`
			};
		})
		.sort((a, b) => b.modelCount - a.modelCount);

	return {
		providers,
		totals: {
			providers: providers.length,
			models: providers.reduce((s, p) => s + p.modelCount, 0),
			families: providers.reduce((s, p) => s + p.familyCount, 0)
		},
		range: { min: fmtParams(globalMin), max: fmtParams(globalMax) }
	};
}

// ==================================================
// ==================================================
// ======= 2/ LLM — Providers and Profiles ==========
// ==================================================
// ==================================================

/**
 * Load the remote API provider list, in the driver's canonical order.
 * The drivers load this same file at boot, so the page can never lag.
 * @returns {Array<{id: string, label: string, defaultModel: string}>}
 */
function loadApiProviders() {
	const doc = readJson(resolve(LLM_ROOT, 'api_providers.json'));
	return (doc.provider_order ?? [])
		.map((id) => {
			const p = doc.providers?.[id];
			if (!p) return null;
			return { id, label: p.label, defaultModel: p.default_model || '' };
		})
		.filter(Boolean);
}

/**
 * Load the prompt profiles joined with their French and English display
 * labels, exactly as the drivers do (profiles.json + locales key
 * "llm.profile.<id>.label").
 * @returns {Array<{id: string, label: string, labelEn: string, batch: boolean}>}
 */
function loadProfiles() {
	const profiles = readJson(resolve(LLM_ROOT, 'profiles.json'));
	const fr = readLocale('fr');
	const en = readLocale('en');
	return profiles.map((p) => ({
		id: p.id,
		label: fr[`llm.profile.${p.id}.label`] ?? p.id,
		labelEn: en[`llm.profile.${p.id}.label`] ?? p.id,
		batch: Boolean(p.batch)
	}));
}

/**
 * Load the cross-driver LLM defaults that the page quotes (debounce, number
 * of predictions, context length, local server ports).
 * @returns {object}
 */
function loadLlmDefaults() {
	const defaults = readJson(resolve(LLM_ROOT, 'defaults.json'));
	const mlx = readJson(resolve(LLM_ROOT, 'mlx_server.json'));
	return {
		debounceMs: defaults.llm_debounce_ms,
		numPredictions: defaults.llm_num_predictions,
		contextLength: defaults.llm_context_length,
		ollamaPort: defaults.llm_ollama_port,
		mlxPort: mlx.port
	};
}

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

/**
 * Every entry of one catalogue file the drivers load, section by section.
 * Sections follow the file's sections_order; an order name with no table in
 * the file is bound elsewhere (the Ergopti extension), so it is skipped, while
 * a table the order omits fails the build rather than vanishing from the page.
 * @param {string} file - Path under the catalogue folder.
 * @param {string|null} lang - Language of the entries, null when they have none.
 * @returns {Array<{id: string, label: string, labelEn: string, lang: string|null, entries: Array<[string, string]>}>}
 */
function loadCatalogueSections(file, lang) {
	const doc = parseToml(readFileSync(resolve(HOTSTRINGS_ROOT, file), 'utf-8'));
	const order = (doc._meta?.sections_order ?? []).filter((name) => name !== '-');
	const unordered = Object.keys(doc).filter((key) => key !== '_meta' && !order.includes(key));
	if (unordered.length)
		throw new Error(`${file}: sections missing from sections_order: ${unordered.join(', ')}`);
	const sections = [];
	for (const id of order) {
		if (!Array.isArray(doc[id])) continue;
		const title = doc._meta.sections?.[id];
		if (!title?.fr) throw new Error(`${file}: section ${id} has no French title`);
		const entries = doc[id].flatMap((table) =>
			Object.entries(table).map(([trigger, entry]) => {
				if (typeof entry?.output !== 'string')
					throw new Error(`${file}: ${id} entry ${trigger} has no output`);
				return /** @type {[string, string]} */ ([trigger, entry.output]);
			})
		);
		sections.push({ id, label: title.fr, labelEn: title.en ?? title.fr, lang, entries });
	}
	return sections;
}

/**
 * The catalogue files of one category: the language-neutral one, then each
 * language pack _index.toml declares for it.
 * @param {string} category - Category id, the stem of its file.
 * @returns {Array<{pack: string|null, lang: string|null, file: string}>}
 */
function catalogueSources(category) {
	const index = parseToml(readFileSync(resolve(HOTSTRINGS_ROOT, '_index.toml'), 'utf-8'));
	const sources = [{ pack: null, lang: null, file: `${category}.toml` }];
	for (const pack of index.languages?.order ?? []) {
		const declared = index.languages[pack];
		if ((declared?.categories_order ?? []).includes(category))
			sources.push({ pack, lang: declared.locale, file: `${pack}/${category}.toml` });
	}
	return sources;
}

/**
 * List every ★ text replacement, section by section.
 * @returns {ReturnType<typeof loadCatalogueSections>}
 */
function loadTextReplacements() {
	return catalogueSources('magickey').flatMap(({ file, lang }) =>
		loadCatalogueSections(file, lang)
	);
}

/**
 * Every hotstring that works on any layout, one family per catalogue file.
 * @returns {Array<{id: string, category: string, pack: string|null, lang: string|null, count: number, sections: ReturnType<typeof loadCatalogueSections>}>}
 */
export function hotstringFamilies() {
	return ['autocorrection', 'magickey'].flatMap((category) =>
		catalogueSources(category).map(({ pack, lang, file }) => {
			const sections = loadCatalogueSections(file, lang);
			return {
				id: pack ? `${pack}-${category}` : category,
				category,
				pack,
				lang,
				count: sections.reduce((sum, section) => sum + section.entries.length, 0),
				sections
			};
		})
	);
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

const MACOS_APPS_ROOT = resolve(process.cwd(), 'apps/ergoptia/macos/apps');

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
		aiTotalModels: loadModelCatalog().totals.models,
		localesCount: loadLocales().length
	};
}

/** Hotstrings sub-page: the catalogue categories, the ★ replacements and the editor frames. */
export function hotstringsData() {
	const hotstrings = loadHotstringCategories();
	return {
		hotstringCategories: hotstrings.categories,
		hotstringTotal: hotstrings.total,
		textReplacements: loadTextReplacements(),
		...frames()
	};
}

/** AI sub-page: the model catalogue, providers, profiles and defaults. */
export function aiData() {
	const catalog = loadModelCatalog();
	return {
		aiProviders: catalog.providers,
		aiTotalProviders: catalog.totals.providers,
		aiTotalModels: catalog.totals.models,
		aiTotalFamilies: catalog.totals.families,
		aiParamRange: catalog.range,
		apiProviders: loadApiProviders(),
		aiProfiles: loadProfiles(),
		llmDefaults: loadLlmDefaults(),
		...frames()
	};
}

/** Features sub-page: the dispatchable actions and the metrics frames. */
export function featuresData() {
	return { actionGroups: loadActionGroups(), ...frames() };
}

/** Configuration sub-page: the interface languages and the settings frames. */
export function configurationData() {
	return { locales: loadLocales(), ...frames() };
}

/** Installation sub-page: the bundled macOS apps of the platform list. */
export function installationData() {
	return { macosApps: loadMacosApps() };
}
