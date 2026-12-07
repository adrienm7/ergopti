// tools/bench/ai-keystroke/lib/phases.cjs

/**
 * ==============================================================================
 * MODULE: AI Keystroke Benchmark — Workload Phases
 * DESCRIPTION:
 * replay  types each sentence at a fixed speed and fires a prediction at every
 *         trigger (a completed word by default, every letter on request), the
 *         new trigger aborting the one in flight; measures what the user would
 *         see before the next trigger, and the waste of the aborted requests.
 * sweep   on an idle server, for sampled word-boundary prefixes, measures every
 *         (continuation length, strategy) cell: TTFT, first and last candidate,
 *         tokens, decode rate, and the speculative counters the server exposes.
 * cache   measures prefill reuse: TTFT of a 1-token request for a prefix after
 *         an unrelated prompt (cold), for the prefix plus the next typed word
 *         (extended) and for the same prompt again (identical).
 * ==============================================================================
 */

'use strict';

const { performance } = require('perf_hooks');
const { buildRequest } = require('./app-request.cjs');
const { runStrategy } = require('./strategies.cjs');
const { scrapeMetrics, specDelta } = require('./client.cjs');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * Whether typing `char` completes a word (the app's word-end trigger).
 * @param {string} buffer Text before the character.
 * @param {string} char The typed character.
 * @returns {boolean}
 */
function endsWord(buffer, char) {
	return /\s/.test(char) && /\S$/.test(buffer);
}

/**
 * Word-boundary prefixes of a sentence (text up to and including each space).
 * @param {string} text Sentence.
 * @returns {string[]}
 */
function wordPrefixes(text) {
	const prefixes = [];
	for (let index = 1; index < text.length; index += 1)
		if (endsWord(text.slice(0, index), text[index])) prefixes.push(text.slice(0, index + 1));
	return prefixes;
}

/**
 * Picks `count` items spread evenly through a list.
 * @template T
 * @param {T[]} items
 * @param {number} count
 * @returns {T[]}
 */
function spread(items, count) {
	if (items.length <= count) return items.slice();
	const picked = [];
	for (let index = 0; index < count; index += 1)
		picked.push(items[Math.floor(((index + 0.5) * items.length) / count)]);
	return picked;
}

/**
 * Sampled prefixes across all sentences, each with its language.
 * @param {object[]} sentences { language, text }.
 * @param {number} count Number of prefixes.
 * @returns {{language: string, prefix: string, previous: string, next: string}[]}
 */
function samplePrefixes(sentences, count) {
	const all = [];
	for (const sentence of sentences) {
		let previous = '';
		for (const prefix of wordPrefixes(sentence.text)) {
			const rest = sentence.text.slice(prefix.length);
			const next = (/^\S+\s?/.exec(rest) || [''])[0];
			all.push({ language: sentence.language, prefix, previous, next });
			previous = prefix;
		}
	}
	return spread(all, count);
}

/**
 * Replays typing with stale-request cancellation.
 * @param {object} context { run, app, options, progress }.
 * @returns {Promise<object>}
 */
async function replayPhase(context) {
	const { run, app, options } = context;
	const triggers = [];
	for (const sentence of context.sentences) {
		let controller = null;
		let pending = [];
		const started = performance.now();
		for (let index = 0; index < sentence.text.length; index += 1) {
			const due = started + index * options.keyIntervalMs;
			const wait = due - performance.now();
			if (wait > 0) await sleep(wait);
			if (context.cancelled()) return { cancelled: true, triggers };
			const buffer = sentence.text.slice(0, index + 1);
			const fires =
				options.trigger === 'letter'
					? true
					: endsWord(sentence.text.slice(0, index), sentence.text[index]) ||
						index === sentence.text.length - 1;
			if (!fires) continue;
			if (controller) controller.abort();
			controller = new AbortController();
			const request = buildRequest(app, buffer, {
				profile: options.profile,
				api: options.api,
				maxWords: options.replayWords,
				variants: options.variants,
				language: sentence.language
			});
			const entry = {
				language: sentence.language,
				chars: buffer.length,
				firedAtMs: performance.now() - started
			};
			triggers.push(entry);
			const signal = controller.signal;
			pending.push(
				runStrategy(run, request, options.replayStrategy, signal).then((result) => {
					Object.assign(entry, {
						aborted: result.aborted,
						error: result.error,
						ttftMs: result.ttftMs,
						firstCandidateMs: result.firstCandidateMs,
						allCandidatesMs: result.allCandidatesMs,
						spentMs: result.elapsedMs,
						tokens: result.completionTokens,
						candidates: result.candidates
					});
				})
			);
			context.progress(`replay ${sentence.language} ${buffer.length}/${sentence.text.length}`);
		}
		await Promise.all(pending);
		pending = [];
		await sleep(options.sentencePauseMs);
	}
	for (let index = 0; index < triggers.length; index += 1) {
		const next = triggers[index + 1];
		const window =
			next && next.firedAtMs > triggers[index].firedAtMs
				? next.firedAtMs - triggers[index].firedAtMs
				: null;
		triggers[index].windowMs = window;
		triggers[index].firstInTime =
			triggers[index].firstCandidateMs !== null &&
			(window === null || triggers[index].firstCandidateMs <= window);
		triggers[index].allInTime =
			triggers[index].allCandidatesMs !== null &&
			(window === null || triggers[index].allCandidatesMs <= window);
	}
	return { cancelled: false, triggers };
}

/**
 * Measures every (length, strategy) cell on an idle server.
 * @param {object} context { run, app, options, progress, cancelled }.
 * @returns {Promise<object>}
 */
async function sweepPhase(context) {
	const { run, app, options } = context;
	const prefixes = samplePrefixes(context.sentences, options.prefixes);
	const cells = [];
	for (const words of options.words)
		for (const strategy of options.strategies) {
			const samples = [];
			const before = options.metricsUrl ? await scrapeMetrics(options.metricsUrl) : null;
			for (let repeat = 0; repeat < options.repeats; repeat += 1)
				for (const sample of prefixes) {
					if (context.cancelled()) return { cancelled: true, cells };
					const request = buildRequest(app, sample.prefix, {
						profile: options.profile,
						api: options.api,
						maxWords: words,
						variants: strategy === 'single' ? 1 : options.variants,
						language: sample.language
					});
					if (strategy === 'single') request.temperatures = [request.temperatures[0]];
					context.progress(`sweep ${words}w ${strategy} ${samples.length + 1}`);
					// Every cell starts from the cache state typing leaves: the trigger of
					// the previous word was the last prompt. Without this, the first cell
					// of a length paid a cold prefill the later cells reused, and the
					// "cost vs 1" ratios compared a cold baseline with warm strategies.
					const primer = buildRequest(app, sample.previous || sample.prefix.slice(0, 1), {
						profile: options.profile,
						api: options.api,
						maxWords: words,
						variants: 1,
						language: sample.language
					});
					primer.maxTokens = 1;
					await runStrategy(run, primer, 'single');
					samples.push({
						maxTokens: request.maxTokens,
						...(await runStrategy(run, request, strategy))
					});
				}
			const after = options.metricsUrl ? await scrapeMetrics(options.metricsUrl) : null;
			cells.push({
				words,
				strategy,
				maxTokens: samples[0]?.maxTokens ?? null,
				samples,
				metricsDelta: before && after ? specDelta(before, after) : null
			});
		}
	return { cancelled: false, cells };
}

/**
 * Measures prefill reuse between consecutive triggers.
 * @param {object} context { run, app, options, progress, cancelled }.
 * @returns {Promise<object>}
 */
async function cachePhase(context) {
	const { run, app, options } = context;
	const rows = [];
	const flushText = 'Lorem ipsum dolor sit amet, consectetur adipiscing elit. '.repeat(8);
	const oneToken = async (buffer, language, profile = options.profile) => {
		const request = buildRequest(app, buffer, {
			profile,
			api: options.api,
			maxWords: options.replayWords,
			variants: 1,
			language
		});
		request.maxTokens = 1;
		const result = await runStrategy(run, request, 'single');
		return result.ttftMs;
	};
	for (const sample of samplePrefixes(context.sentences, options.prefixes)) {
		if (context.cancelled()) return { cancelled: true, rows };
		context.progress(`cache ${rows.length + 1}`);
		// The raw profile shares no token with the measured one, so the next
		// request starts from an empty cache even with the instructions first.
		await oneToken(flushText, sample.language, 'raw');
		const cold = await oneToken(sample.prefix, sample.language);
		const extended = await oneToken(sample.prefix + sample.next, sample.language);
		const identical = await oneToken(sample.prefix + sample.next, sample.language);
		rows.push({
			chars: sample.prefix.length,
			coldMs: cold,
			extendedMs: extended,
			identicalMs: identical
		});
	}
	return { cancelled: false, rows };
}

module.exports = { replayPhase, sweepPhase, cachePhase, wordPrefixes, samplePrefixes, endsWord };
