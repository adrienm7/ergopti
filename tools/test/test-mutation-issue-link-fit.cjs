// tools/test/test-mutation-issue-link-fit.cjs

/**
 * ==============================================================================
 * MODULE: Issue Report Line Fitting Contract
 * DESCRIPTION:
 * Pins how the pasted report is bounded to GitHub's issue body limit: whole
 * lines, a UTF-8 byte budget, a code block never left open, and an ending that
 * says where the rest is.
 *
 * FEATURES & RATIONALE:
 * 1. Every budget from too small to large enough is replayed and compared with
 *    an exhaustive search that measures each candidate with Buffer, so no
 *    boundary is sampled.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const paths = require('../lib/repo-paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const SOURCE = path.join(paths.REPO_ROOT, paths.rel('lab.ui'), 'issue_link.js');
const sandbox = withMutant({ window: {} });
vm.runInContext(fs.readFileSync(SOURCE, 'utf8'), vm.createContext(sandbox), { filename: SOURCE });
const { fitLines } = sandbox.window.ErgoptiIssueLink;

const MARKER = '[…]';
const NOTE = 'The rest is in the saved file';
const ENDING = `${MARKER}\n\n${NOTE}`;
const FENCE = '```';

// ===================================
// ===================================
// ======= 1/ A Text That Fits =======
// ===================================
// ===================================

// Each UTF-8 length step on both sides: one byte less no longer fits
for (const [ch, bytes] of [
	['a', 1],
	['\u007f', 1],
	['\u0080', 2],
	['\u07ff', 2],
	['\u0800', 3],
	['\uffff', 3],
	['\u{10000}', 4],
	['\u{10ffff}', 4],
	['\ud800', 3]
]) {
	const text = ch.repeat(3);
	assert.equal(fitLines(text, bytes * 3, MARKER, NOTE), text, `${bytes} byte(s) each`);
	assert.throws(
		() => fitLines(text, bytes * 3 - 1, MARKER, NOTE),
		(error) =>
			error.message === `issue_link: not one line fits ${bytes * 3 - 1} bytes with its ending`
	);
}
assert.equal(fitLines('', 0, MARKER, NOTE), '');
assert.equal(fitLines(1234, 4, MARKER, NOTE), '1234');

// ===============================
// ===============================
// ======= 2/ Every Budget =======
// ===============================
// ===============================

/**
 * The longest candidate that fits: a prefix of whole lines, its open code
 * block closed, or its last line dropped when that line opens the block.
 * @param {string} text
 * @param {number} budget
 * @returns {string|null} Null when nothing fits.
 */
function longestThatFits(text, budget) {
	const fits = (candidate) => Buffer.byteLength(candidate, 'utf8') <= budget;
	if (fits(text)) return text;
	const lines = text.split('\n');
	for (let count = lines.length - 1; count >= 1; count--) {
		const kept = lines.slice(0, count);
		const fences = kept.filter((line) => line.startsWith(FENCE)).length;
		const open = fences % 2 === 1;
		if (open && kept[count - 1].startsWith(FENCE)) kept.pop();
		else if (open) kept.push(FENCE);
		if (kept.length === 0) continue;
		const candidate = `${kept.join('\n')}\n${ENDING}`;
		if (fits(candidate)) return candidate;
	}
	return null;
}

const TEXTS = [
	'one\ntwo é\nthree 😀\nfour and a longer line to end this text with some words',
	`intro\n${FENCE}json\n{ "a": 1 }\n{ "b": "é" }\n${FENCE}\nafter\nthe last line is rather long, so it is cut first`,
	`${FENCE}\nfirst code line\nsecond\n${FENCE}\n${FENCE}\nthird\n${FENCE}\nand then a tail that is long enough to be cut`,
	`a ${FENCE} inline fence opens nothing\nb\n ${FENCE}\nc\nand then a tail that is long enough to be cut off`,
	`\n\nblank lines first\n\n${FENCE}\nx\nand then a tail that is long enough to be cut off here`
];

for (const text of TEXTS) {
	const outcomes = new Set();
	for (let budget = 0; budget <= Buffer.byteLength(text, 'utf8') + 1; budget++) {
		const expected = longestThatFits(text, budget);
		outcomes.add(expected);
		if (expected === null) {
			assert.throws(
				() => fitLines(text, budget, MARKER, NOTE),
				(error) =>
					error.message === `issue_link: not one line fits ${budget} bytes with its ending`,
				`budget ${budget}`
			);
		} else {
			assert.equal(fitLines(text, budget, MARKER, NOTE), expected, `budget ${budget}`);
		}
	}
	assert.ok(
		outcomes.has(null) && outcomes.has(text) && outcomes.size >= 4,
		`the sweep met a refusal, cuts and the whole text (${outcomes.size} outcomes)`
	);
}

// One cut inside a code block, spelled out
assert.equal(
	fitLines(`${FENCE}\ncode\n${'x'.repeat(200)}\n${FENCE}`, 60, MARKER, NOTE),
	`${FENCE}\ncode\n${FENCE}\n${ENDING}`
);

console.log('[OK] issue report line fitting contract');
