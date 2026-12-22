// apps/site/src/web/lib/server/ai-catalogue.server.js

/**
 * ==============================================================================
 * MODULE: AI Catalogue
 * DESCRIPTION:
 * The local models, the online providers, the prompt profiles and the defaults
 * of the app's AI, summed up from the files the app loads.
 * ==============================================================================
 */

import { resolve } from 'node:path';
import { readJson, readLocale, repoPaths } from './driver-files.server.js';

const LLM_ROOT = repoPaths.abs('ergoptia.shared', 'ai/data');
/** What a count's unit letter is worth, in billions. */
const BILLIONS = Object.freeze({ B: 1, M: 1e-3, K: 1e-6 });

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
	const [, value, unit] = /([\d.]+)\s*([BMK]?)/i.exec(raw ?? '') ?? [];
	return value ? Number.parseFloat(value) * BILLIONS[(unit || 'B').toUpperCase()] : 0;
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

/** How many local models the catalogue lists. */
export function aiModelCount() {
	return loadModelCatalog().totals.models;
}

/** The AI page: the model catalogue, providers, profiles and defaults. */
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
		llmDefaults: loadLlmDefaults()
	};
}
