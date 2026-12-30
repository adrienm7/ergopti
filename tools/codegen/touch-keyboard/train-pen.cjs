// tools/codegen/touch-keyboard/train-pen.cjs

/**
 * ==============================================================================
 * MODULE: Training Of The Drawn Letters
 * DESCRIPTION:
 * Learns the weights that read a letter drawn with a finger (pen-net.cjs) from the
 * letters of forty writers, and tells how many letters of twenty others it reads.
 *
 * FEATURES & RATIONALE:
 * 1. The letters are those of « UJI Pen Characters (Version 2) » (F. Prat, M. Castro,
 *    D. Llorens, A. Marzal, J. Vilar, UCI Machine Learning Repository, 2009,
 *    https://doi.org/10.24432/C5FG8S), under CC BY 4.0. They are not kept here: the
 *    file ujipenchars2.txt of that page is the argument.
 * 2. The writers of its test part are never learned from, and chose nothing here.
 * 3. Drawn from a fixed seed: the same file gives the same weights.
 * 4. A capital is read as its small letter: the Shift key makes capitals.
 * 5. With --scores it learns nothing: it writes what the kept weights say of each letter
 *    of the twenty writers, one a line with its writer, for MeasurePen.java, which adds
 *    the words of the phone.
 *
 * USAGE:  node train-pen.cjs <ujipenchars2.txt> [--scores=<file to write>]
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { seeded } = require('../../lib/seeded-random.cjs');
const { Net, featuresOf, packed } = require('./pen-net.cjs');

const OUT = repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/pen.json');
const SOURCE_SHA256 = 'cc56f72f8477e763dd06a44746ba05a679e9232468aac93b3a7aad46a0300d61';
const LETTERS = 'abcdefghijklmnopqrstuvwxyzé';
const DIGITS = '0123456789';
/** Sizes compared on writers set apart from the forty: 64 read 0.2 % more of the letters, for a third more weights. */
const HIDDEN = 48;
/** Each letter is learned as it is, then this many times turned, leaned and stretched a little. */
const BENT = 8;
const ROUNDS = 20;
const BATCH = 128;
const SEED = 20261227;
/** The usual constants of Adam (Kingma and Ba 2015); the pace falls to nothing along half a cosine. */
const PACE = 2e-3;
const FIRST = 0.9;
const SECOND = 0.999;
const DECAY = 3e-4;
/** The share of the hidden cells kept at each letter: a net that leans on few of them reads new writers worse. */
const KEPT = 0.8;

/** Every letter and digit of the file: what it is, who wrote it, its strokes. */
function read(file) {
	const text = fs.readFileSync(file);
	const sum = crypto.createHash('sha256').update(text).digest('hex');
	if (sum !== SOURCE_SHA256) throw new Error(`${file}: another file, its SHA-256 is ${sum}`);
	const lines = text.toString('utf8').split('\n');
	return lines.flatMap((line, i) => {
		if (!line.startsWith('WORD')) return [];
		const [, character, writer] = line.trim().split(/\s+/);
		const target = (LETTERS + DIGITS).indexOf(character.toLowerCase());
		if (target < 0) return [];
		const count = Number(lines[i + 1].trim().split(/\s+/)[1]);
		const strokes = lines
			.slice(i + 2, i + 2 + count)
			.map((stroke) => stroke.split('#')[1].trim().split(/\s+/).map(Number));
		return [{ target, writer, tests: writer.startsWith('tst'), strokes }];
	});
}

/** A letter turned, leaned and stretched a little. */
function bend(strokes, normal) {
	const [angle, lean, wide] = [0.1 * normal(), 0.12 * normal(), Math.exp(0.1 * normal())];
	const [cos, sin] = [Math.cos(angle), Math.sin(angle)];
	const [a, b] = [cos * wide, cos * lean - sin / wide];
	const [c, d] = [sin * wide, sin * lean + cos / wide];
	return strokes.map((stroke) =>
		stroke.map((v, i) => (i % 2 ? c * stroke[i - 1] + d * v : a * v + b * stroke[i + 1]))
	);
}

/** Moves the weights against their slopes (Adam). */
class Adam {
	constructor(weights) {
		this.weights = weights;
		this.slopes = weights.map((w) => new Float32Array(w.length));
		this.means = weights.map((w) => new Float32Array(w.length));
		this.squares = weights.map((w) => new Float32Array(w.length));
		this.steps = 0;
	}

	step(pace) {
		this.steps++;
		const [first, second] = [1 - FIRST ** this.steps, 1 - SECOND ** this.steps];
		this.weights.forEach((w, part) => {
			const [slopes, means, squares] = [this.slopes[part], this.means[part], this.squares[part]];
			// The biases, every second part, are free.
			const decay = part % 2 ? 0 : DECAY;
			for (let i = 0; i < w.length; i++) {
				const slope = slopes[i] + decay * w[i];
				means[i] = FIRST * means[i] + (1 - FIRST) * slope;
				squares[i] = SECOND * squares[i] + (1 - SECOND) * slope * slope;
				w[i] -= (pace * (means[i] / first)) / (Math.sqrt(squares[i] / second) + 1e-8);
			}
			slopes.fill(0);
		});
	}
}

/** Adds the slopes of one letter. */
function learn(net, slopes, { letter, target }, random, share) {
	const middle = net.middle(letter);
	const mask = middle.map((v) => (random() < KEPT && v > 0 ? 1 / KEPT : 0));
	for (let i = 0; i < middle.length; i++) middle[i] *= mask[i];
	const scores = net.scores(middle);
	const [from, to] = net.setOf(target);
	const most = Math.max(...scores.subarray(from, to));
	const shares = scores.subarray(from, to).map((score) => Math.exp(score - most));
	const sum = shares.reduce((all, v) => all + v, 0);
	const behind = new Float32Array(middle.length);
	for (let o = from; o < to; o++) {
		const slope = (shares[o - from] / sum - (o === target ? 1 : 0)) * share;
		slopes[3][o] += slope;
		for (let i = 0, at = o; i < middle.length; i++, at += net.outputs) {
			behind[i] += slope * net.weights[2][at];
			slopes[2][at] += slope * middle[i];
		}
	}
	for (let i = 0; i < behind.length; i++) slopes[1][i] += behind[i] *= mask[i];
	for (let i = 0; i < letter.length; i++) {
		if (letter[i] === 0) continue;
		for (let o = 0, at = i * net.hidden; o < net.hidden; o++, at++)
			slopes[0][at] += letter[i] * behind[o];
	}
}

function train(letters) {
	const random = seeded(SEED);
	const normal = () => Math.sqrt(-2 * Math.log(1 - random())) * Math.cos(2 * Math.PI * random());
	const all = Array.from({ length: BENT + 1 }, (_, turn) =>
		letters.map(({ target, strokes }) => ({
			target,
			letter: featuresOf(turn === 0 ? strokes : bend(strokes, normal))
		}))
	).flat();
	const net = Net.random(LETTERS.length, DIGITS.length, HIDDEN, normal);
	const adam = new Adam(net.weights);
	for (let round = 0; round < ROUNDS; round++) {
		for (let i = all.length - 1; i > 0; i--) {
			const j = Math.floor(random() * (i + 1));
			[all[i], all[j]] = [all[j], all[i]];
		}
		for (let i = 0; i < all.length; i += BATCH) {
			const batch = all.slice(i, i + BATCH);
			for (const one of batch) learn(net, adam.slopes, one, random, 1 / batch.length);
			adam.step((PACE / 2) * (1 + Math.cos((Math.PI * round) / ROUNDS)));
		}
	}
	return net;
}

/** The share of the letters read right, and among the first three; then of the digits. */
function judge(net, letters) {
	const share = (some, among) => {
		const right = some.filter(({ target, strokes }) => {
			const scores = net.scores(net.middle(featuresOf(strokes)));
			const set = scores.subarray(...net.setOf(target));
			return set.filter((score) => score > scores[target]).length < among;
		});
		return Math.round((1000 * right.length) / some.length) / 10;
	};
	const digits = letters.filter(({ target }) => target >= LETTERS.length);
	const others = letters.filter(({ target }) => target < LETTERS.length);
	return { letters: share(others, 1), amongThree: share(others, 3), digits: share(digits, 1) };
}

/** What the kept weights say of each letter of the writers they did not learn from: writer, letter, a score for each. */
function scored(letters) {
	const net = Net.of(JSON.parse(fs.readFileSync(OUT, 'utf8')));
	const lines = letters
		.filter(({ tests, target }) => tests && target < LETTERS.length)
		.map(({ target, writer, strokes }) => {
			const scores = net.scores(net.middle(featuresOf(strokes))).subarray(0, LETTERS.length);
			return [writer, LETTERS[target], ...scores].join('\t');
		});
	return `${LETTERS}\n${lines.join('\n')}\n`;
}

function main([file, option]) {
	const letters = read(file);
	if (option !== undefined) {
		const to = /^--scores=(.+)$/.exec(option);
		if (to === null) throw new Error(`unknown option ${option}`);
		fs.writeFileSync(to[1], scored(letters));
		return;
	}
	const net = train(letters.filter(({ tests }) => !tests));
	const kept = { letters: LETTERS, digits: DIGITS, ...packed(net) };
	const figures = judge(
		Net.of(kept),
		letters.filter(({ tests }) => tests)
	);
	const said = {
		_comment:
			'Written by train-pen.cjs. Learned from « UJI Pen Characters (Version 2) » by F. Prat, M. Castro, D. Llorens, A. Marzal and J. Vilar (https://doi.org/10.24432/C5FG8S, CC BY 4.0): only the weights are here. The figures are the percent read right of the twenty writers it did not learn from.',
		figures,
		...kept
	};
	fs.writeFileSync(OUT, `${JSON.stringify(said, null, '\t')}\n`);
	console.log(figures);
}

main(process.argv.slice(2));
