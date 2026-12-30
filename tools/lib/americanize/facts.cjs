// tools/lib/americanize/facts.cjs

/**
 * ==============================================================================
 * MODULE: American English Codemod, Facts
 * DESCRIPTION:
 * Everything the plan asks of one file, read once, over the cores.
 *
 * FEATURES & RATIONALE:
 * 1. Lexing the whole tree is the slow part and each file stands alone, so workers
 *    share it.
 * ==============================================================================
 */

'use strict';

const { availableParallelism } = require('node:os');
const { Worker, isMainThread, parentPort, workerData } = require('node:worker_threads');
const { sourceBlocks } = require('../english-prose.cjs');
const {
	britishNames,
	britishVariables,
	britishWords,
	regularExpressions
} = require('../english-names.cjs');
const { readText } = require('../quality/literal-ratchet.cjs');
const { britishOf } = require('../../lint/check-american-english.cjs');
const { buildersOf, clashingWords, heldWords } = require('./names.cjs');
const { quotations } = require('./quotations.cjs');
const { isCode, isProduct, isText } = require('./surfaces.cjs');
const { proseEdits, shortTextEdits } = require('./texts.cjs');

const NO_BUILDER = { before: [], after: [] };

/** Everything the plan asks of one file, read once. Null when it holds nothing British. */
function readFacts(file, text) {
	const names = britishNames(text);
	const prose = britishOf(file, text);
	const built = isCode(file) ? buildersOf(text) : NO_BUILDER;
	if (names.length + prose.length + built.before.length + built.after.length === 0) return null;
	const parts =
		file.endsWith('.json') || file.endsWith('.md') ? [] : (sourceBlocks(file, text) ?? []).flat();
	const comments = parts.filter((part) => !isText(part));
	const texts = [...parts, ...regularExpressions(file, text)];
	const words = parts.length || isCode(file) ? britishWords(file, text) : [];
	return {
		built,
		names: names.map(({ index, name, american }) => ({
			name,
			american,
			inComment: comments.some(({ start, end }) => index >= start && index < end)
		})),
		words,
		variables: isCode(file) ? britishVariables(file, text) : [],
		held: heldWords(file, text, words, texts),
		clashing: isCode(file) ? clashingWords(text, words) : [],
		prose: [...proseEdits(file, text, parts), ...shortTextEdits(text, texts)],
		quoted: isProduct(file) ? [] : quotations(file, text, texts)
	};
}

/** Reads the facts of every file, over the cores. */
async function factsOf(texts) {
	const files = [...texts.keys()];
	const share = Math.max(1, availableParallelism());
	const lots = await Promise.all(
		Array.from({ length: share }, (_, turn) => {
			const lot = files.filter((_file, i) => i % share === turn);
			return new Promise((resolve, reject) => {
				const worker = new Worker(__filename, { workerData: { lot } });
				worker.once('message', resolve);
				worker.once('error', reject);
			});
		})
	);
	const read = new Map(lots.flat());
	return new Map(files.filter((file) => read.has(file)).map((file) => [file, read.get(file)]));
}

if (!isMainThread && workerData?.lot)
	parentPort.postMessage(
		workerData.lot
			.map((file) => [file, readFacts(file, readText(file))])
			.filter(([, fact]) => fact !== null)
	);

module.exports = { factsOf, readFacts };
