// tools/bench/ai-keystroke/lib/report.cjs

/**
 * ==============================================================================
 * MODULE: AI Keystroke Benchmark — Report
 * DESCRIPTION:
 * Reduces the raw phase results to a compact summary (medians, p95, rates)
 * and renders it as Markdown. The JSON report keeps the summary and, unless
 * asked otherwise, every sample, so two backends can be compared afterwards.
 * ==============================================================================
 */

'use strict';

/**
 * A quantile of the finite numbers of a list.
 * @param {Array<number|null>} values
 * @param {number} q Quantile in [0, 1].
 * @returns {number|null}
 */
function quantile(values, q) {
	const sorted = values.filter((value) => Number.isFinite(value)).sort((a, b) => a - b);
	if (!sorted.length) return null;
	const position = (sorted.length - 1) * q;
	const low = Math.floor(position);
	const high = Math.ceil(position);
	return sorted[low] + (sorted[high] - sorted[low]) * (position - low);
}

const median = (values) => quantile(values, 0.5);
const round = (value, digits = 0) =>
	value === null || value === undefined ? null : Number(value.toFixed(digits));

/**
 * The acceptance ratio of a set of speculative counters, when it can be named.
 * @param {Object<string, number>} counters
 * @returns {number|null} Accepted / drafted.
 */
function acceptance(counters) {
	if (!counters) return null;
	const pick = (pattern) =>
		Object.entries(counters).find(([key]) => pattern.test(key) && !/rate|ratio/i.test(key))?.[1];
	const accepted = pick(/accept/i);
	const drafted = pick(/draft(?!.*accept)/i);
	if (typeof accepted !== 'number' || typeof drafted !== 'number' || drafted <= 0) return null;
	return accepted / drafted;
}

/**
 * Summarises the sweep cells.
 * @param {object} sweep sweepPhase() result.
 * @returns {object[]}
 */
function summariseSweep(sweep) {
	const rows = sweep.cells.map((cell) => {
		const samples = cell.samples;
		const perSampleSpec = {};
		for (const sample of samples)
			for (const [key, value] of Object.entries(sample.spec))
				perSampleSpec[key] = (perSampleSpec[key] || 0) + value;
		return {
			words: cell.words,
			strategy: cell.strategy,
			maxTokens: cell.maxTokens,
			samples: samples.length,
			unsupported: samples.find((sample) => sample.unsupported)?.unsupported || null,
			errors: samples.filter((sample) => sample.error).length,
			thinking: samples.some((sample) => sample.reasoningDeltas > 0),
			ttftMs: round(median(samples.map((sample) => sample.ttftMs))),
			ttftP95Ms: round(
				quantile(
					samples.map((sample) => sample.ttftMs),
					0.95
				)
			),
			firstCandidateMs: round(median(samples.map((sample) => sample.firstCandidateMs))),
			allCandidatesMs: round(median(samples.map((sample) => sample.allCandidatesMs))),
			allCandidatesP95Ms: round(
				quantile(
					samples.map((sample) => sample.allCandidatesMs),
					0.95
				)
			),
			tokensPerCandidate: round(
				median(samples.map((sample) => sample.completionTokens / Math.max(1, sample.candidates))),
				1
			),
			decodeTokensPerSecond: round(median(samples.flatMap((sample) => sample.decodeRates)), 1),
			tokenSource: samples.every((sample) => sample.tokenSource === 'usage') ? 'usage' : 'deltas',
			requests: samples[0]?.requests ?? null,
			acceptance: round(acceptance(cell.metricsDelta) ?? acceptance(perSampleSpec), 3),
			speculative: Object.keys(perSampleSpec).length ? perSampleSpec : cell.metricsDelta
		};
	});
	for (const row of rows) {
		const single = rows.find((other) => other.words === row.words && other.strategy === 'single');
		row.costVsSingle =
			single && single.firstCandidateMs && row.allCandidatesMs
				? round(row.allCandidatesMs / single.firstCandidateMs, 2)
				: null;
	}
	return rows;
}

/**
 * Summarises the replay triggers.
 * @param {object} replay replayPhase() result.
 * @returns {object}
 */
function summariseReplay(replay) {
	const triggers = replay.triggers;
	const aborted = triggers.filter((entry) => entry.aborted);
	return {
		triggers: triggers.length,
		abortedShare: round(aborted.length / Math.max(1, triggers.length), 3),
		firstInTimeShare: round(
			triggers.filter((entry) => entry.firstInTime).length / Math.max(1, triggers.length),
			3
		),
		allInTimeShare: round(
			triggers.filter((entry) => entry.allInTime).length / Math.max(1, triggers.length),
			3
		),
		ttftMs: round(median(triggers.map((entry) => entry.ttftMs))),
		ttftP95Ms: round(
			quantile(
				triggers.map((entry) => entry.ttftMs),
				0.95
			)
		),
		firstCandidateMs: round(median(triggers.map((entry) => entry.firstCandidateMs))),
		allCandidatesMs: round(median(triggers.map((entry) => entry.allCandidatesMs))),
		windowMs: round(median(triggers.map((entry) => entry.windowMs))),
		wastedTokens: aborted.reduce((sum, entry) => sum + (entry.tokens || 0), 0),
		wastedMs: round(aborted.reduce((sum, entry) => sum + (entry.spentMs || 0), 0)),
		errors: triggers.filter((entry) => entry.error).length
	};
}

/**
 * Summarises the cache rows.
 * @param {object} cache cachePhase() result.
 * @returns {object}
 */
function summariseCache(cache) {
	const cold = median(cache.rows.map((row) => row.coldMs));
	const extended = median(cache.rows.map((row) => row.extendedMs));
	const identical = median(cache.rows.map((row) => row.identicalMs));
	return {
		samples: cache.rows.length,
		coldTtftMs: round(cold),
		extendedTtftMs: round(extended),
		identicalTtftMs: round(identical),
		extendedOverCold: cold ? round(extended / cold, 2) : null
	};
}

/**
 * Renders the summary as Markdown.
 * @param {object} report The full report (meta + summary).
 * @returns {string}
 */
function renderMarkdown(report) {
	const { meta, summary } = report;
	const cell = (value) => (value === null || value === undefined ? '–' : String(value));
	const lines = [
		`# AI keystroke benchmark — ${meta.label}`,
		'',
		`- Endpoint: \`${meta.baseUrl}\` (${meta.api}), model \`${meta.model}\``,
		`- Profile \`${meta.profile}\`, ${meta.variants} variants, trigger \`${meta.trigger}\`, ` +
			`key interval ${meta.keyIntervalMs} ms, replay strategy \`${meta.replayStrategy}\``,
		`- Started ${meta.startedAt} (Europe/Paris), ${meta.durationS} s, host ${meta.host}`,
		''
	];
	if (summary.replay) {
		const replay = summary.replay;
		lines.push(
			'## Replay (typing with stale-request cancellation)',
			'',
			'| triggers | aborted | first in time | all in time | TTFT p50 | TTFT p95 | first cand. | all cand. | window p50 | wasted tokens | wasted ms |',
			'| -: | -: | -: | -: | -: | -: | -: | -: | -: | -: | -: |',
			`| ${replay.triggers} | ${cell(replay.abortedShare)} | ${cell(replay.firstInTimeShare)} | ` +
				`${cell(replay.allInTimeShare)} | ${cell(replay.ttftMs)} | ${cell(replay.ttftP95Ms)} | ` +
				`${cell(replay.firstCandidateMs)} | ${cell(replay.allCandidatesMs)} | ${cell(replay.windowMs)} | ` +
				`${replay.wastedTokens} | ${cell(replay.wastedMs)} |`,
			''
		);
	}
	if (summary.sweep) {
		lines.push(
			'## Sweep (idle server; times in ms from the trigger)',
			'',
			'| words | max tok | strategy | req | TTFT p50 | TTFT p95 | first cand. | all cand. | all p95 | tok/cand | decode tok/s | cost vs 1 | acceptance | note |',
			'| -: | -: | :- | -: | -: | -: | -: | -: | -: | -: | -: | -: | -: | :- |'
		);
		for (const row of summary.sweep)
			lines.push(
				`| ${row.words} | ${cell(row.maxTokens)} | ${row.strategy} | ${cell(row.requests)} | ` +
					`${cell(row.ttftMs)} | ${cell(row.ttftP95Ms)} | ${cell(row.firstCandidateMs)} | ` +
					`${cell(row.allCandidatesMs)} | ${cell(row.allCandidatesP95Ms)} | ` +
					`${cell(row.tokensPerCandidate)}${row.tokenSource === 'usage' ? '' : '*'} | ` +
					`${cell(row.decodeTokensPerSecond)} | ${cell(row.costVsSingle)} | ${cell(row.acceptance)} | ` +
					`${row.unsupported ? `unsupported: ${row.unsupported}` : row.errors ? `${row.errors} error(s)` : ''}` +
					`${row.thinking ? ' THINKING ON: times include reasoning tokens' : ''} |`
			);
		lines.push(
			'',
			'`*` token count from streamed deltas (a speculative server may send several tokens per delta).',
			'`cost vs 1` = time to all candidates / time to the single candidate at the same length.',
			''
		);
	}
	if (summary.cache) {
		const cache = summary.cache;
		lines.push(
			'## Prefill reuse (1-token requests)',
			'',
			'| samples | cold TTFT | prefix + next word | identical | extended / cold |',
			'| -: | -: | -: | -: | -: |',
			`| ${cache.samples} | ${cell(cache.coldTtftMs)} | ${cell(cache.extendedTtftMs)} | ` +
				`${cell(cache.identicalTtftMs)} | ${cell(cache.extendedOverCold)} |`,
			''
		);
	}
	return lines.join('\n');
}

module.exports = {
	quantile,
	acceptance,
	summariseSweep,
	summariseReplay,
	summariseCache,
	renderMarkdown
};
