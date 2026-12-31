// tools/test/tools-codegen/t-z/train-pen.test.cjs

/**
 * ==============================================================================
 * MODULE: Training Of The Drawn Letters
 * DESCRIPTION:
 * Trains the weights on a file of a few strokes no hand could mix up, and reads
 * strokes of other writers with what is written.
 *
 * ROOT CAUSE ENCODED:
 * The letters of the test writers must never be learned from: the figures would
 * then praise weights that read no new hand. A slope with the wrong sign, or a
 * letter of the wrong set, also ends in a file that looks like any other.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const repoPaths = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');
const { seeded } = require(repoPaths.abs('tools.lib', 'seeded-random.cjs'));

const SCRIPT = path.join('touch-keyboard', 'train-pen.cjs');
const { Net, featuresOf } = require(
	repoPaths.abs('tools.codegen', 'touch-keyboard', 'pen-net.cjs')
);
const SOURCE = path.resolve('letters-of-writers.txt');
const OUT = repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/pen.json');

/** The SHA-256 the script asks of its file. */
const [, REVIEWED] = /SOURCE_SHA256 = '([0-9a-f]{64})'/.exec(
	fs.readFileSync(repoPaths.abs('tools.codegen', SCRIPT), 'utf8')
);
/** The computer's own sums, the reviewed one for the planted letters. */
const accepted = {
	createHash: () => ({ update: () => ({ digest: () => REVIEWED }) })
};

const SHAPES = {
	down: [[10, 0, 11, 40, 10, 80]],
	across: [[0, 10, 40, 11, 80, 10]],
	cross: [
		[0, 0, 80, 80],
		[80, 0, 0, 80]
	],
	corner: [[0, 0, 0, 80, 80, 80]]
};

/** One letter as the file of the writers has it. */
const written = (character, writer, strokes) =>
	[
		`WORD ${character} ${writer}`,
		`  NUMSTROKES ${strokes.length}`,
		...strokes.map((points) => `  POINTS ${points.length / 2} # ${points.join(' ')}`)
	].join('\n');

/** A file of writers to learn from and of one to read, whose third letter is drawn as another. */
function letters() {
	const learned = [1, 2, 3, 4].flatMap((writer) => {
		const who = `trn_W0${writer}-01`;
		const own = (strokes) => strokes.map((points) => points.map((v) => v * writer + writer));
		return [
			written('a', who, own(SHAPES.down)),
			written(writer % 2 ? 'b' : 'B', who, own(SHAPES.across)),
			written('0', who, own(SHAPES.cross)),
			written('1', who, own(SHAPES.corner)),
			// No letter of ours: neither learned nor counted.
			written('?', who, own(SHAPES.down))
		];
	});
	const read = [
		written('A', 'tst_W09-01', SHAPES.down),
		written('b', 'tst_W09-01', SHAPES.across),
		written('b', 'tst_W09-02', SHAPES.down),
		written('0', 'tst_W09-01', SHAPES.cross),
		written('1', 'tst_W09-01', SHAPES.corner),
		written('?', 'tst_W09-01', SHAPES.across)
	];
	return `// The letters of the writers\n${[...read, ...learned].join('\n')}\n`;
}

/** Trains on the planted letters, and hands back these inner functions. */
const train = (expose = []) =>
	load(SCRIPT, {
		files: { [SOURCE]: letters() },
		argv: [SOURCE],
		main: true,
		modules: { 'node:crypto': accepted },
		expose
	});

test('the weights read the letters of a writer they never learned from', () => {
	const run = train();
	assert.deepEqual([...run.writes.keys()], [OUT]);
	const text = run.writes.get(OUT);
	assert.ok(text.endsWith('}\n'));
	const kept = JSON.parse(text);
	// The « b » drawn as an « a » is missed, and « b » is still the next guess.
	assert.deepEqual(kept.figures, { letters: 66.7, amongThree: 100, digits: 100 });

	const net = Net.of(kept);
	const best = (strokes, set) => {
		const scores = net.scores(net.middle(featuresOf(strokes)));
		const [from, to] = net.setOf(set);
		const own = [...scores.subarray(from, to)];
		return (kept.letters + kept.digits)[from + own.indexOf(Math.max(...own))];
	};
	const [aLetter, aDigit] = [0, kept.letters.length];
	assert.equal(best(SHAPES.down, aLetter), 'a');
	assert.equal(best(SHAPES.across, aLetter), 'b');
	assert.equal(best(SHAPES.cross, aDigit), '0');
	assert.equal(best(SHAPES.corner, aDigit), '1');
});

test('a letter is bent without growing, and only turned when nothing else is drawn', () => {
	const { bend } = train(['bend']).internals;
	/** The drawn numbers, in the order they are asked for: the turn, the lean, the width. */
	const drawn = (...values) => {
		const left = [...values];
		return () => left.shift();
	};
	const square = [
		[10, 0, 0, 10],
		[3, 4, 5, 6]
	];
	assert.deepEqual(bend(square, drawn(0, 0, 0)), square);
	const [[ax, ay, bx, by]] = bend(square, drawn(2, 0, 0));
	const close = (value, wanted) => assert.ok(Math.abs(value - wanted) < 1e-9, `${value}`);
	close(Math.hypot(ax, ay), 10);
	close(Math.hypot(bx, by), 10);
	close(ax * bx + ay * by, 0);
	// Whatever is drawn, the square keeps its area.
	const [[cx, cy, dx, dy]] = bend(square, drawn(-1.5, 2, 1));
	close(cx * dy - cy * dx, 100);
	assert.ok(Math.abs(Math.hypot(cx, cy) - 10) > 0.5);
});

test('each slope is how much the loss changes with its weight', () => {
	const { learn, KEPT } = train(['learn', 'KEPT']).internals;
	const random = seeded(11);
	const [letterCount, digitCount, hidden] = [3, 2, 12];
	const net = Net.random(letterCount, digitCount, hidden, () => 2 * random() - 1);
	const letter = featuresOf(SHAPES.corner);
	for (const target of [1, letterCount + 1]) {
		/** How badly the net reads this letter among its own set, every hidden cell kept. */
		const loss = () => {
			const [from, to] = net.setOf(target);
			const scores = [...net.scores(net.middle(letter).map((v) => v / KEPT))];
			const own = scores.slice(from, to).reduce((sum, score) => sum + Math.exp(score), 0);
			return Math.log(own) - scores[target];
		};
		const slopes = net.weights.map((weights) => new Float32Array(weights.length));
		learn(net, slopes, { letter, target }, () => 0, 1);
		net.weights.forEach((weights, part) => {
			// The largest ones of each part: the others are lost in the rounding of 32 bits.
			const largest = [...slopes[part].keys()].sort(
				(a, b) => Math.abs(slopes[part][b]) - Math.abs(slopes[part][a])
			);
			assert.notEqual(slopes[part][largest[0]], 0);
			for (const at of largest.slice(0, 3)) {
				const [kept, step] = [weights[at], 1 / 64];
				weights[at] = kept + step;
				const above = loss();
				weights[at] = kept - step;
				const change = (above - loss()) / (2 * step);
				weights[at] = kept;
				const slope = slopes[part][at];
				assert.ok(
					Math.abs(change - slope) < 0.02 * Math.abs(slope) + 1e-4,
					`${part}: ${change}, ${slope}`
				);
			}
		});
	}
});

test('another file than the reviewed one is refused by its sum', () => {
	const text = letters();
	const sum = crypto.createHash('sha256').update(text).digest('hex');
	assert.throws(() => load(SCRIPT, { files: { [SOURCE]: text }, argv: [SOURCE], main: true }), {
		message: `${SOURCE}: another file, its SHA-256 is ${sum}`
	});
});
