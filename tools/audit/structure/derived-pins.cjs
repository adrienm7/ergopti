// tools/audit/structure/derived-pins.cjs

/**
 * ==============================================================================
 * MODULE: Derived Pins Of The Built Sources
 * DESCRIPTION:
 * Two pins that no file has as its own hash: each is computed from a source, so
 * a change of names in that source moves it. edits.cjs lists them with the
 * others in DERIVED_PINS, which repin.cjs derives before and after a step.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { rel } = require('../../lib/repo-paths.cjs');

const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/** Every text a Python bytes literal of `source` holds, in order. */
const bytesLiterals = (source) =>
	[...source.matchAll(/\bb(['"])(.*?)\1/g)].map(([, , text]) => text);

/**
 * The digest of the builder as it was before its queue sources: the lines that
 * name them removed, and one digest put back, as the test's own method does.
 * @param {string} builder The builder's source.
 * @param {string} test The source of the test, which holds the lines and digests.
 * @returns {string|null} Null when the test no longer builds it this way.
 */
function previousBuilder(builder, test) {
	const method = test.match(/def previous_protected_builder\(.*?\n    def /s)?.[0];
	if (!method) return null;
	const literals = bytesLiterals(method);
	const lines = literals.filter((text) => text.endsWith(':'));
	const digests = literals.filter((text) => /^[0-9a-f]{64}$/.test(text));
	if (lines.length === 0 || digests.length !== 2) return null;
	const kept = builder
		.split(/(?<=\n)/)
		.filter((line) => !lines.some((text) => line.includes(text)))
		.join('');
	return sha256(kept.replaceAll(digests[0], digests[1]));
}

/**
 * The digest of one top-level Python function, as `ast.get_source_segment` reads it.
 * @param {string} source
 * @param {string} name
 * @returns {string|null} Null when the source has no such function, or several.
 */
function pythonFunction(source, name) {
	const found = source.split(/^(?=\S)/m).filter((text) => text.startsWith(`def ${name}(`));
	return found.length === 1 ? sha256(found[0].trimEnd()) : null;
}

/** The pins, in the form of edits.cjs DERIVED_PINS. */
const BUILT_SOURCE_PINS = [
	{
		// The Lua host's manifest pins the Lua archive and the C source. A step that
		// rewrites only the comments of that source builds the same program.
		file: rel('ergoptia.windows', 'vendor', 'ergopti_lua_export.json'),
		source: rel('ergoptia.windows', 'platform', 'script_native', 'ergopti_lua_export.c'),
		why: 'source_fingerprint is the identity of the source the committed program was built from',
		derive(source, _holder, _lib, sourcePath) {
			const pin = path.join(path.dirname(sourcePath), 'ergopti_lua_export.pin.json');
			const archive = JSON.parse(fs.readFileSync(pin, 'utf8')).sha256;
			return sha256(`${archive}\n${sha256(source)}\n`);
		}
	},
	{
		file: rel('tools.build', 'remap_runtime_sdk_test.py'),
		source: rel('tools.build', 'remap_runtime_build.py'),
		why: 'PREVIOUS_BUILD_SHA is the digest of the builder without its queue sources',
		derive: previousBuilder
	},
	{
		file: rel('tools.test', 'test-homebrew-cask.cjs'),
		source: rel('tools', 'diagnostics', 'macos_brew_archive_acceptance.py'),
		why: 'the recipe of the probe pair names the sources it compiles',
		derive: (source) => pythonFunction(source, '_build_appleevent_pair')
	}
];

module.exports = { BUILT_SOURCE_PINS };
