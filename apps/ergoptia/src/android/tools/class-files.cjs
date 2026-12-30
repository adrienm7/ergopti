// apps/ergoptia/src/android/tools/class-files.cjs

/**
 * ==============================================================================
 * MODULE: Lighter Class Files
 * DESCRIPTION:
 * Copies the compiled classes without the attributes that say which class was written
 * inside which, what a list holds and what a method may throw. dalvik-exchange turns
 * them into annotations: 20 KiB of the packed app that no line of it reads.
 *
 * FEATURES & RATIONALE:
 * 1. Only the compiler and reflection read them (getEnclosingClass,
 *    getGenericReturnType, getExceptionTypes), and Google's own R8 drops them too
 *    unless told to keep them. What a crash report shows, the names and the
 *    lines, stays.
 * 2. A constant (static final, with its value) goes too: the language has the compiler
 *    write its value in every place that reads it (Java Language Specification, 13.4.9),
 *    so its name and its field stay for nobody.
 * 3. The suites run the classes as javac wrote them; only the packed copy is lighter.
 * 4. A file that does not end where its own lengths say stops the build.
 *
 * The layout is chapter 4 of the Java Virtual Machine Specification.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const DROPPED = new Set(['InnerClasses', 'EnclosingMethod', 'Signature', 'Exceptions']);
/** The attribute of a field whose value the compiler wrote in every place that reads it. */
const CONSTANT = 'ConstantValue';
const STATIC = 0x0008; // system-api: ACC_STATIC of a Java class file
/** Where the constants start: after the magic number and the version. */
const CONSTANTS = 8; // system-api: the header of a Java class file
const UTF8 = 1; // system-api: the tag of a text in a Java class file
/** Long and double: each takes two numbers of the table. */
const WIDE = new Set([5, 6]);
/** The bytes of a constant with its tag, by tag; a text says its own length. */
const SIZES = { 3: 5, 4: 5, 5: 9, 6: 9, 7: 3, 8: 3, 9: 5, 10: 5, 11: 5, 12: 5 };

/** How many there are, on the two bytes of a class file. */
function number(count) {
	const bytes = Buffer.alloc(2);
	bytes.writeUInt16BE(count);
	return bytes;
}

/**
 * @param {Buffer} bytes One class file.
 * @returns {Buffer} The same class without the attributes and the constants nothing reads.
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
	/** The attributes something reads, after their number. */
	const kept = () => {
		const all = several(attribute).filter(({ name }) => !DROPPED.has(name));
		return [number(all.length), ...all.map(({ all: whole }) => whole)];
	};
	// Its flags, its name and its parent, then its interfaces, its fields and its methods.
	at += 6;
	several(short);
	const parts = [bytes.subarray(0, at)];
	for (let members = 0; members < 2; members++) {
		const all = several(() => {
			const member = at;
			at += 6;
			const first = at;
			const constant = several(attribute).some(({ name }) => name === CONSTANT);
			if (constant && bytes.readUInt16BE(member) & STATIC) return null;
			at = first;
			return [bytes.subarray(member, member + 6), ...kept()];
		}).filter(Boolean);
		parts.push(number(all.length), ...all.flat());
	}
	parts.push(...kept());
	if (at !== bytes.length) throw new Error('a class file does not end where it says');
	return Buffer.concat(parts);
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
