// tools/test/test-bundle-texts.cjs

/**
 * ==============================================================================
 * MODULE: Texts Each Package Leaves Out
 * DESCRIPTION:
 * Proves that no file a package ships names a text that bundle-texts.json leaves out
 * of it. A missing text would show its raw key to the user, so a key built
 * at run time counts too: the beginning of a key, written anywhere, names every key
 * that starts with it. A « keep » entry nothing reads any more is refused as well.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { abs, rel, REPO_ROOT } = require('#paths');
const { fileLists } = require('../ci/security/shipped-av-surface.cjs');
const { compileExclusionGroups, exclusionFor } = require('../lib/host/payload-exclusions.cjs');
const { leftOut, SYSTEMS } = require('../build/release/compact-bundle-sources.cjs');
const { families } = require('../build/release/bundle-texts.json');

const LOCALES = rel('ergoptia.shared', 'core', 'i18n', 'data', 'locales') + '/';
const KEYS = Object.keys(
	JSON.parse(fs.readFileSync(path.join(REPO_ROOT, LOCALES, 'en.json'), 'utf8'))
);
const BINARY = /\.(?:png|dll|exe|woff2?|otf|ttf|so|ico|webp|icns|gif|wasm)$/;
const DOTTED = /[A-Za-z_][\w-]*(?:\.[\w-]*)+/g;

/**
 * The beginning of a key that some text writes, the whole key included.
 * @param {string} key
 * @param {Map<string, string>} written Each dotted word written, and a file that writes it.
 * @returns {string|undefined}
 */
function namedBy(key, written) {
	for (let end = key.indexOf('.') + 1; end <= key.length; end += 1)
		if (written.has(key.slice(0, end))) return key.slice(0, end);
	return undefined;
}

/**
 * Each dotted word of some texts.
 * @param {Iterable<[string, string]>} texts Files and their texts.
 * @returns {Map<string, string>} The word, and a file that writes it.
 */
function wordsOf(texts) {
	const written = new Map();
	for (const [file, text] of texts)
		for (const [word] of text.matchAll(DOTTED)) written.set(word, file);
	return written;
}

// A key written whole, or built from its beginning, is seen; another one is not.
const planted = wordsOf([['a.lua', 't("mlx.one") t("python." .. name) t("karabiner.sta" .. x)']]);
assert.equal(namedBy('mlx.one', planted), 'mlx.one');
assert.equal(namedBy('python.missing', planted), 'python.');
assert.equal(namedBy('karabiner.started', planted), 'karabiner.sta');
assert.equal(namedBy('mlx.two', planted), undefined);

const { packages } = fileLists();
const common = `${rel('ergoptia.shared')}/`;
const groups = compileExclusionGroups(
	JSON.parse(fs.readFileSync(abs('tools.build', 'linux/linux-bundle-manifest.json'), 'utf8'))
		.exclude
);
const inLinuxBundle = (file) =>
	file.startsWith(common)
		? path.posix.join('_shared', file.slice(common.length))
		: path.posix.join('linux', path.relative(rel('ergoptia.linux'), file));
const compiled = [...packages.windows_script];
for (const file of fs.readdirSync(abs('ergoptia.shared'), { recursive: true }))
	if (file.endsWith('.ahk')) compiled.push(common + file.split(path.sep).join('/'));
const SHIPPED = {
	// Its shell scripts read the generated messages, never a locale file.
	linux: packages.linux.filter(
		(file) => !exclusionFor(groups, inLinuxBundle(file)) && !/\.(?:sh|msg)$/.test(file)
	),
	macos: packages.macos,
	windows: [...packages.windows, ...compiled]
};
assert.deepEqual(Object.keys(SHIPPED).sort(), [...SYSTEMS]);

const problems = [];
const kept = new Map(families.flatMap(({ keep = [] }) => keep.map((name) => [name, false])));
let absent = 0;
for (const [system, files] of Object.entries(SHIPPED)) {
	const read = files.filter((file) => !BINARY.test(file) && !file.startsWith(LOCALES));
	assert.ok(read.length > 500, `${system}: the scan lost the package's files`);
	const written = wordsOf(
		read
			.filter((file) => fs.existsSync(path.join(REPO_ROOT, file)))
			.map((file) => [file, fs.readFileSync(path.join(REPO_ROOT, file), 'utf8')])
	);
	for (const key of KEYS) {
		if (leftOut(key, system)) {
			absent += 1;
			const name = namedBy(key, written);
			if (name)
				problems.push(`${system} leaves out ${key}, and ${written.get(name)} names ${name}`);
		}
	}
	for (const { left_out_of: systems, keep = [] } of families)
		if (systems.includes(system))
			for (const name of keep)
				if (KEYS.some((key) => key.startsWith(name) && namedBy(key, written))) kept.set(name, true);
}
for (const { prefix, left_out_of: systems, reason } of families) {
	if (!KEYS.some((key) => key.startsWith(prefix))) problems.push(`${prefix} names no text`);
	if (!reason || !systems.length || systems.some((system) => !SYSTEMS.includes(system)))
		problems.push(`${prefix} states no reason or no known system`);
}
for (const [name, read] of kept) if (!read) problems.push(`keep ${name}: no other system reads it`);
assert.deepEqual(problems, []);
console.log(`[OK] no package names one of the ${absent} texts left out of it.`);
