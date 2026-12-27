// tools/codegen/touch-keyboard/pen-net.cjs

/**
 * ==============================================================================
 * MODULE: Letters Drawn With A Finger
 * DESCRIPTION:
 * What the phone reads of a letter drawn with a finger (Pen.java does the same), for
 * the training of its weights (train-pen.cjs) and for the tests.
 *
 * FEATURES & RATIONALE:
 * 1. A letter is where its lines go and in which direction, on a grid laid over it: its
 *    size, its place and the number of its strokes do not matter.
 * 2. One hidden layer reads the grid. Letters and digits share it, and only one of the
 *    two sets is asked for at a time.
 * ==============================================================================
 */

'use strict';

/** The cells of the grid along a side, and the directions of a line. */
const GRID = 6;
const TURNS = 8;
/** A line is cut in steps of this share of the larger side of the letter. */
const CUTS = 24;
/** What tells the whole: where it begins and ends, its width and height, its strokes, its length. */
const WHOLE = 8;
const INPUTS = GRID * GRID * TURNS + WHOLE;
const MANY_STROKES = 4;
const LONG = 6;

/** The box around the strokes: its middle and its two sides. */
function boxOf(strokes) {
	const [xs, ys] = [0, 1].map((axis) =>
		strokes.flatMap((stroke) => stroke.filter((_, i) => i % 2 === axis))
	);
	const [left, right] = [Math.min(...xs), Math.max(...xs)];
	const [top, bottom] = [Math.min(...ys), Math.max(...ys)];
	const side = Math.max(right - left, bottom - top, 1e-6);
	return {
		x: (left + right) / 2,
		y: (top + bottom) / 2,
		side,
		width: (right - left) / side,
		height: (bottom - top) / side
	};
}

/** Lays one step of a line on the four cells around it and on the two directions near its own. */
function lay(grid, x, y, turn, length) {
	const column = Math.min(Math.max(x * GRID - 0.5, 0), GRID - 1 - 1e-6);
	const row = Math.min(Math.max(y * GRID - 0.5, 0), GRID - 1 - 1e-6);
	const [left, top] = [Math.floor(column), Math.floor(row)];
	const first = Math.floor(turn) % TURNS;
	const beyond = turn - Math.floor(turn);
	for (const [cell, across] of [
		[left, 1 - (column - left)],
		[left + 1, column - left]
	])
		for (const [line, down] of [
			[top, 1 - (row - top)],
			[top + 1, row - top]
		]) {
			const at = (line * GRID + cell) * TURNS;
			grid[at + first] += length * across * down * (1 - beyond);
			grid[at + ((first + 1) % TURNS)] += length * across * down * beyond;
		}
}

/**
 * What a letter is, for the weights.
 * @param {number[][]} strokes Each one its points, x then y, down the page.
 * @returns {Float32Array} INPUTS numbers.
 */
function featuresOf(strokes) {
	const box = boxOf(strokes);
	const out = new Float32Array(INPUTS);
	let total = 0;
	for (const stroke of strokes)
		for (let i = 2; i < stroke.length; i += 2) {
			const [x, y] = [stroke[i - 2], stroke[i - 1]];
			const [dx, dy] = [(stroke[i] - x) / box.side, (stroke[i + 1] - y) / box.side];
			const length = Math.hypot(dx, dy);
			if (length === 0) continue;
			total += length;
			const steps = Math.max(1, Math.ceil(length * CUTS));
			const turn = ((Math.atan2(dy, dx) / (2 * Math.PI) + 1) * TURNS) % TURNS;
			for (let j = 0; j < steps; j++) {
				const share = (j + 0.5) / steps;
				lay(
					out,
					(x - box.x) / box.side + 0.5 + dx * share,
					(y - box.y) / box.side + 0.5 + dy * share,
					turn,
					length / steps
				);
			}
		}
	const cells = INPUTS - WHOLE;
	for (let i = 0; i < cells; i++) out[i] = Math.sqrt(out[i]);
	const last = strokes.at(-1);
	out.set(
		[
			(strokes[0][0] - box.x) / box.side,
			(strokes[0][1] - box.y) / box.side,
			(last.at(-2) - box.x) / box.side,
			(last.at(-1) - box.y) / box.side,
			box.width - 0.5,
			box.height - 0.5,
			Math.min(strokes.length, MANY_STROKES) / MANY_STROKES,
			Math.min(total, LONG) / LONG
		],
		cells
	);
	return out;
}

/** One step through a layer: what comes in, by the weights, added to the bias. */
function through(input, bias, weights) {
	const out = Float32Array.from(bias);
	for (let i = 0; i < input.length; i++) {
		if (input[i] === 0) continue;
		for (let o = 0, at = i * out.length; o < out.length; o++, at++)
			out[o] += input[i] * weights[at];
	}
	return out;
}

/** The weights: from the grid to the hidden cells with their bias, then from these to the characters with theirs. */
class Net {
	constructor(letters, digits, weights) {
		this.letters = letters;
		this.outputs = letters + digits;
		this.weights = weights;
		this.hidden = weights[1].length;
	}

	static random(letters, digits, hidden, normal) {
		const layer = (inputs, outputs) =>
			Float32Array.from({ length: inputs * outputs }, () => normal() / Math.sqrt(inputs));
		const outputs = letters + digits;
		return new Net(letters, digits, [
			layer(INPUTS, hidden),
			new Float32Array(hidden),
			layer(hidden, outputs),
			new Float32Array(outputs)
		]);
	}

	/** Back from `packed`. */
	static of({ letters, digits, first, second }) {
		return new Net(letters.length, digits.length, [...unpack(first), ...unpack(second)]);
	}

	/** Which outputs belong to the set of this one. */
	setOf(target) {
		return target < this.letters ? [0, this.letters] : [this.letters, this.outputs];
	}

	middle(letter) {
		return through(letter, this.weights[1], this.weights[0]).map((v) => Math.max(0, v));
	}

	scores(middle) {
		return through(middle, this.weights[3], this.weights[2]);
	}
}

const DIGITS_KEPT = 6;
const short = (values) => Array.from(values, (v) => Number(v.toPrecision(DIGITS_KEPT)));

/** A layer with a byte for each weight and one scale for a column. */
function pack(weights, bias) {
	const outputs = bias.length;
	const scales = new Float32Array(outputs);
	weights.forEach((weight, i) => {
		scales[i % outputs] = Math.max(scales[i % outputs], Math.abs(weight) / 127);
	});
	const bytes = Int8Array.from(weights, (weight, i) => Math.round(weight / scales[i % outputs]));
	return {
		scales: short(scales),
		bias: short(bias),
		weights: Buffer.from(bytes.buffer).toString('base64')
	};
}
function unpack({ scales, bias, weights }) {
	const bytes = new Int8Array(Buffer.from(weights, 'base64'));
	return [Float32Array.from(bytes, (byte, i) => byte * scales[i % scales.length]), bias];
}

/** The weights as pen.json keeps them. */
const packed = ({ weights: [first, firstBias, second, secondBias] }) => ({
	first: pack(first, firstBias),
	second: pack(second, secondBias)
});

module.exports = { INPUTS, Net, featuresOf, packed };
