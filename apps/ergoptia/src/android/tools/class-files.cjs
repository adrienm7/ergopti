// apps/ergoptia/src/android/tools/class-files.cjs

/**
 * ==============================================================================
 * MODULE: Lighter Class Files
 * DESCRIPTION:
 * Copies the compiled classes without the two attributes that say which class was
 * written inside which. dalvik-exchange turns them into annotations of each
 * anonymous class: 8 KiB of the packed app that no line of it reads.
 *
 * FEATURES & RATIONALE:
 * 1. Only reflection reads them (getEnclosingClass), and Google's own R8 drops them
 *    too unless told to keep them. What a crash report shows, the names and the
 *    lines, stays.
 * 2. The suites run the classes as javac wrote them; only the packed copy is lighter.
 * 3. A file that does not end where its own lengths say stops the build.
 *
 * The layout is chapter 4 of the Java Virtual Machine Specification.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const DROPPED = new Set(['InnerClasses', 'EnclosingMethod']);
/** Where the constants start: after the magic number and the version. */
const CONSTANTS = 8; // system-api: the header of a Java class file
const UTF8 = 1; // system-api: the tag of a text in a Java class file
/** Long and double: each takes two numbers of the table. */
const WIDE = new Set([5, 6]);
/** The bytes of a constant with its tag, by tag; a text says its own length. */
const SIZES = { 3: 5, 4: 5, 5: 9, 6: 9, 7: 3, 8: 3, 9: 5, 10: 5, 11: 5, 12: 5 };

/**
 * @param {Buffer} bytes One class file.
 * @returns {Buffer} The same class without the attributes nothing reads.
 */
function lightened(bytes) {
	let at = CONSTANTS;
	const short = () => {
		at += 2;
		return bytes.readUInt16BE(at - 2);
	};
	const texts = new Map();
	const constants = short();
	for (let i = 1; i < constants; i++) {
		const tag = bytes[at];
		if (tag === UTF8) {
			at += 1;
			const length = short();
			texts.set(i, bytes.toString('latin1', at, at + length));
			at += length;
		} else {
			if (!SIZES[tag]) throw new Error(`a class file has a constant of the unknown kind ${tag}`);
			at += SIZES[tag];
			if (WIDE.has(tag)) i += 1;
		}
	}
	/** One attribute: its name, then its length on four bytes. */
	const attribute = () => {
		const start = at;
		const name = texts.get(short());
		at += 4 + bytes.readUInt32BE(at);
		return { name, all: bytes.subarray(start, at) };
	};
	const several = (one) => Array.from({ length: short() }, one);
	// Its flags, its name and its parent, then its interfaces, its fields and its methods.
	at += 6;
	several(short);
	for (let members = 0; members < 2; members++)
		several(() => {
			at += 6;
			several(attribute);
		});
	const head = bytes.subarray(0, at);
	const kept = several(attribute).filter(({ name }) => !DROPPED.has(name));
	if (at !== bytes.length) throw new Error('a class file does not end where it says');
	const count = Buffer.alloc(2);
	count.writeUInt16BE(kept.length);
	return Buffer.concat([head, count, ...kept.map(({ all }) => all)]);
}

/** Copies every class of a folder, lighter, into a new one. */
function lighten(from, to) {
	fs.rmSync(to, { recursive: true, force: true });
	fs.mkdirSync(to, { recursive: true });
	for (const file of fs.readdirSync(from, { recursive: true })) {
		if (!file.endsWith('.class')) continue;
		fs.mkdirSync(path.dirname(path.join(to, file)), { recursive: true });
		fs.writeFileSync(path.join(to, file), lightened(fs.readFileSync(path.join(from, file))));
	}
}

module.exports = Object.freeze({ lightened, lighten });
