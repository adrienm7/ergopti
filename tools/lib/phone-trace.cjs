// tools/lib/phone-trace.cjs

/**
 * ==============================================================================
 * MODULE: Traces of the Phone Keyboards
 * DESCRIPTION:
 * Reads a file of logs that a phone keyboard sent (Ergopti-logs_….jsonl.gz: a
 * line of JSON each, docs in packages/features/touch-keyboard/docs/logs.md) and
 * replays it: which touch wrote which letter, what became of it, and so which
 * key each finger aimed at.
 *
 * FEATURES & RATIONALE:
 * 1. The key a finger aimed at is never logged: it is found from what the user
 *    did next. A letter typed again after Backspace, or changed by a correction
 *    they kept, was aimed at the letter that stayed.
 * 2. What was sent is private: nothing here writes a file.
 * ==============================================================================
 */

'use strict';

const zlib = require('node:zlib');

/** The versions of the format this reader knows (tuning.json logs.format). */
const FORMATS = Object.freeze([1]);
/** A batch cut by the end of a process breaks the stream: what stands before it is read. */
const SYNC = { finishFlush: zlib.constants.Z_SYNC_FLUSH };

/**
 * The lines of a file of logs.
 * @param {Buffer} bytes The file, compressed or not.
 * @returns {object[]} Each line, the header first.
 * @throws {Error} When it is no such file, or one of a version unknown here.
 */
function readLines(bytes) {
	const isPacked = bytes[0] === 0x1f && bytes[1] === 0x8b;
	const text = (isPacked ? zlib.gunzipSync(bytes, SYNC) : bytes).toString('utf8');
	const rows = text.split('\n').filter(Boolean);
	const lines = rows.map((row, index) => {
		try {
			return JSON.parse(row);
		} catch (error) {
			// The very last line may be cut, with its batch.
			if (index === rows.length - 1 && index > 0) return null;
			throw new Error(`line ${index + 1} is no JSON: ${error.message}`, { cause: error });
		}
	});
	const [header] = lines;
	if (header?.k !== 'header') throw new Error('the first line is no header of a phone keyboard');
	if (!FORMATS.includes(header.format))
		throw new Error(`format ${header.format} is unknown: this reader knows ${FORMATS.join(', ')}`);
	return lines.filter(Boolean);
}

/** Letter by letter, whatever its case: a capital comes from Shift, not from another key. */
const lettersOf = (text) => [...text.normalize('NFC').toLowerCase()];

/**
 * How a word typed became another one.
 * @param {string} typed What the keys wrote.
 * @param {string} good What stayed.
 * @returns {{kind: string, at: number[]}} The kind (wrong, missing, extra, swapped, other) and the letters it touches.
 */
function editOf(typed, good) {
	const [a, b] = [lettersOf(typed), lettersOf(good)];
	const differ = a.flatMap((letter, i) => (letter === b[i] ? [] : [i]));
	if (a.length === b.length) {
		const [i, j] = differ;
		if (differ.length === 2 && j === i + 1 && a[i] === b[j] && a[j] === b[i])
			return { kind: 'swapped', at: differ };
		return { kind: 'wrong', at: differ };
	}
	const [long, short] = a.length > b.length ? [a, b] : [b, a];
	if (long.length === short.length + 1) {
		const at = long.findIndex((letter, i) => letter !== short[i]);
		if (long.toSpliced(at, 1).join('') === short.join(''))
			return { kind: a.length > b.length ? 'extra' : 'missing', at: [at] };
	}
	return { kind: 'other', at: [] };
}

/** The moment of a line, from the clock of its session: « 2026-12-31 10:00:00:000 », and its day. */
function clockOf(session) {
	const [day, time] = session.at.split(' ');
	const [h, m, s, ms] = time.split(':').map(Number);
	const start = Date.UTC(
		...day.split('-').map((n, i) => Number(n) - (i === 1 ? 1 : 0)),
		h,
		m,
		s,
		ms
	);
	return (at) => new Date(start + at - session.ms).toISOString().replace('T', ' ').replace('Z', '');
}

/** The keys of a board by the letter they write. */
const signsOf = (board) =>
	new Map((board?.keys ?? []).filter(([, sign]) => sign).map((key) => [key[1], key]));

/** The middle of a key, in pixels. */
function centerOf([, , left, top, width, height], [, , x, y, unit, row]) {
	return [x + (left + width / 2) * unit, y + (top + height / 2) * row];
}

/** How many keys apart two letters stand on a board; endless when one of them has no key there. */
function distanceOf(board, one, other) {
	const signs = signsOf(board);
	const [a, b] = [signs.get(one), signs.get(other)];
	if (!a || !b) return Infinity;
	const [[ax, ay], [bx, by]] = [centerOf(a, board.frame), centerOf(b, board.frame)];
	return Math.hypot((ax - bx) / board.frame[4], (ay - by) / board.frame[5]);
}

/** Farther than this, in keys, another letter was meant from the start: the finger did not slip. */
const SLIP_KEYS = 1.6;
/** With more letters changed than this in a word typed again, the user changed their mind. */
const RETYPED_MOST = 2;
const LETTER = /\p{L}/u;
const IN_WORD = /[\p{L}'’-]/u;
const ENDS_WORD = /[\s.,;:!?…]/;

/** The writing of a trace, letter by letter, with the touch that wrote each. */
class Replay {
	touches = [];
	words = [];
	counts = { letters: 0, erased: 0, mended: 0, refused: 0, bar: 0, slides: 0, counted: 0 };
	/** The letters before the cursor that the trace knows. */
	text = [];
	/** The letters erased since, the leftmost last: the next ones take their places. */
	undone = [];
	/** The letters typed where another one stood. */
	retyped = [];
	mended = [];
	boards = new Map();
	/** What the field takes and what Enter does there; undefined in a file that does not say. */
	field = undefined;
	/** The touches by number: a line that a touch wrote comes before its own. */
	byNumber = new Map();

	touchOf(number) {
		if (!this.byNumber.has(number)) this.byNumber.set(number, { n: number });
		return this.byNumber.get(number);
	}

	/** Forgets what stands before the cursor: another field, or a text that was only counted. */
	leave() {
		this.settle();
		this.text = [];
		this.undone = [];
		this.mended = [];
	}

	cut(count) {
		return this.text.splice(Math.max(0, this.text.length - count));
	}

	/** Decides what the letters typed again in this word say of the touches they replaced. */
	settle() {
		const pairs = this.retyped.filter(({ after }) => this.text.includes(after));
		this.retyped = [];
		const isSwap = pairs.some(
			({ before, after }, i) =>
				before.letter === pairs[i + 1]?.after.letter && after.letter === pairs[i + 1]?.before.letter
		);
		if (isSwap || pairs.length > RETYPED_MOST) return;
		for (const { before, after } of pairs) {
			// The letter erased comes right after the new one: the new one was missing, no finger slipped.
			const next = this.text[this.text.indexOf(after) + 1];
			if (next?.letter !== before.letter) before.touch.meant = after.letter.toLowerCase();
		}
	}

	endWord(by) {
		this.settle();
		let from = this.text.length - 1;
		while (from > 0 && IN_WORD.test(this.text[from - 1].letter)) from--;
		const word = this.text
			.slice(Math.max(0, from), -1)
			.map(({ letter }) => letter)
			.join('');
		if (LETTER.test(word)) this.words.push({ text: word, by });
	}

	write({ by, gone, text = '', length = 0, touch, word }) {
		if (by === 'key') return this.type(gone, text, touch, word);
		if (by === 'correction') return this.correct(gone, text);
		if (length > 0) {
			this.counts.counted += length;
			return this.leave();
		}
		// A word of the bar, a slide, or what Backspace gives back: no letter of it is the work of one key.
		this.settle();
		this.replaced(this.cut(gone));
		this.undone = [];
		this.text.push(...[...text.normalize('NFC')].map((letter) => ({ letter })));
		if (by === 'bar') this.counts.bar++;
		if (by === 'slide') this.counts.slides++;
		if (ENDS_WORD.test(text.at(-1) ?? '')) this.endWord(by);
	}

	type(gone, text, number, word) {
		this.cut(gone);
		for (const letter of text.normalize('NFC')) {
			const after = { letter, touch: number && this.touchOf(number), word };
			const before = this.undone.pop();
			this.text.push(after);
			// Another word took the place of this one: its letters say nothing of those erased.
			const isSame = before?.word === undefined || before.word === word;
			if (before?.touch && isSame && LETTER.test(letter) && before.letter !== letter)
				this.retyped.push({ before, after });
			this.counts.letters++;
			if (ENDS_WORD.test(letter)) {
				this.undone = [];
				this.endWord('key');
			}
		}
	}

	/** A word that had ended and is written again another way counts once, as it stands. */
	replaced(before) {
		if (ENDS_WORD.test(before.at(-1)?.letter ?? '')) this.words.pop();
	}

	correct(gone, text) {
		const before = this.cut(gone);
		this.replaced(before);
		const letters = [...text.normalize('NFC')];
		// The sign that ended the word may be written with the correction.
		const isAligned = letters.length - before.length === 0 || letters.length - before.length === 1;
		this.text.push(
			...letters.map((letter, i) => ({ letter, touch: isAligned ? before[i]?.touch : undefined }))
		);
		this.undone = [];
		if (ENDS_WORD.test(letters.at(-1) ?? '')) this.endWord('correction');
	}

	erase() {
		this.counts.erased++;
		this.undone.push(...this.cut(1));
	}

	mend({ typed, good }) {
		this.counts.mended++;
		const edit = editOf(typed, good);
		const slips = [];
		this.mended.push({ typed, slips });
		if (edit.kind !== 'wrong' || edit.at.length > RETYPED_MOST) return;
		const from = this.text
			.map(({ letter }) => letter)
			.join('')
			.lastIndexOf(typed.normalize('NFC'));
		if (from < 0) return;
		for (const i of edit.at) {
			const { touch } = this.text[from + i];
			if (!touch) continue;
			slips.push({ touch, meant: touch.meant });
			touch.meant = lettersOf(good)[i];
		}
	}

	/** The keyboard was wrong: these fingers fell where they aimed. */
	refuse({ typed }) {
		this.counts.refused++;
		const at = this.mended.findLastIndex((one) => one.typed === typed);
		if (at < 0) return;
		for (const { touch, meant } of this.mended.splice(at, 1)[0].slips) touch.meant = meant;
	}

	/** A finger that left the screen: its line comes after those it wrote. */
	lift(line, at) {
		const touch = Object.assign(this.touchOf(line.n), line, {
			at,
			on: this.boards.get(line.board),
			field: this.field
		});
		this.touches.push(touch);
	}
}

/**
 * Replays the typing of a trace.
 * @param {object[]} lines What readLines gave.
 * @returns {{touches: object[], words: object[], counts: object}} Each touch, with the letter it aimed at (« meant »)
 *     when what followed tells that the finger slipped, each word that ended, and how much was written and erased.
 */
function replay(lines) {
	const all = new Replay();
	let clock = () => '';
	let run;
	const kinds = {
		session(line) {
			clock = clockOf(line);
			all.leave();
			all.field = line.field && `${line.field}, ${line.enter}`;
			if (line.run === run) return;
			// Another process, or the logs turned on again: the touches and the boards count from one.
			run = line.run;
			all.byNumber.clear();
			all.boards.clear();
		},
		board: (line) => all.boards.set(line.board, line),
		touch: (line) => all.lift(line, clock(line.ms)),
		write: (line) => all.write(line),
		erase: () => all.erase(),
		mend: (line) => all.mend(line),
		refuse: (line) => all.refuse(line)
	};
	for (const line of lines) kinds[line.k]?.(line);
	all.settle();
	for (const touch of all.touches) {
		if (touch.meant === undefined) delete touch.meant;
		else if (distanceOf(touch.on, signOf(touch), touch.meant) > SLIP_KEYS) {
			// The mistake was in the head, not in the finger.
			touch.spelled = touch.meant;
			delete touch.meant;
		}
	}
	return { touches: all.touches, words: all.words, counts: all.counts };
}

/** The letter of the key a touch hit; empty for a key without one. */
function signOf(touch) {
	return touch.on?.keys.find(([key]) => key === touch.key)?.[1] ?? '';
}

module.exports = Object.freeze({ centerOf, clockOf, editOf, readLines, replay, signOf, signsOf });
