// tools/bench/ai-keystroke/lib/app-request.cjs

/**
 * ==============================================================================
 * MODULE: AI Keystroke Benchmark — App-Faithful Request Builder
 * DESCRIPTION:
 * Builds the prediction request the drivers send for one typed buffer, from the
 * same shared sources the drivers read: defaults.json (word limits, number of
 * predictions, temperature, context length), inference.json (stop sequences and
 * the per-variant diversity temperature), profiles.json (the prompt templates)
 * and the canonical PromptBuilder.js (token budget, temperature raise, tail).
 *
 * FEATURES & RATIONALE:
 * 1. No copied constant: every number comes from the shared data files or the
 *    canonical PromptBuilder, so the benchmark measures the request the app
 *    really sends and follows it when the defaults change.
 * 2. The context cap follows the Lua builder (prompt_builder_core.lua): a
 *    positive llm_context_length is authoritative and keeps the last N chars.
 * 3. The messages have the shape of every driver (the shared
 *    prompt_builder_core.build_messages, _shared/tests/corpus/llm/prompt_messages_vectors.json):
 *    the template with an empty {context} is the system turn and the typed
 *    text is the user turn, last, so consecutive triggers share the prefix.
 * 4. The candidate temperatures mirror _shared/ai/engine/policy/temperature.lua
 *    candidate(): the variant ladder from the user's own temperature when
 *    auto-raise is on (its two thresholds are that module's LOW_BASE and
 *    MEDIUM_BASE), the user's temperature for every candidate when off.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../../../lib/repo-paths.cjs');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '../../../..');
const AI_DATA = repoPaths.abs('ai', 'data');
const PROMPT_BUILDER = path.join(
	ROOT,
	'static/ergopti_plus/_shared/core/text/data/domain/PromptBuilder.js'
);

/**
 * Loads the canonical PromptBuilder. It is written as CommonJS inside a folder
 * the root package.json declares ESM, so it runs in its own module scope here.
 * @returns {object} Its exports.
 */
function loadPromptBuilder() {
	const module = { exports: {} };
	vm.runInNewContext(
		fs.readFileSync(PROMPT_BUILDER, 'utf8'),
		{ module, exports: module.exports },
		{
			filename: PROMPT_BUILDER
		}
	);
	return module.exports;
}
const PromptBuilder = loadPromptBuilder();

// Thresholds of _shared/ai/engine/policy/temperature.lua (LOW_BASE, MEDIUM_BASE)
const LOW_BASE = 0.15;
const MEDIUM_BASE = 0.35;

// The macOS MLX backend sends the "basic"/"raw" line-mode prediction to
// /v1/completions as the bare last 240 code points with its own stops
// (macos/ai/engine/api/mlx_inference.lua COMPLETION_CONTEXT_CODEPOINTS and
// post_and_parse); the "completions" API mode replays that request.
const MLX_COMPLETION_CODEPOINTS = 240;
const MLX_COMPLETION_STOPS = ['\n\n', '</', '"', '- '];

/**
 * Reads one shared AI data file and fails on a missing or malformed file.
 * @param {string} name File name under _shared/ai/data.
 * @returns {any} The decoded JSON.
 */
function readShared(name) {
	return JSON.parse(fs.readFileSync(path.join(AI_DATA, name), 'utf8'));
}

/**
 * Loads the shared AI configuration once.
 * @returns {{defaults: object, inference: object, profiles: object[], live: object}}
 */
function loadAppConfig() {
	return {
		defaults: readShared('defaults.json'),
		inference: readShared('inference.json'),
		profiles: readShared('profiles.json'),
		live: readShared('live.json')
	};
}

/**
 * The temperature of variant `index` (1-based), as temperature.lua computes it.
 * @param {object} policy inference.json diversity_temperature.
 * @param {number} base The user's temperature.
 * @param {number} index Variant index from 1.
 * @returns {number}
 */
function variantTemperature(policy, base, index) {
	let step = policy.step_default;
	if (base <= LOW_BASE) step = policy.step_when_base_le_0_15;
	else if (base <= MEDIUM_BASE) step = policy.step_when_base_le_0_35;
	let effective = base;
	if (index > 1 && effective < policy.effective_base_floor) effective = policy.effective_base_floor;
	return Math.min(policy.max_temperature, effective + (index - 1) * step);
}

/**
 * Builds the request of one typed buffer.
 * @param {object} config loadAppConfig() result.
 * @param {string} buffer The text typed so far.
 * @param {object} options { profile, maxWords, variants, language, api? }.
 * @returns {{maxTokens: number, temperature: number, temperatures: number[],
 *   messages: object[], prompt: string, stop: string[], context: string}}
 */
function buildRequest(config, buffer, options) {
	const { defaults, inference, profiles } = config;
	const maxWords = options.maxWords;
	const minWords = Math.min(defaults.llm_min_words, maxWords);
	const variants = options.variants;
	const params = PromptBuilder.buildParams(buffer, {
		max_words: maxWords,
		min_words: minWords,
		num_predictions: variants,
		temperature: defaults.llm_temperature,
		auto_raise_temp: defaults.llm_auto_raise_temp,
		language: options.language
	});
	const cap = defaults.llm_context_length;
	const context = cap > 0 && buffer.length > cap ? buffer.slice(-cap) : params.context;
	const profile = profiles.find((entry) => entry.id === options.profile);
	if (!profile) throw new Error(`Unknown prompt profile: ${options.profile}`);
	if (profile.batch) throw new Error('Batch profiles are measured by the "n" strategy instead');
	const template = profile.system_single;
	if (!template.includes('{context}'))
		throw new Error(
			`Profile ${profile.id} is not a {context} profile; only basic and raw are replayed`
		);
	const system = template
		.replaceAll('{min_words}', String(minWords))
		.replaceAll('{max_words}', String(maxWords))
		.replaceAll('{language}', options.language)
		.replace('{context}', '');
	const messages = system.trim() === '' ? [] : [{ role: 'system', content: system }];
	messages.push({ role: 'user', content: context });
	const temperatures = [];
	for (let index = 1; index <= variants; index += 1)
		temperatures.push(
			defaults.llm_auto_raise_temp
				? variantTemperature(inference.diversity_temperature, defaults.llm_temperature, index)
				: defaults.llm_temperature
		);
	return {
		maxTokens: params.max_tokens,
		temperature: params.temperature,
		temperatures,
		messages,
		prompt: Array.from(context).slice(-MLX_COMPLETION_CODEPOINTS).join(''),
		stop: options.api === 'completions' ? MLX_COMPLETION_STOPS : inference.stop_sequences.line,
		context
	};
}

module.exports = { loadAppConfig, buildRequest, variantTemperature, ROOT };
