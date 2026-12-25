// tools/mutation/swift/woven-build.cjs

/**
 * ==============================================================================
 * MODULE: Woven Launcher Builds
 * DESCRIPTION:
 * Compiles the launcher's tests over sources that hold every mutant behind a
 * switch, and says which program answers for which mutant.
 *
 * FEATURES & RATIONALE:
 * 1. The compiler alone knows the types, so a mutant it refuses is found by its
 *    error, which lies in a part of the woven text the weaver wrote.
 * 2. A refused mutant is tried again in another program, among far fewer others:
 *    the compiler gives up on an expression that holds too many choices. What it
 *    refuses there too would not compile alone either.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { prepare, LAUNCHER, MODULE, TESTS } = require('./prepare-package.cjs');

const TOOLCHAINS = [process.env.ERGOPTI_SWIFT_TOOLCHAIN, '/opt/swift/usr', '/usr'];
const WEAVER = path.join(__dirname, 'weaver');
const SWITCH = path.join(__dirname, 'MutationSwitch.swift');
const WEAVER_LIBRARIES = ['SwiftSyntax', 'SwiftParser', 'SwiftOperators'];
const OUTPUT_BYTES = 1024 * 1024 * 1024;
const PROGRAMS = 2;
/** The test program SwiftPM names after the package. */
const BUNDLE = `${MODULE}LinuxPackageTests.xctest`;
const REMOVALS = ['statement', 'assignment'];
const NO_END = new RegExp(
	[
		'missing return',
		'missing call to another never-returning function',
		'before being initialized',
		'not initialized at',
		'without initializing',
		'on all paths',
		'must not fall through'
	].join('|')
);
const UNSET = /'(?:self\.)?(\w+)' (?:.*before being|not) initialized/;
const AT_START = /implicitly generated/;
const GAVE_UP = /unable to type-check this expression in reasonable time/;

/** The Swift toolchain of this host that can weave, or null. */
function toolchain() {
	const usable = (one) => one && fs.existsSync(path.join(one, 'lib/swift/host/libSwiftParser.so'));
	return TOOLCHAINS.find(usable) || null;
}

/** Runs a program of the toolchain and returns what it said. */
function swift(name, args, options = {}) {
	const folder = toolchain();
	if (!folder) throw new Error('no Swift toolchain: set ERGOPTI_SWIFT_TOOLCHAIN to its usr folder');
	const result = spawnSync(path.join(folder, 'bin', name), args, {
		encoding: 'utf8',
		maxBuffer: OUTPUT_BYTES,
		...options
	});
	if (result.error) throw new Error(`${name} could not run: ${result.error.message}`);
	return { ok: result.status === 0, output: `${result.stdout}${result.stderr}` };
}

const weaverSources = () => fs.readdirSync(WEAVER).map((name) => path.join(WEAVER, name));

/** One digest of the contents of some files. */
function digestOf(files) {
	const contents = createHash('sha256');
	for (const file of files) contents.update(path.basename(file)).update(fs.readFileSync(file));
	return contents.digest('hex');
}

/** Compiles the weaver into a folder and returns the program. */
function buildWeaver(folder) {
	const host = path.join(toolchain() ?? '', 'lib/swift/host');
	const program = path.join(folder, 'weaver');
	const links = WEAVER_LIBRARIES.map((name) => `-l${name}`);
	const search = ['-I', host, '-L', host, '-Xlinker', '-rpath', '-Xlinker', host];
	const { ok, output } = swift('swiftc', [
		'-O',
		...search,
		...links,
		...weaverSources(),
		'-o',
		program
	]);
	if (!ok) throw new Error(`the weaver does not compile:\n${output}`);
	return program;
}

/**
 * Lists and weaves the mutants of some files.
 * @param {string} weaver The program.
 * @param {string[]} files Absolute paths.
 * @param {number[]} refused Mutants to leave out of the woven text.
 */
function weave(weaver, files, refused = []) {
	const result = spawnSync(weaver, [], {
		input: JSON.stringify({ files, refused }),
		encoding: 'utf8',
		maxBuffer: OUTPUT_BYTES
	});
	if (result.status !== 0) throw new Error(`the weaver failed: ${result.stderr}`);
	return JSON.parse(result.stdout);
}

/** The places the compiler complained about, once each. */
function complaints(output) {
	const found = new Map();
	for (const [, name, line, column, text] of output.matchAll(
		/([\w.+-]+\.swift):(\d+):(\d+): error: (.*)/g
	))
		found.set(`${name}:${line}:${column}`, { name, line: +line, column: +column, text });
	return [...found.values()];
}

/** The byte offset of a line and a column, both counted from one. */
function offsetOf(bytes, { line, column }) {
	let start = 0;
	for (let current = 1; current < line; current += 1) start = bytes.indexOf(10, start) + 1;
	return start + column - 1;
}

/**
 * The mutants an error accuses: those of the smallest part holding it, else of
 * the next part, because the compiler names the start of a whole expression.
 * When it gave up, every choice inside that part made it do so.
 */
function accused(spans, offset, gaveUp) {
	const holding = spans.filter(({ start, end }) => start <= offset && offset < end);
	const part =
		holding.sort((a, b) => a.end - a.start - (b.end - b.start))[0] ||
		spans
			.filter(({ start }) => start > offset)
			.sort((a, b) => a.start - b.start || b.end - a.end)[0];
	if (!part) return [];
	if (!gaveUp) return part.owners;
	return spans
		.filter(({ start, end }) => part.start <= start && end <= part.end)
		.flatMap(({ owners }) => owners);
}

/**
 * The removal an error outside its reach accuses: of the last call or assignment
 * of a function that no longer answers, or of the one assignment of a value its
 * uses find unset. The compiler tells the second where an initializer starts.
 */
function removal(spans, offset, mutants, { text }) {
	const known = new Map(mutants.map((mutant) => [mutant.id, mutant]));
	const removed = spans.filter(({ owners }) => REMOVALS.includes(known.get(owners[0]).operator));
	const [, name] = UNSET.exec(text) || [];
	// One value, or one of several set together: `(first, second) = …`.
	const assigns = new RegExp(
		`^(?:(?:self\\.)?${name}|\\((?:[^()]*,)?\\s*(?:self\\.)?${name}\\s*(?:,[^()]*)?\\))\\s*=`
	);
	const wanted = removed.filter(
		({ owners }) => !name || name === 'self' || assigns.test(known.get(owners[0]).original)
	);
	const above = wanted.filter(({ end }) => end <= offset).sort((a, b) => b.end - a.end);
	const below = wanted.filter(({ start }) => start > offset).sort((a, b) => a.start - b.start);
	const [first, second] = AT_START.test(text) ? [below, above] : [above, below];
	return (first[0] || second[0])?.owners ?? [];
}

/** Names the mutants of every error of a build. */
function refusals(output, { woven, spans, mutants }) {
	const files = new Map(Object.keys(woven).map((file) => [path.basename(file), file]));
	const refused = new Set();
	for (const complaint of complaints(output)) {
		const file = files.get(complaint.name);
		const offset = file && offsetOf(Buffer.from(woven[file]), complaint);
		const owners = !file
			? []
			: NO_END.test(complaint.text)
				? removal(spans[file], offset, mutants, complaint)
				: accused(spans[file], offset, GAVE_UP.test(complaint.text));
		if (owners.length === 0)
			throw new Error(`the woven source fails outside a mutant: ${JSON.stringify(complaint)}`);
		for (const id of owners) refused.add(id);
	}
	return refused;
}

/** Compiles the tests of a prepared package. */
function compile(folder, jobs) {
	const args = ['build', '-j', String(jobs), '--build-tests'];
	return { ...swift('swift', args, { cwd: folder }), products: path.join(folder, '.build/debug') };
}

/** Builds the tests with one source replaced; null when it does not compile. */
function buildAlone(tree, file, text) {
	const { ok, products } = compile(prepare(tree, { replaced: { [path.basename(file)]: text } }), 1);
	return ok ? products : null;
}

/** What builds the launcher's tests over the woven sources of one program. */
function launcherBuild(base, jobs) {
	return (index, { woven }) => {
		const replaced = Object.fromEntries(
			Object.entries(woven).map(([file, text]) => [path.basename(file), text])
		);
		const added = { [path.basename(SWITCH)]: fs.readFileSync(SWITCH, 'utf8') };
		return compile(prepare(path.join(base, `program-${index}`), { replaced, added }), jobs);
	};
}

/**
 * Compiles the programs that answer for the mutants of some files.
 * What the compiler refused is kept: only a change of the sources asks again.
 * @param {object} options
 * @param {string} options.weaver The weaver's program.
 * @param {string[]} options.files Absolute paths.
 * @param {(index: number, answer: object) => {ok: boolean, output: string, products: string}} options.build
 *     Compiles one program over the woven sources.
 * @param {{get: Function, set: Function}} [options.cache]
 * @param {(line: string) => void} [options.tell]
 * @returns {{programs: {products: string, mutants: Set<number>}[], invalid: Set<number>}}
 */
function buildPrograms({ weaver, files, build, cache, tell = () => {} }) {
	const all = weave(weaver, files).mutants.filter(({ form }) => form === 'woven');
	const sources = digestOf([...files, ...weaverSources()]);
	const programs = [];
	let wanted = new Set(all.map(({ id }) => id));
	while (programs.length < PROGRAMS && wanted.size > 0) {
		const left = new Set(wanted);
		const out = new Set(all.map(({ id }) => id).filter((id) => !wanted.has(id)));
		const refuse = (id) => left.delete(id) && out.add(id);
		const key = `${sources}:${programs.length}`;
		(cache?.get(key) ?? []).forEach(refuse);
		for (let products = null; !products; ) {
			const answer = weave(weaver, files, [...out]);
			const result = build(programs.length, answer);
			const refused = result.ok ? new Set() : refusals(result.output, answer);
			if (!result.ok && refused.size === 0)
				throw new Error(`the woven sources do not build:\n${result.output}`);
			tell(`program ${programs.length + 1}: ${left.size} mutants, ${refused.size} refused`);
			refused.forEach(refuse);
			if (result.ok) ({ products } = result);
			if (products) programs.push({ products, mutants: left });
		}
		wanted = new Set([...wanted].filter((id) => !left.has(id)));
		cache?.set(key, [...wanted]);
	}
	return { programs, invalid: wanted };
}

module.exports = {
	BUNDLE,
	LAUNCHER,
	MODULE,
	SWITCH,
	TESTS,
	buildAlone,
	buildPrograms,
	buildWeaver,
	compile,
	launcherBuild,
	refusals,
	swift,
	toolchain,
	weave
};
