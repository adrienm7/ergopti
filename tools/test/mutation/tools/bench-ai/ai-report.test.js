// tools/test/mutation/tools/bench-ai/ai-report.test.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Report Tests
 * DESCRIPTION:
 * bench/ai-keystroke/lib/report.cjs on written results: quantiles, the
 * acceptance ratio, the three summaries and the exact Markdown.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import Report from '../../../../bench/ai-keystroke/lib/report.cjs';

const { quantile, acceptance, summariseSweep, summariseReplay, summariseCache, renderMarkdown } =
	Report;

test('a quantile interpolates between the sorted finite numbers', () => {
	assert.equal(quantile([30, null, 10, undefined, NaN, Infinity, 20, 100], 0.5), 25);
	assert.equal(quantile([10, 20, 30, 40, 50], 0.95), 48);
	assert.equal(quantile([10, 20], 0), 10);
	assert.equal(quantile([10, 20], 1), 20);
	assert.equal(quantile([], 0.5), null);
	assert.equal(quantile([null], 0.5), null);
});

test('the acceptance is accepted over drafted, rates left out', () => {
	assert.equal(acceptance({ draft_tokens: 10, accepted_tokens: 4 }), 0.4);
	assert.equal(
		acceptance({ accept_rate: 99, draft_ratio: 99, draft_n_accepted: 3, draft_n: 12 }),
		0.25
	);
	assert.equal(acceptance({ Accepted_RATE: 9, RATIO_draft: 9, draft_accepted: 1, DRAFT: 2 }), 0.5);
	assert.equal(acceptance({ accepted: 0, drafted: 5 }), 0);
	assert.equal(acceptance({ accepted: 1, drafted: 0 }), null);
	assert.equal(acceptance({ accepted: 1, drafted: -2 }), null);
	assert.equal(acceptance({ accepted: '1', drafted: 2 }), null);
	assert.equal(acceptance({ accepted: 1, drafted: '2' }), null);
	assert.equal(acceptance({ drafted: 2 }), null);
	assert.equal(acceptance({ accepted: 2 }), null);
	assert.equal(acceptance(null), null);
	assert.equal(acceptance(undefined), null);
});

const sample = (fields) => ({
	spec: {},
	error: null,
	unsupported: null,
	reasoningDeltas: 0,
	ttftMs: 10,
	firstCandidateMs: 20,
	allCandidatesMs: 60,
	completionTokens: 9,
	candidates: 3,
	decodeRates: [10],
	tokenSource: 'usage',
	requests: 3,
	...fields
});
const cell = (words, strategy, samples, extra = {}) => ({
	words,
	strategy,
	maxTokens: 70,
	samples,
	metricsDelta: null,
	...extra
});

/** One cell of three samples with a multi-candidate request, one of one sample. */
const TWO_STRATEGIES = {
	cells: [
		cell(1, 'single', [
			sample({ firstCandidateMs: 40, candidates: 0, completionTokens: 7, requests: 1 })
		]),
		cell(1, 'n', [
			sample({
				ttftMs: 10.4,
				allCandidatesMs: 100,
				decodeRates: [10, 20.44],
				error: 'x',
				spec: { draft_n: 4, draft_n_accepted: 1 }
			}),
			sample({
				ttftMs: 30,
				allCandidatesMs: 200,
				firstCandidateMs: 50,
				decodeRates: [30],
				completionTokens: 10,
				unsupported: 'no n',
				reasoningDeltas: 2,
				spec: { draft_n: 4, draft_n_accepted: 2 }
			}),
			sample({
				ttftMs: 20,
				allCandidatesMs: 300,
				firstCandidateMs: 30,
				decodeRates: [],
				completionTokens: 11,
				tokenSource: 'deltas'
			})
		])
	]
};

test('a sweep cell is reduced to medians, p95 and counts', () => {
	const rows = summariseSweep(TWO_STRATEGIES);
	assert.deepEqual(rows[1], {
		words: 1,
		strategy: 'n',
		maxTokens: 70,
		samples: 3,
		unsupported: 'no n',
		errors: 1,
		thinking: true,
		ttftMs: 20,
		ttftP95Ms: 29,
		firstCandidateMs: 30,
		allCandidatesMs: 200,
		allCandidatesP95Ms: 290,
		tokensPerCandidate: 3.3,
		decodeTokensPerSecond: 20.4,
		tokenSource: 'deltas',
		requests: 3,
		acceptance: 0.375,
		speculative: { draft_n: 8, draft_n_accepted: 3 },
		costVsSingle: 5
	});
	assert.deepEqual(
		{ ...rows[0] },
		{
			words: 1,
			strategy: 'single',
			maxTokens: 70,
			samples: 1,
			unsupported: null,
			errors: 0,
			thinking: false,
			ttftMs: 10,
			ttftP95Ms: 10,
			firstCandidateMs: 40,
			allCandidatesMs: 60,
			allCandidatesP95Ms: 60,
			tokensPerCandidate: 7,
			decodeTokensPerSecond: 10,
			tokenSource: 'usage',
			requests: 1,
			acceptance: null,
			speculative: null,
			costVsSingle: 1.5
		}
	);
});

test('the server counters give the acceptance first, and stand for missing spec', () => {
	const counters = { draft_total: 8, accepted_total: 1 };
	const [row, own] = summariseSweep({
		cells: [
			cell(2, 'n', [sample({})], { metricsDelta: counters }),
			cell(2, 'branch', [sample({ spec: { draft: 3, accept: 3 } })], { metricsDelta: counters })
		]
	});
	assert.equal(row.acceptance, 0.125);
	assert.equal(row.speculative, counters);
	assert.equal(row.costVsSingle, null, 'no single cell');
	assert.equal(own.acceptance, 0.125);
	assert.deepEqual(own.speculative, { draft: 3, accept: 3 });
});

test('a cost needs the single cell of the same length and both times', () => {
	const rows = summariseSweep({
		cells: [
			cell(1, 'single', [sample({ firstCandidateMs: 30 })]),
			cell(2, 'single', [sample({ firstCandidateMs: null, allCandidatesMs: null })]),
			cell(3, 'n', [sample({})]),
			cell(1, 'n', [sample({ allCandidatesMs: null })]),
			cell(1, 'branch', [sample({ allCandidatesMs: 100 })]),
			cell(2, 'n', [sample({})]),
			cell(4, 'n', [], { maxTokens: null })
		]
	});
	assert.deepEqual(
		rows.map((row) => row.costVsSingle),
		[2, null, null, null, 3.33, null, null]
	);
	assert.equal(rows[6].requests, null);
	assert.equal(rows[6].tokenSource, 'usage');
	assert.equal(rows[6].tokensPerCandidate, null);
});

test('the replay counts what was in time, aborted and wasted', () => {
	const trigger = (fields) => ({
		aborted: false,
		error: null,
		ttftMs: null,
		firstCandidateMs: null,
		allCandidatesMs: null,
		windowMs: null,
		firstInTime: false,
		allInTime: false,
		...fields
	});
	const summary = summariseReplay({
		triggers: [
			trigger({
				aborted: true,
				tokens: 5,
				spentMs: 10.4,
				ttftMs: 10,
				firstCandidateMs: 100,
				windowMs: 180,
				firstInTime: true
			}),
			trigger({ aborted: true, spentMs: undefined, error: 'e' }),
			trigger({
				aborted: true,
				tokens: 2,
				spentMs: 20.4,
				ttftMs: 30,
				allCandidatesMs: 300,
				firstInTime: true,
				allInTime: true
			}),
			trigger({
				tokens: 99,
				spentMs: 99,
				ttftMs: 20,
				firstCandidateMs: 200,
				allCandidatesMs: 500,
				windowMs: 200
			}),
			trigger({}),
			trigger({}),
			trigger({})
		]
	});
	assert.deepEqual(summary, {
		triggers: 7,
		abortedShare: 0.429,
		firstInTimeShare: 0.286,
		allInTimeShare: 0.143,
		ttftMs: 20,
		ttftP95Ms: 29,
		firstCandidateMs: 150,
		allCandidatesMs: 400,
		windowMs: 190,
		wastedTokens: 7,
		wastedMs: 31,
		errors: 1
	});
	const none = summariseReplay({ triggers: [] });
	assert.equal(none.abortedShare, 0);
	assert.equal(none.firstInTimeShare, 0);
	assert.equal(none.allInTimeShare, 0);
	assert.equal(none.ttftMs, null);
});

test('the cache summary compares the extended prefix with the cold one', () => {
	assert.deepEqual(
		summariseCache({
			rows: [
				{ coldMs: 100, extendedMs: 25, identicalMs: 5 },
				{ coldMs: 200.6, extendedMs: 75, identicalMs: 10 }
			]
		}),
		{ samples: 2, coldTtftMs: 150, extendedTtftMs: 50, identicalTtftMs: 8, extendedOverCold: 0.33 }
	);
	assert.deepEqual(summariseCache({ rows: [] }), {
		samples: 0,
		coldTtftMs: null,
		extendedTtftMs: null,
		identicalTtftMs: null,
		extendedOverCold: null
	});
});

const meta = {
	label: 'L',
	baseUrl: 'http://h/v1',
	api: 'chat',
	model: 'm',
	profile: 'basic',
	variants: 3,
	trigger: 'word',
	keyIntervalMs: 180,
	replayStrategy: 'n',
	startedAt: '2026-12-24 10:00:00',
	durationS: 4,
	host: 'box'
};
const head = [
	'# AI keystroke benchmark — L',
	'',
	'- Endpoint: `http://h/v1` (chat), model `m`',
	'- Profile `basic`, 3 variants, trigger `word`, key interval 180 ms, replay strategy `n`',
	'- Started 2026-12-24 10:00:00 (Europe/Paris), 4 s, host box',
	''
];

test('a report without a phase is its heading alone', () => {
	assert.equal(renderMarkdown({ meta, summary: {} }), head.join('\n'));
});

/** A summary with every section, some figures missing. */
function everySection() {
	const row = (fields) => ({
		words: 1,
		maxTokens: 16,
		strategy: 'single',
		requests: 1,
		ttftMs: 2,
		ttftP95Ms: 3,
		firstCandidateMs: 4,
		allCandidatesMs: 5,
		allCandidatesP95Ms: 6,
		tokensPerCandidate: 7,
		decodeTokensPerSecond: 8,
		costVsSingle: 9,
		acceptance: 0.5,
		tokenSource: 'usage',
		unsupported: null,
		errors: 0,
		thinking: false,
		...fields
	});
	return {
		replay: {
			triggers: 1,
			abortedShare: 2,
			firstInTimeShare: 3,
			allInTimeShare: 4,
			ttftMs: 5,
			ttftP95Ms: 6,
			firstCandidateMs: 7,
			allCandidatesMs: 8,
			windowMs: null,
			wastedTokens: 10,
			wastedMs: undefined
		},
		sweep: [
			row({}),
			row({
				strategy: 'n',
				tokenSource: 'deltas',
				unsupported: 'why',
				errors: 2,
				thinking: true,
				maxTokens: null
			}),
			row({ strategy: 'branch', errors: 2 })
		],
		cache: {
			samples: 1,
			coldTtftMs: 2,
			extendedTtftMs: 3,
			identicalTtftMs: null,
			extendedOverCold: 1.5
		}
	};
}

test('every section is rendered with dashes for missing figures', () => {
	const markdown = renderMarkdown({ meta, summary: everySection() });
	assert.equal(
		markdown,
		[
			...head,
			'## Replay (typing with stale-request cancellation)',
			'',
			'| triggers | aborted | first in time | all in time | TTFT p50 | TTFT p95 | first cand. | all cand. | window p50 | wasted tokens | wasted ms |',
			'| -: | -: | -: | -: | -: | -: | -: | -: | -: | -: | -: |',
			'| 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | – | 10 | – |',
			'',
			'## Sweep (idle server; times in ms from the trigger)',
			'',
			'| words | max tok | strategy | req | TTFT p50 | TTFT p95 | first cand. | all cand. | all p95 | tok/cand | decode tok/s | cost vs 1 | acceptance | note |',
			'| -: | -: | :- | -: | -: | -: | -: | -: | -: | -: | -: | -: | -: | :- |',
			'| 1 | 16 | single | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 0.5 |  |',
			'| 1 | – | n | 1 | 2 | 3 | 4 | 5 | 6 | 7* | 8 | 9 | 0.5 | unsupported: why THINKING ON: times include reasoning tokens |',
			'| 1 | 16 | branch | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 0.5 | 2 error(s) |',
			'',
			'`*` token count from streamed deltas (a speculative server may send several tokens per delta).',
			'`cost vs 1` = time to all candidates / time to the single candidate at the same length.',
			'',
			'## Prefill reuse (1-token requests)',
			'',
			'| samples | cold TTFT | prefix + next word | identical | extended / cold |',
			'| -: | -: | -: | -: | -: |',
			'| 1 | 2 | 3 | – | 1.5 |',
			''
		].join('\n')
	);
});
