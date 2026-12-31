// tools/lib/modules/move-fixups.cjs

/**
 * ==============================================================================
 * MODULE: Move Fixups
 * DESCRIPTION:
 * What a replayed move must carry besides the paths it rewrites: the listed
 * replacements no rule derives, the sha256 pins of every file it changed, and the
 * prints of the French READMEs whose English page it changed. A pin follows its
 * file only when it was right before the move; one that was already stale is left
 * for the gate that reads it.
 * A projection is the pin of an earlier text a test rebuilds from a live file: it
 * is rebuilt here the same way, so it follows the file too.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { globToRegExp } = require('../quality/literal-ratchet.cjs');
const { readmeParts } = require('../site/site-content.cjs');
const { stampReadme } = require('./readme-translation.cjs');

const HEX64 = /(?<![0-9a-f])[0-9a-f]{64}(?![0-9a-f])/g;
// A projected source is a few hundred KiB at most.
const PROJECTION_BYTES = 16 * 1024 * 1024;
const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

const CONFIG_KEYS = require.resolve('../drivers/config-key-tokens.cjs');

/** A checkout file as text, or null when it is missing or binary. */
function readAt(root, rel) {
	const abs = path.join(root, rel);
	if (!fs.existsSync(abs) || !fs.lstatSync(abs).isFile()) return null;
	const bytes = fs.readFileSync(abs);
	return bytes.subarray(0, 8192).includes(0) ? null : bytes.toString('utf8');
}

// The module is loaded by its path, and the text goes through the pipes as bytes.
const PYTHON_CALL = `import runpy, sys
module = runpy.run_path(sys.argv[1])
text = sys.stdin.buffer.read().decode("utf-8")
sys.stdout.buffer.write(module[sys.argv[2]](text).encode("utf-8"))`;

/** What a function of a Python module makes of a text. */
function pythonProjection(module, call, text) {
	const python = process.env.PYTHON || (process.platform === 'win32' ? 'python' : 'python3');
	return execFileSync(python, ['-B', '-c', PYTHON_CALL, module, call], {
		input: text,
		maxBuffer: PROJECTION_BYTES
	}).toString('utf8');
}

const NODE_CALL = `const [file, call] = process.argv.slice(1);
process.stdout.write(require(file)[call](require('node:fs').readFileSync(0, 'utf8')));`;

/**
 * What a function of a Node module makes of a text, in a process of its own: the
 * move rewrites the names its tools look for after this process loaded them.
 * @param {string} module Its absolute path.
 * @param {string} call The function.
 * @param {string} text
 * @returns {string}
 */
function nodeProjection(module, call, text) {
	return execFileSync(process.execPath, ['-e', NODE_CALL, module, call], {
		input: text,
		maxBuffer: PROJECTION_BYTES
	}).toString('utf8');
}

/**
 * Rebuilds the earlier text a projection describes.
 * @param {string} text The live file.
 * @param {object[]} steps `cutFrom`/`cutTo`, `old`/`new`, `dropLine`, `pinOf`,
 *   `luaKeys`, the names of the settings written out as the checks read them, or
 *   `python`/`call`, the projection a Python module computes itself.
 * @param {(of: string) => [string, string]} pinsOf The pin of a live file, and of
 *   its own earlier text.
 * @param {(name: string) => string} locate Where a named file stands now.
 * @returns {string|null} Null when the file no longer fits the steps.
 */
function project(text, steps, pinsOf, locate) {
	let out = text;
	for (const step of steps) {
		const [was, now] = step.pinOf ? pinsOf(step.pinOf) : [step.old, step.new];
		const before = out;
		if (step.python) out = pythonProjection(locate(step.python), step.call, out);
		else if (step.luaKeys) out = nodeProjection(CONFIG_KEYS, 'expandConfigKeys', out);
		else if (step.cutFrom) {
			const from = out.indexOf(step.cutFrom);
			const to = out.indexOf(step.cutTo, from + step.cutFrom.length);
			if (from >= 0 && to >= 0) out = out.slice(0, from) + out.slice(to);
		} else if (step.dropLine) {
			const lines = out.split(/(?<=\n)/);
			out = lines.filter((line) => !line.includes(step.dropLine)).join('');
		} else out = out.split(was).join(now);
		if (out === before) return null;
	}
	return out;
}

/**
 * The pins of the projections: each hash, and how to compute it again.
 * @param {string} root The checkout.
 * @param {string[]} files Its tracked files.
 * @param {Map<string, string>} hashes
 * @param {{of: string, under?: string, steps: object[]}[]} projections `of` is a
 *   file name, `under` the folder that tells it from a file of the same name.
 * @returns {{pin: string, of: string, steps: object[]}[]}
 */
function projectedPins(root, files, hashes, projections) {
	const found = [];
	const only = (name, under = '') => {
		const named = files.filter(
			(rel) => path.posix.basename(rel) === name && (!under || rel.startsWith(`${under}/`))
		);
		if (named.length !== 1) throw new Error(`projection: ${named.length} files are named ${name}.`);
		return named[0];
	};
	const locate = (name) => path.join(root, only(name));
	for (const { of, under, steps } of projections) {
		const live = only(of, under);
		const pinsOf = (name) => {
			const earlier = found.find(({ of: rel }) => path.posix.basename(rel) === name);
			return [hashes.get(earlier.of), earlier.pin];
		};
		const text = project(readAt(root, live), steps, pinsOf, locate);
		if (text === null) throw new Error(`projection: ${live} no longer fits its steps.`);
		found.push({ pin: sha256(text), of: live, steps });
	}
	return found;
}

/**
 * The state a move starts from: the hash of each tracked file, the files that
 * hold a hash of one, and the French READMEs that follow their English page.
 * @param {string} root The checkout.
 * @param {string[]} files Its tracked files.
 * @param {{of: string, steps: object[]}[]} [projections]
 * @returns {{hashes: Map<string, string>, sizes: Map<string, number>, holders: Map<string, string[]>, translations: string[], projected: object[]}}
 */
function snapshot(root, files, projections = []) {
	const hashes = new Map();
	const sizes = new Map();
	const written = new Map();
	const translations = [];
	for (const rel of files) {
		const abs = path.join(root, rel);
		if (!fs.existsSync(abs) || !fs.lstatSync(abs).isFile()) continue;
		const bytes = fs.readFileSync(abs);
		hashes.set(rel, sha256(bytes));
		sizes.set(rel, bytes.length);
		const found = readAt(root, rel)?.match(HEX64);
		if (found) written.set(rel, [...new Set(found)]);
		if (path.posix.basename(rel) === 'README.fr.md' && isCurrent(root, path.posix.dirname(rel)))
			translations.push(path.posix.dirname(rel));
	}
	const projected = projectedPins(root, files, hashes, projections);
	const known = new Set([...hashes.values(), ...projected.map(({ pin }) => pin)]);
	const holders = new Map();
	for (const [rel, found] of written) {
		const pins = found.filter((hash) => known.has(hash));
		if (pins.length) holders.set(rel, pins);
	}
	return { hashes, sizes, holders, translations, projected };
}

/** The French page of a folder as its English page would print it. */
function stamped(root, dir) {
	const english = fs.readFileSync(path.join(root, dir, 'README.md'), 'utf8');
	const french = fs.readFileSync(path.join(root, dir, 'README.fr.md'), 'utf8');
	return stampReadme(readmeParts(english, `${dir}/README.md`), french, `${dir}/README.fr.md`);
}

/** Whether a French README follows the English page beside it. */
function isCurrent(root, dir) {
	if (!fs.existsSync(path.join(root, dir, 'README.md'))) return false;
	return stamped(root, dir) === fs.readFileSync(path.join(root, dir, 'README.fr.md'), 'utf8');
}

/** A shorter line is common enough to mean something else where it is quoted. */
const SHORTEST_QUOTE = 24;

/**
 * The lines a spelling pass changed, read from its diff without context: it keeps
 * the line count, so the lines of a hunk answer one to one.
 * @param {string} diff As `git diff -U0` prints it.
 * @returns {Map<string, string>} The former text of each line to its new one, trimmed.
 */
function respelledLines(diff) {
	const pairs = new Map();
	for (const hunk of diff.split(/^@@ .*$/m).slice(1)) {
		// The header of the next file ends a hunk, and reads like changed lines.
		const [lines] = hunk.split(/^diff --git /m);
		const side = (sign) =>
			lines
				.split('\n')
				.filter((line) => line.startsWith(sign))
				.map((line) => line.slice(1).trim());
		const [gone, added] = [side('-'), side('+')];
		if (gone.length !== added.length) continue;
		gone.forEach((line, at) => {
			if (line.length >= SHORTEST_QUOTE && line !== added[at]) pairs.set(line, added[at]);
		});
	}
	return pairs;
}

/** The ways a program writes a line: bare, or in a string of either quote. */
const WRITINGS = Object.freeze([
	(line) => line,
	(line) => JSON.stringify(line).slice(1, -1),
	(line) => JSON.stringify(line).slice(1, -1).replaceAll('\\"', '"').replaceAll("'", "\\'")
]);

/**
 * The lines to look for and what replaces each, in every way a check quotes them.
 * @param {Map<string, string>} pairs As respelledLines gives them.
 * @returns {Map<string, string>}
 */
function quotedLines(pairs) {
	return new Map(
		[...pairs].flatMap(([from, to]) => WRITINGS.map((write) => [write(from), write(to)]))
	);
}

/**
 * Follows a respelled line in the checks that quote it word for word.
 * @param {string} root The checkout.
 * @param {string[]} files The files that quote one at least.
 * @param {Map<string, string>} quoted As quotedLines gives them.
 */
function followQuotes(root, files, quoted) {
	for (const file of files) {
		const text = readAt(root, file);
		let next = text;
		for (const [from, to] of quoted)
			if (next.includes(from)) next = next.replaceAll(from, () => to);
		if (next !== text) fs.writeFileSync(path.join(root, file), next);
	}
}

/**
 * Applies an edit that follows every file of a kind.
 * @param {string} root The checkout.
 * @param {{files: string, pattern: string, new: string}} edit
 * @param {string[]} tracked The files the glob is read on.
 * @returns {string | null} What stops it.
 */
function applyPattern(root, edit, tracked) {
	const wanted = globToRegExp(edit.files);
	const pattern = new RegExp(edit.pattern, 'gm');
	let found = 0;
	for (const file of tracked.filter((name) => wanted.test(name))) {
		const text = readAt(root, file);
		const next = text?.replace(pattern, edit.new);
		if (text === null || next === text) continue;
		fs.writeFileSync(path.join(root, file), next);
		found++;
	}
	return found ? null : `${edit.files}: no file matches ${edit.pattern}`;
}

/**
 * Applies an edit of one file.
 * @param {string} root The checkout.
 * @param {{file: string, old: string, new: string, all?: boolean, mayBeGone?: boolean}} edit
 * @returns {string | null} What stops it.
 */
function applyText(root, edit) {
	const text = readAt(root, edit.file);
	if (text === null)
		return edit.mayBeGone ? null : `${edit.file}: an edit names it, but it is not there.`;
	const count = text.split(edit.old).length - 1;
	if (count === 0 || (count > 1 && !edit.all))
		return `${edit.file}: found ${count} times, expected once: ${edit.old}`;
	fs.writeFileSync(path.join(root, edit.file), text.split(edit.old).join(edit.new));
	return null;
}

/**
 * Puts the rows of a JSON list back in the order of a field a move respelled.
 * @param {string} root The checkout.
 * @param {{file: string, sort: string, by: string}} edit `sort` is the key of the list.
 * @returns {string | null} What stops it.
 */
function applySort(root, edit) {
	const text = readAt(root, edit.file);
	if (text === null) return `${edit.file}: an edit names it, but it is not there.`;
	const data = JSON.parse(text);
	const indent = text.match(/^[ \t]+/m)?.[0] ?? '';
	const written = () => JSON.stringify(data, null, indent) + (text.endsWith('\n') ? '\n' : '');
	if (written() !== text) return `${edit.file}: its layout is not the one a rewrite would keep.`;
	const rows = data[edit.sort];
	rows.sort((a, b) => Number(a[edit.by] > b[edit.by]) - Number(a[edit.by] < b[edit.by]));
	if (written() === text) return `${edit.file}: ${edit.sort} is already in order.`;
	fs.writeFileSync(path.join(root, edit.file), written());
	return null;
}

/** The kinds of edit, by the key that names them; an edit of one text has none of these. */
const EDIT_KINDS = Object.freeze({ files: applyPattern, sort: applySort });

/**
 * Applies the replacements no rule can derive.
 * @param {string} root The checkout.
 * @param {object[]} edits `file` is where the file stands after the move, `old` the
 *   text it holds once, or each time with `all`, and `new` what replaces it. A file
 *   another branch removes is marked `mayBeGone`. With `files`, a glob, and
 *   `pattern`, a regular expression read line by line, an edit follows every file of
 *   a kind, the late ones too, and must find one at least. With `sort` and `by`, the
 *   list a JSON file keeps under that key goes back in the order of that field.
 * @param {string[]} [tracked] The files a glob is read on.
 * @param {boolean} [late] On a tree that already moved: only the edits of a kind of
 *   file, which find what another branch wrote since, or nothing.
 * @throws {Error} When edits no longer fit their files: it names each, so one pass adapts the list.
 */
function applyEdits(root, edits, tracked = [], late = false) {
	if (late) {
		// An edit that finds its own result, such as one that adds a line, would repeat it.
		const settles = ({ pattern, new: now }) => {
			const again = (text) => text.replace(new RegExp(pattern, 'gm'), now);
			return (file) => {
				const once = again(readAt(root, file) ?? '');
				return again(once) === once;
			};
		};
		for (const edit of edits.filter(({ files }) => files))
			applyPattern(root, edit, tracked.filter(settles(edit)));
		return;
	}
	const problems = edits
		.map((edit) => {
			const kind = Object.keys(EDIT_KINDS).find((key) => edit[key]);
			return (kind ? EDIT_KINDS[kind] : applyText)(root, edit, tracked);
		})
		.filter(Boolean);
	if (problems.length) throw new Error(problems.join('\n'));
}

/**
 * Renews the byte count a roster keeps right after the hash of a file, in a list or under a key.
 * @param {string} text The holder.
 * @param {string} pin The hash as the holder spells it.
 * @param {[string, string]} [sizes] The count before and now; none for a projection.
 * @returns {string}
 */
function resized(text, pin, sizes) {
	if (!sizes || sizes[0] === sizes[1]) return text;
	return text.replace(
		new RegExp(`(${pin}["'],\\s*(?:"\\w+":\\s*)?)${sizes[0]}(?!\\d)`, 'g'),
		(_, before) => before + sizes[1]
	);
}

/**
 * Renews the pins no single file gives, such as a fingerprint computed over the
 * paths and the text of every source of a tracked binary.
 * @param {string} root The checkout.
 * @param {Object<string, string>} before Each holder to its value before the move.
 * @param {Object<string, string>} after The same, read on the moved tree.
 * @param {(rel: string) => string} target Where a file stands after the move.
 */
function carryDerivedPins(root, before, after, target) {
	for (const [rel, old] of Object.entries(before)) {
		const holder = target(rel);
		const now = after[holder];
		if (!now) throw new Error(`${holder}: its derived pin is no longer computed.`);
		if (now === old) continue;
		const file = path.join(root, holder);
		const text = fs.readFileSync(file, 'utf8');
		// A value that was stale before the move is left for the gate that reads it.
		if (text.includes(old)) fs.writeFileSync(file, text.replaceAll(old, now));
	}
}

/**
 * Renews the copies the tree keeps of moved text, then every hash pin: a pin may name
 * a copy, which still holds the former text until its builder runs, and a generator
 * that checks that pin would refuse the tree before it reached the last pass.
 * @param {string} root The checkout.
 * @param {ReturnType<typeof snapshot>} before
 * @param {(rel: string) => string} target Where a file stands after the move.
 * @param {() => void} copy Rebuilds the copies.
 * @returns {number} The pins written.
 */
function resealCopied(root, before, target, copy) {
	copy();
	return resealPins(root, before, target);
}

/**
 * Points every hash pin at its file as the move left it, chains included: a file
 * that holds a pin changes with it, and so does the pin of that file.
 * @param {string} root The checkout.
 * @param {ReturnType<typeof snapshot>} before
 * @param {(rel: string) => string} target Where a file stands after the move.
 * @returns {number} The pins written.
 */
function resealPins(root, before, target) {
	const files = new Map();
	for (const [rel, hash] of before.hashes) if (!files.has(hash)) files.set(hash, rel);
	const pins = new Set([...before.holders.values()].flat());
	const projected = before.projected ?? [];
	const locate = (name) =>
		path.join(
			root,
			target([...before.hashes.keys()].find((rel) => path.posix.basename(rel) === name))
		);
	const byName = (name) => projected.find(({ of }) => path.posix.basename(of) === name);
	// A round writes the hashes read at its start, so every holder agrees on them.
	const measure = () => {
		const now = new Map();
		for (const pin of pins) {
			if (!files.has(pin)) continue;
			const abs = path.join(root, target(files.get(pin)));
			now.set(pin, fs.existsSync(abs) ? sha256(fs.readFileSync(abs)) : pin);
		}
		for (const { pin, of, steps } of projected) {
			if (!pins.has(pin)) continue;
			// The live file holds what the last round wrote, not what this one read.
			const written = (name) =>
				[before.hashes.get(byName(name).of), byName(name).pin].map((p) => before.written.get(p));
			const text = project(readAt(root, target(of)), steps, written, locate);
			if (text === null) throw new Error(`projection: ${target(of)} no longer fits its steps.`);
			now.set(pin, sha256(text));
		}
		return now;
	};
	const sizesOf = (pin) => {
		const rel = files.get(pin);
		const abs = path.join(root, target(rel));
		const was = before.sizes.get(rel);
		return [was, fs.existsSync(abs) ? fs.statSync(abs).size : was];
	};
	before.written ??= new Map([...pins].map((pin) => [pin, pin]));
	const resealed = new Set();
	for (let round = 0; ; round++) {
		if (round > before.holders.size) throw new Error('hash pins: two files pin each other.');
		const now = measure();
		const sizes = new Map(
			[...pins].filter((pin) => files.has(pin)).map((pin) => [pin, sizesOf(pin)])
		);
		const stale = new Set([...pins].filter((pin) => now.get(pin) !== before.written.get(pin)));
		if (!stale.size) return resealed.size;
		for (const [holder, held] of before.holders) {
			const abs = path.join(root, target(holder));
			const due = held.filter((pin) => stale.has(pin));
			if (!due.length || !fs.existsSync(abs)) continue;
			let text = fs.readFileSync(abs, 'utf8');
			for (const pin of due) {
				const [was, is] = [before.written.get(pin), now.get(pin)];
				text = resized(text, was, sizes.get(pin)?.map(String));
				text = text.split(was).join(is);
			}
			fs.writeFileSync(abs, text);
			for (const pin of due) resealed.add(`${holder} ${pin}`);
		}
		for (const [pin, [, size]] of sizes) before.sizes.set(files.get(pin), size);
		before.written = now;
	}
}

/**
 * Renews the prints of the French READMEs that followed their page before the move.
 * @param {string} root The checkout.
 * @param {ReturnType<typeof snapshot>} before
 * @param {(rel: string) => string} target
 */
function restampTranslations(root, before, target) {
	for (const dir of before.translations) {
		const now = path.posix.dirname(target(`${dir}/README.fr.md`));
		if (!isCurrent(root, now))
			fs.writeFileSync(path.join(root, now, 'README.fr.md'), stamped(root, now));
	}
}

module.exports = {
	applyEdits,
	carryDerivedPins,
	followQuotes,
	quotedLines,
	nodeProjection,
	resealCopied,
	resealPins,
	respelledLines,
	restampTranslations,
	snapshot
};
