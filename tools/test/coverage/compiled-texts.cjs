// tools/test/coverage/compiled-texts.cjs

/**
 * ==============================================================================
 * MODULE: Compiled Texts
 * DESCRIPTION:
 * Finds, in a text V8 ran, the components and the scripts it was compiled or
 * bundled from, and where each place of theirs went.
 *
 * FEATURES & RATIONALE:
 * 1. The map of a bundle leads to what the bundler was given: a script as it is
 *    written, or the JavaScript of a component. The compiler's own map then leads
 *    from there to the component.
 * 2. The harness writes the matches of `import.meta.glob` into a text before it
 *    runs. Such a text is known by its name, and followed line by line: a line
 *    that is not the compiler's own is no place of the source.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { inlineMap, segmentsOf } = require('./source-map.cjs');

const digest = (text) => createHash('sha256').update(text).digest('hex');

// A shorter line, such as a brace, is only the next one: it is found anywhere.
const TELLING_LENGTH = 12;
const GLOB = 'import.meta.glob(';
/** No length: the line is another one. */
const LOST = -1;

/** The index of the first pair whose first number is not under a value. */
function firstFrom(pairs, value) {
	let [low, high] = [0, pairs.length];
	while (low < high) {
		const middle = (low + high) >> 1;
		if (pairs[middle][0] < value) low = middle + 1;
		else high = middle;
	}
	return low;
}

/** Finds the places a source's place went, given « place in the source, place in the text » pairs. */
function finder(pairs) {
	pairs.sort((a, b) => a[0] - b[0]);
	return (offset, end = offset + 1) => {
		const first = firstFrom(pairs, offset);
		if (first === pairs.length || pairs[first][0] >= end) return [];
		const places = [];
		for (let index = first; pairs[index]?.[0] === pairs[first][0]; index += 1)
			places.push(pairs[index][1]);
		return places;
	};
}

/** The offsets of each line of a text. */
function linesOf(text) {
	let at = 0;
	return text.split('\n').map((line) => {
		const start = at;
		at += line.length + 1;
		return { line, start };
	});
}

/** How far a line is still the original one: the bundler writes a glob's files in its place. */
function keptLength(line, original) {
	if (line === original) return line.length;
	const at = original.indexOf(GLOB);
	return at >= TELLING_LENGTH && line.startsWith(original.slice(0, at)) ? at : LOST;
}

/** The lines a changed text kept, in order: where each is in it and in the original. */
function keptLines(changed, original) {
	const theirs = linesOf(original);
	const kept = [];
	let next = 0;
	for (const { line, start } of linesOf(changed)) {
		const telling = line.trim().length >= TELLING_LENGTH;
		const last = telling ? theirs.length : Math.min(next + 1, theirs.length);
		let index = next;
		let length = LOST;
		while (index < last && (length = keptLength(line, theirs[index].line)) === LOST) index += 1;
		if (index === last) continue;
		kept.push([start, theirs[index].start, length]);
		next = index + 1;
	}
	return kept;
}

/** Moves the pairs « place in a changed text, place elsewhere » to the original text. */
function moved(pairs, kept) {
	return pairs.flatMap(([from, at]) => {
		const next = firstFrom(kept, from + 1);
		if (next === 0) return [];
		const [start, own, length] = kept[next - 1];
		return from - start <= length ? [[own + from - start, at]] : [];
	});
}

/** The pairs of a component: each place of its JavaScript is told by the segment it is in. */
function through(pairs, segments) {
	return pairs.flatMap(([from, at]) => {
		const next = firstFrom(segments, from + 1);
		return next === 0 ? [] : [[segments[next - 1][1], at]];
	});
}

/** The texts the measured sources become. */
class CompiledTexts {
	/** @param {{file: string, text: string, compiled: {code: string, segments: [number, number][]}[]}[]} sources The sources read. */
	constructor(sources) {
		this.sources = sources;
		this.written = new Map(sources.map((source) => [digest(source.text), source]));
		this.made = new Map(
			sources.flatMap((source) =>
				source.compiled.map(({ code, segments }) => [digest(code), { source, segments }])
			)
		);
		this.byName = Map.groupBy(sources, ({ file }) => file.split('/').at(-1));
	}

	/** The places of the sources in a text, or null when no map tells them. */
	placesIn(sha, text, address) {
		const made = this.made.get(sha);
		if (made) {
			const pairs = made.segments.map(([at, from]) => [from, at]);
			return [{ source: made.source, placed: finder(pairs) }];
		}
		const map = inlineMap(text);
		if (map) return this.bundled(map, text);
		const source = this.named(address);
		if (!source?.compiled.length) return null;
		// The code the server runs: each segment, where its line went.
		const [{ code, segments }] = source.compiled;
		const kept = keptLines(text, code).map(([start, own, length]) => [own, start, length]);
		kept.sort((a, b) => a[0] - b[0]);
		const swapped = moved(segments, kept);
		return [{ source, placed: finder(swapped.map(([at, from]) => [from, at])) }];
	}

	/** The source an address or a relative path ends with, the deepest when several do. */
	named(address) {
		const bare = address.replace(/[?#].*$/, '');
		const name = bare.startsWith('file:') ? decodeURIComponent(bare) : bare;
		const found = this.byName.get(name.split('/').at(-1)) || [];
		const own = found.filter(({ file }) => name.endsWith(`/${file}`));
		return own.sort((one, other) => other.file.length - one.file.length)[0];
	}

	/** The places of the sources in a bundle. */
	bundled(map, text) {
		const contents = map.sourcesContent || [];
		const bySource = Map.groupBy(segmentsOf(map, text, contents), ({ source }) => source);
		return [...bySource].flatMap(([number, segments]) => {
			const pairs = segments.map(({ from, at }) => [from, at]);
			const place = this.placeOf(contents[number], map.sources[number], pairs);
			return place ? [place] : [];
		});
	}

	/** Where what a bundler was given comes from. */
	placeOf(content, name, pairs) {
		const sha = digest(content);
		const written = this.written.get(sha);
		if (written) return { source: written, placed: finder(pairs) };
		const made = this.made.get(sha);
		if (made) return { source: made.source, placed: finder(through(pairs, made.segments)) };
		const source = this.named(name);
		if (!source) return null;
		const { code, segments } = source.compiled.at(-1) || { code: source.text };
		const own = moved(pairs, keptLines(content, code));
		return { source, placed: finder(segments ? through(own, segments) : own) };
	}
}

module.exports = { CompiledTexts };
