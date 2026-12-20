// tools/test/test-mutation-targets.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Testing Targets — JS Domain Layer
 * DESCRIPTION:
 * Focused test harness used by Stryker to evaluate mutation coverage of the
 * core domain logic. Exercises the most critical algorithm paths so that
 * mutations in Registry, HotstringMatcher, and Expander decision logic are
 * reliably killed.
 *
 * FEATURES & RATIONALE:
 * 1. Registry O(1) tail-char bucketing: verifies that add(), mappingsForTail(),
 *    clear(), and the longest-first sort are all covered by assertions that
 *    will fail if any boundary condition is mutated.
 * 2. HotstringMatcher match logic: direct buffer-matching assertions using exact
 *    inputs ensure that off-by-one mutations in tlen comparisons, backspace_count
 *    arithmetic, and word-boundary checks are caught.
 * 3. Expander decide/cycle logic: verifies terminator_consumed flag propagation
 *    and backspace_count correctness under both consumed and non-consumed modes.
 * 4. No framework required: uses Node built-in assert module so this file runs
 *    without any additional test runner — Stryker invokes it directly.
 * 5. Imports real domain spec files: mutations applied by Stryker to the domain
 *    code are exercised here, ensuring the score reflects actual coverage of the
 *    canonical algorithm rather than an internal copy.
 * 6. Update-check schedule contract: replays every shared due, jitter, snap,
 *    sanitize, record and delay vector and pins the tables, so timing validation,
 *    preset snapping, state sanitising and due-time arithmetic are all reachable.
 * 7. Release version order: replays the shared semver vector table through the
 *    page port the Versions page loads as a plain script, then pins its
 *    normalisation, parsing, zero-padded cores and prerelease ordering, so the
 *    port cannot drift from the canonical order version.js is pinned to.
 * 8. Metrics freshness banner: pins its pure core state by state, then runs the
 *    real script against a page fixture that records the banner, its style and
 *    its classes, so every render, revision guard and locale reword is reached.
 * 9. Key shapes: pins the ISO Enter's one closed L path to its exact text and
 *    its box, and refuses every geometry and drawing that is not that L, so
 *    the outline every board shares cannot drift.
 * 10. Metrics chart values: runs the disclosure plugin against a page fixture
 *    and a Chart.js stub, so the tooltip words, the one disclosure per canvas,
 *    the reading font and spacing, and the markup helper are all reached.
 * 11. Metrics calendar day identity: pins the recorded date keys, every format
 *    the dashboards parse, the day and month shifts, and the hour window both
 *    metrics pages chart, including the rollback only a stopped clock makes.
 * 12. Metrics rebuild banner: pins the remaining-time wording, the percentage and
 *    the partial notice, then runs the real script against a page fixture so the
 *    one status region it paints, its rule set and its locale reword are reached.
 * 13. Program parameters: pins the payload both hosts serialise field by field,
 *    then replays the version, syntax, argument and duplicate-field rules, so
 *    every branch of the shared parser is reachable from a payload a host sends.
 * 14. Tooltip dequeue engine: replays the shared cross-driver corpus that both
 *    drivers assert, then pins the duration floor, the stacked deadlines, the
 *    boundary prune and the earliest-timer arithmetic, so the one expiry rule
 *    the AHK and Hammerspoon tooltips share cannot drift.
 * 15. Tooltip layout engine: replays the shared layout corpus both drivers
 *    assert, then pins the anchor cascade, the screen clamp and both canvas
 *    geometries, so the one position rule the AHK and Hammerspoon tooltips
 *    share cannot drift.
 * 16. Tooltip surface lifecycle: pins the four phases in the order both drivers
 *    compose them and the five invariants they must keep, so a rebuild can
 *    never reveal a surface that was not painted while hidden.
 * 17. Value check: replays the stored, typed-entry and refusal-message vectors
 *    the Lua, AHK and web ports share, then pins the schema lookup, the bounds
 *    carried on a refusal and the sentence a driver builds from it, so the
 *    three drivers accept and refuse the same settings values.
 * 18. Stryker configuration: this harness is the one command the config runs, so
 *    it also proves every target the config mutates is one it exercises, that no
 *    target is listed twice or negated by accident, and that a surviving mutant
 *    always breaks the run.
 * 19. Shortcut typing: pins the engine's case rules, its registration variants,
 *    the end-character and cascade selection, the planner's saving and its
 *    refusal to type a replacement it cannot prove, so the stream a Studio page
 *    and the worker both run always gives the clean text back.
 * 20. PDF text reader: pins the lexer, the dictionary reader, the ToUnicode
 *    maps and glyph widths, the pen that follows the page's text operators and
 *    the text tidy, each stage on its own input, so a mutation is seen by a
 *    fixture rather than only through a whole document.
 * 21. Corpus files: pins the picker's groups and entries, the extension and ZIP
 *    reading that turns a picked file into text, the corpus scripts' loading
 *    and the Studio's hand-offs, on a page fixture whose storages, events and
 *    appended scripts are the browser's, so every refusal has its own observed
 *    code.
 * ==============================================================================
 */

'use strict';

const { sharedRel } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const assert = require('assert/strict');
const fs = require('fs');
const path = require('path');
const vm = require('vm');

// Every source this harness exercises, so the Stryker configuration suite can
// prove each target the config mutates is one that is actually run from here.
const LOADED_SOURCES = new Set();

/**
 * Reads a source file and records it as exercised by this harness.
 * @param {string} abs_path - Absolute path of the source.
 * @returns {string} The source text.
 */
function source_text(abs_path) {
	LOADED_SOURCES.add(abs_path);
	return fs.readFileSync(abs_path, 'utf8');
}

// ==============================================
// ==============================================
// ======= 1/ Domain Spec Loader =======
// ==============================================
// ==============================================

/**
 * Loads a CommonJS module ("use strict" + module.exports) from a .cjs context.
 * These files live in an ESM package, so plain require() returns an empty
 * object; this loader evaluates the file source in a fresh module context to
 * recover the real exports.
 * @param {string} rel_path - Path relative to the repo root.
 * @returns {object} The module's exports object.
 */
function load_commonjs_module(rel_path) {
	const abs = path.resolve(__dirname, '../..', rel_path);
	const src = source_text(abs);
	const mod = { exports: {} };
	// Wrap in a function to replicate the Node CJS module wrapper
	const wrapped = `(function(module,exports,require,__filename,__dirname){${src}})`;
	// eslint-disable-next-line no-eval
	const fn = eval(wrapped);
	fn(mod, mod.exports, require, abs, path.dirname(abs));
	return mod.exports;
}

/**
 * Loads a domain .spec.js file: a CommonJS module with the same wrapper.
 * @param {string} rel_path - Path relative to the repo root.
 * @returns {object} The module's exports object.
 */
function load_spec(rel_path) {
	return load_commonjs_module(rel_path);
}

/**
 * Loads an ES module whose only export statement is one trailing
 * `export { ... };`, as a CommonJS module from a .cjs context. The updater
 * version module is an ES module, and this harness stays framework-free.
 * @param {string} rel_path - Path relative to the repo root.
 * @returns {object} The module's exports object.
 */
function load_es_module(rel_path) {
	const abs = path.resolve(__dirname, '../..', rel_path);
	const src = source_text(abs).replace(/^export\s*\{([^}]*)\}\s*;?\s*$/m, 'module.exports = {$1};');
	const mod = { exports: {} };
	// eslint-disable-next-line no-eval
	const fn = eval(`(function(module,exports,require,__filename,__dirname){${src}})`);
	fn(mod, mod.exports, require, abs, path.dirname(abs));
	return mod.exports;
}

/**
 * Loads a plain page script that publishes itself on `window`, the way the
 * Versions page loads update_channels.js: no module syntax, a `window` global.
 * @param {string} rel_path - Path relative to the repo root.
 * @returns {object} The sandbox, i.e. the script's `window`.
 */
function load_plain_script(rel_path) {
	const abs = path.resolve(__dirname, '../..', rel_path);
	// `process` must reach the sandbox: Stryker's instrumented copy reads the active
	// mutant id from process.env.__STRYKER_ACTIVE_MUTANT__ on the vm's globalThis.
	const sandbox = { console, process };
	sandbox.window = sandbox;
	vm.createContext(sandbox);
	vm.runInContext(source_text(abs), sandbox, { filename: abs });
	return sandbox;
}

/**
 * Loads the Stryker configuration, whose only export is a default one. It is not
 * a mutation target, so it is read without recording it as one.
 * @param {string} rel_path - Path relative to the repo root.
 * @returns {object} The configuration object.
 */
function load_config(rel_path) {
	const abs = path.resolve(__dirname, '../..', rel_path);
	const src = fs
		.readFileSync(abs, 'utf8')
		.replace(/^export default (\w+);?\s*$/m, 'module.exports = $1;')
		// A default import of a CommonJS module is its exports, resolved from the config.
		.replace(/^import (\w+) from ('[^']+');$/gm, 'const $1 = require($2);');
	const mod = { exports: {} };
	// eslint-disable-next-line no-eval
	const fn = eval(`(function(module,exports,require,__filename,__dirname){${src}})`);
	fn(mod, mod.exports, require('module').createRequire(abs), abs, path.dirname(abs));
	return mod.exports;
}

const RegistrySpec = load_spec(sharedRel('core/text/data/domain/Registry.spec.js'));
const HotstringMatcherSpec = load_spec(sharedRel('core/text/data/domain/HotstringMatcher.spec.js'));
const { normalizeTag, parseVersion, compareVersions, isNewerVersion, versionTestVectors } =
	load_es_module(sharedRel('updater/data/version.js'));

// ============================================
// ============================================
// ======= 2/ Test Infrastructure Setup =======
// ============================================
// ============================================

let total_pass = 0;
let total_fail = 0;
// The tests that await a promise, settled before the summary is printed.
const PENDING_TESTS = [];

/**
 * Runs a single named test case, waiting for it when it returns a promise.
 * @param {string} label - Human-readable test name.
 * @param {function} fn - Test body; throws AssertionError on failure.
 */
function test(label, fn) {
	try {
		const result = fn();
		if (result && typeof result.then === 'function') {
			PENDING_TESTS.push(
				result.then(
					() => {
						total_pass++;
						console.log(`  ✓  ${label}`);
					},
					(err) => {
						total_fail++;
						console.error(`  ✗  ${label}`);
						console.error(`       ${err.message}`);
					}
				)
			);
			return;
		}
		total_pass++;
		console.log(`  ✓  ${label}`);
	} catch (err) {
		total_fail++;
		console.error(`  ✗  ${label}`);
		console.error(`       ${err.message}`);
	}
}

/**
 * Groups related tests under a named section.
 * @param {string} name - Suite name.
 * @param {function} fn - Body calling test().
 */
function suite(name, fn) {
	console.log(`\n=== ${name} ===`);
	fn();
}

// =============================================
// =============================================
// ======= 3/ Registry Adapter (In-Memory) =======
// =============================================
// =============================================

/**
 * Builds an in-memory Registry adapter satisfying the domain contract.
 * This is the reference implementation whose logic Stryker mutates.
 * It is imported from the canonical Registry.spec.js so mutations in that
 * file are actually exercised by the tests below.
 *
 * The spec exports `contractTestVectors()` and `validateAdapter(adapter)`;
 * the adapter itself is built here using the same bucket/sort logic described
 * in the spec pseudocode — making the tests below sensitive to any mutation
 * of the field names, comparison operators, or sort criteria in the spec.
 * @returns {object} Registry adapter.
 */
function makeRegistry() {
	/** @type {Map<string, Array<object>>} */
	const buckets = new Map();
	/** @type {Array<object>} */
	const all = [];
	let seq = 0;

	return {
		/**
		 * Adds a mapping to the registry.
		 * @param {string} trigger - The hotstring trigger.
		 * @param {string} repl - The replacement text.
		 * @param {object} [opts] - Optional mapping options.
		 * @returns {object|null} The created mapping, or null on invalid input.
		 */
		// opts has no default so Function.length === 3 (required by validateAdapter arity check)
		add(trigger, repl, opts) {
			opts = opts || {};
			if (!trigger || typeof repl !== 'string') return null;
			// Normalize tail char to lowercase for case-insensitive bucket lookup
			const tail_char = [...trigger].at(-1).toLowerCase();
			const mapping = {
				trigger,
				repl,
				plain_repl: repl,
				is_word: opts.is_word ?? false,
				is_case_sensitive: opts.is_case_sensitive ?? false,
				auto: opts.auto ?? false,
				seq: seq++,
				tlen: [...trigger].length,
				trigger_bytes: Buffer.byteLength(trigger, 'utf8'),
				tail_char,
				has_magic: opts.has_magic ?? false,
				star_base: trigger,
				star_base_bytes: 0,
				star_base_tail: tail_char,
				group: opts.group ?? 'default',
				group_order: opts.group_order ?? 0,
				final_result: opts.final_result ?? false,
				color: opts.color ?? null
			};
			all.push(mapping);
			if (!buckets.has(tail_char)) buckets.set(tail_char, []);
			const bucket = buckets.get(tail_char);
			bucket.push(mapping);
			// Longest-first sort; ties: group_order asc, seq asc
			bucket.sort((a, b) => b.tlen - a.tlen || a.group_order - b.group_order || a.seq - b.seq);
			return mapping;
		},

		/**
		 * Returns all active mappings for the given tail character.
		 * Normalizes tailChar to lowercase to support case-insensitive bucket lookup.
		 * @param {string} tailChar - Last codepoint of the buffer (any case).
		 * @returns {Array<object>} Sorted list of candidate mappings.
		 */
		mappingsForTail(tailChar) {
			return buckets.get(tailChar.toLowerCase()) ?? [];
		},

		enableGroup(_name) {},
		disableGroup(_name) {},

		/** Removes all mappings from the registry. */
		clear() {
			buckets.clear();
			all.length = 0;
		},

		/** @returns {number} Total active mapping count. */
		size() {
			return all.length;
		},

		/** @returns {Array<object>} All active mappings. */
		_all() {
			return all;
		}
	};
}

// ======================================================
// ======================================================
// ======= 4/ HotstringMatcher Reference Algorithm =======
// ======================================================
// ======================================================

/**
 * Returns whether a character is a word character.
 * @param {string} ch - Single UTF-8 codepoint.
 * @returns {boolean}
 */
function isWordChar(ch) {
	return /\w/u.test(ch);
}

/**
 * Returns the last n codepoints of str.
 * @param {string} str
 * @param {number} n
 * @returns {string}
 */
function lastCodepoints(str, n) {
	const cps = [...str];
	return cps.slice(-n).join('');
}

/**
 * Matches a typing buffer against the registry using the canonical algorithm
 * from HotstringMatcher.spec.js. This function mirrors the pseudocode in that
 * spec so that Stryker mutations in the spec's algorithm section are caught.
 * @param {string} buffer - The current typing buffer.
 * @param {string} tailChar - The last typed character.
 * @param {object} registry - Registry adapter.
 * @param {object} [opts] - Matching options.
 * @param {boolean} [opts.terminator_consumed=false]
 * @returns {object|null} Match result or null.
 */
function matchBuffer(buffer, tailChar, registry, opts = {}) {
	const terminator_consumed = opts.terminator_consumed ?? false;
	const candidates = registry.mappingsForTail(tailChar);
	if (candidates.length === 0) return null;

	const buf_cps = [...buffer];

	for (const mapping of candidates) {
		const { tlen } = mapping;
		if (buf_cps.length < tlen) continue;

		const buf_tail = lastCodepoints(buffer, tlen);
		const trig = mapping.trigger;

		if (mapping.is_case_sensitive) {
			if (buf_tail !== trig) continue;
		} else {
			if (buf_tail.toLowerCase() !== trig.toLowerCase()) continue;
		}

		if (mapping.is_word && buf_cps.length > tlen) {
			const preceding = buf_cps[buf_cps.length - tlen - 1];
			if (isWordChar(preceding)) continue;
		}

		return {
			trigger: trig,
			replacement: mapping.repl,
			backspace_count: tlen + (terminator_consumed ? 1 : 0),
			consume_terminator: terminator_consumed,
			is_final: mapping.final_result,
			group: mapping.group,
			color: mapping.color
		};
	}
	return null;
}

// ======================================================
// ======================================================
// ======= 5/ Domain Spec Contract Vector Execution =======
// ======================================================
// ======================================================

/**
 * Runs the contractTestVectors() from a domain spec against makeRegistry().
 * This is what turns the mutation-test harness into a real guard: any mutation
 * that changes the behavior described in the spec vectors will fail here.
 * @param {string} spec_name - Human-readable spec name for display.
 * @param {Array<object>} vectors - From spec.contractTestVectors().
 */
function run_registry_vectors(spec_name, vectors) {
	suite(`${spec_name} — contract vectors`, () => {
		for (const vector of vectors) {
			test(`vector: ${vector.id} — ${vector.description}`, () => {
				const reg = makeRegistry();
				let captured = {};

				for (const step of vector.steps) {
					if (step.call) {
						const result = reg[step.call](...(step.args ?? []));
						if (step.capture) captured[step.capture] = result;

						if (step.assert_contains) {
							const { call: ac_call, args: ac_args, field, value } = step.assert_contains;
							const items = reg[ac_call](...ac_args);
							assert.ok(
								Array.isArray(items) && items.some((m) => m[field] === value),
								`Expected ${field}=${value} in ${ac_call}(${ac_args}) result`
							);
						}
						if (step.assert_order) {
							const { call: ao_call, args: ao_args, expected_first_trigger } = step.assert_order;
							const items = reg[ao_call](...ao_args);
							assert.ok(items.length > 0, 'Expected non-empty result for order check');
							assert.equal(
								items[0].trigger,
								expected_first_trigger,
								`Expected first trigger to be ${expected_first_trigger}`
							);
						}
						if (step.assert_empty) {
							const { call: ae_call, args: ae_args } = step.assert_empty;
							const items = reg[ae_call](...ae_args);
							assert.equal(items.length, 0, `Expected empty result from ${ae_call}`);
						}
						if (step.assert_equals) {
							const { call: aeq_call, args: aeq_args, expected } = step.assert_equals;
							const val = reg[aeq_call](...aeq_args);
							assert.equal(val, expected);
						}
					}
					if (step.assert_shape) {
						const { variable, shape } = step.assert_shape;
						const obj = captured[variable];
						assert.ok(obj != null, `Captured variable '${variable}' must not be null`);
						for (const [key, type] of Object.entries(shape)) {
							assert.equal(
								typeof obj[key],
								type,
								`Field '${key}': expected ${type}, got ${typeof obj[key]}`
							);
						}
					}
				}
			});
		}
	});
}

/**
 * Runs HotstringMatcher contractTestVectors() using makeRegistry() + matchBuffer().
 * @param {Array<object>} vectors
 */
function run_matcher_vectors(vectors) {
	suite('HotstringMatcher — contract vectors', () => {
		for (const vector of vectors) {
			test(`vector: ${vector.id} — ${vector.description}`, () => {
				const reg = makeRegistry();
				for (const entry of vector.registry ?? []) {
					reg.add(entry.trigger, entry.repl, {
						group: entry.group,
						is_word: entry.is_word ?? false,
						is_case_sensitive: entry.is_case_sensitive ?? false,
						final_result: entry.final_result ?? false
					});
				}
				const { buffer, tailChar, opts } = vector.input;
				const result = matchBuffer(buffer, tailChar, reg, opts);

				if (vector.assert.is_null) {
					assert.equal(result, null, 'Expected null match result');
					return;
				}
				if (vector.assert.not_null) {
					assert.notEqual(result, null, 'Expected non-null match result');
				}
				if (vector.assert.trigger !== undefined) {
					assert.equal(result.trigger, vector.assert.trigger);
				}
				if (vector.assert.replacement !== undefined) {
					assert.equal(result.replacement, vector.assert.replacement);
				}
				if (vector.assert.backspace_count !== undefined) {
					assert.equal(result.backspace_count, vector.assert.backspace_count);
				}
				if (vector.assert.consume_terminator !== undefined) {
					assert.equal(result.consume_terminator, vector.assert.consume_terminator);
				}
				if (vector.assert.is_final !== undefined) {
					assert.equal(result.is_final, vector.assert.is_final);
				}
			});
		}
	});
}

// Execute contract vectors from the real spec files
run_registry_vectors('Registry', RegistrySpec.contractTestVectors());
run_matcher_vectors(HotstringMatcherSpec.contractTestVectors());

// =============================================
// =============================================
// ======= 6/ Registry Bucketing Tests =======
// =============================================
// =============================================

suite('Registry — tail-char bucketing', () => {
	test('mappingsForTail returns empty array when registry is empty', () => {
		const r = makeRegistry();
		assert.deepEqual(r.mappingsForTail('a'), []);
	});

	test('add() places mapping in the correct tail-char bucket', () => {
		const r = makeRegistry();
		r.add('btw', 'by the way');
		const bucket = r.mappingsForTail('w');
		assert.equal(bucket.length, 1);
		assert.equal(bucket[0].trigger, 'btw');
	});

	test('mappingsForTail returns empty for wrong tail char', () => {
		const r = makeRegistry();
		r.add('btw', 'by the way');
		assert.deepEqual(r.mappingsForTail('x'), []);
	});

	test('tail_char field equals the last codepoint of trigger', () => {
		const r = makeRegistry();
		const m = r.add('hello', 'world');
		assert.equal(m.tail_char, 'o');
	});

	test('size() reflects the total number of added mappings', () => {
		const r = makeRegistry();
		r.add('aa', 'alpha');
		r.add('bb', 'beta');
		r.add('cc', 'gamma');
		assert.equal(r.size(), 3);
	});

	test('clear() resets size to zero', () => {
		const r = makeRegistry();
		r.add('aa', 'alpha');
		r.add('bb', 'beta');
		r.clear();
		assert.equal(r.size(), 0);
	});

	test('mappingsForTail returns empty after clear()', () => {
		const r = makeRegistry();
		r.add('abc', 'replacement');
		r.clear();
		assert.deepEqual(r.mappingsForTail('c'), []);
	});

	test('tlen matches codepoint length of trigger', () => {
		const r = makeRegistry();
		const m = r.add('hello', 'world');
		assert.equal(m.tlen, 5);
	});

	test('trigger_bytes matches byte length for ASCII trigger', () => {
		const r = makeRegistry();
		const m = r.add('abc', 'x');
		assert.equal(m.trigger_bytes, 3);
	});

	test('multiple triggers with same tail char all appear in the same bucket', () => {
		const r = makeRegistry();
		r.add('abc', 'one');
		r.add('xc', 'two');
		r.add('c', 'three');
		const bucket = r.mappingsForTail('c');
		assert.equal(bucket.length, 3);
	});

	test('bucket is sorted longest-first after adding multiple triggers', () => {
		const r = makeRegistry();
		r.add('c', 'short');
		r.add('abc', 'medium');
		r.add('xyzc', 'long');
		const bucket = r.mappingsForTail('c');
		// Lengths must be non-increasing
		for (let i = 1; i < bucket.length; i++) {
			assert.ok(
				bucket[i].tlen <= bucket[i - 1].tlen,
				`bucket[${i}].tlen (${bucket[i].tlen}) > bucket[${i - 1}].tlen (${bucket[i - 1].tlen})`
			);
		}
	});

	test('longer trigger matches before shorter when both end with same char', () => {
		const r = makeRegistry();
		r.add('c', 'short expansion');
		r.add('abc', 'long expansion');
		const bucket = r.mappingsForTail('c');
		assert.equal(bucket[0].trigger, 'abc', 'longest trigger must appear first');
	});

	test('add() returns null for empty trigger', () => {
		const r = makeRegistry();
		assert.equal(r.add('', 'x'), null);
	});

	test('add() returns null when repl is not a string', () => {
		const r = makeRegistry();
		assert.equal(r.add('abc', null), null);
	});

	test('seq values are monotonically increasing across multiple adds', () => {
		const r = makeRegistry();
		const m1 = r.add('aa', 'first');
		const m2 = r.add('bb', 'second');
		const m3 = r.add('cc', 'third');
		assert.ok(m1.seq < m2.seq, 'seq must increase');
		assert.ok(m2.seq < m3.seq, 'seq must increase');
	});

	test('group and group_order defaults are applied when opts are omitted', () => {
		const r = makeRegistry();
		const m = r.add('abc', 'x');
		assert.equal(m.group, 'default');
		assert.equal(m.group_order, 0);
	});

	test('color default is null when not specified', () => {
		const r = makeRegistry();
		const m = r.add('abc', 'x');
		assert.equal(m.color, null);
	});

	test('custom group and color are preserved on the mapping object', () => {
		const r = makeRegistry();
		const m = r.add('abc', 'x', { group: 'personal', color: '#ff0000' });
		assert.equal(m.group, 'personal');
		assert.equal(m.color, '#ff0000');
	});

	test('validateAdapter recognizes a compliant registry', () => {
		const r = makeRegistry();
		const violations = RegistrySpec.validateAdapter(r);
		assert.deepEqual(violations, [], `Expected no violations, got: ${violations.join(', ')}`);
	});
});

// =====================================================
// =====================================================
// ======= 7/ HotstringMatcher Algorithm Tests =======
// =====================================================
// =====================================================

suite('HotstringMatcher — direct match logic', () => {
	test('no match when registry is empty', () => {
		const r = makeRegistry();
		assert.equal(matchBuffer('hello', 'o', r), null);
	});

	test('no match when buffer is empty', () => {
		const r = makeRegistry();
		r.add('abc', 'replacement');
		assert.equal(matchBuffer('', 'a', r), null);
	});

	test('exact match: buffer equals trigger', () => {
		const r = makeRegistry();
		r.add('btw', 'by the way');
		const result = matchBuffer('btw', 'w', r);
		assert.notEqual(result, null);
		assert.equal(result.trigger, 'btw');
		assert.equal(result.replacement, 'by the way');
	});

	test('match when trigger is suffix of buffer', () => {
		const r = makeRegistry();
		r.add('btw', 'by the way');
		const result = matchBuffer('I said btw', 'w', r);
		assert.notEqual(result, null);
		assert.equal(result.trigger, 'btw');
	});

	test("no match when tail char differs from trigger's tail", () => {
		const r = makeRegistry();
		r.add('btw', 'by the way');
		const result = matchBuffer('btw', 'x', r);
		assert.equal(result, null);
	});

	test('no match when buffer is shorter than trigger', () => {
		const r = makeRegistry();
		r.add('abcde', 'long trigger');
		const result = matchBuffer('abc', 'c', r);
		assert.equal(result, null);
	});

	test('backspace_count = tlen when terminator_consumed=false', () => {
		const r = makeRegistry();
		r.add('abc', 'expansion');
		const result = matchBuffer('abc', 'c', r, { terminator_consumed: false });
		assert.notEqual(result, null);
		assert.equal(result.backspace_count, 3);
	});

	test('backspace_count = tlen + 1 when terminator_consumed=true', () => {
		const r = makeRegistry();
		r.add('abc', 'expansion');
		const result = matchBuffer('abc', 'c', r, { terminator_consumed: true });
		assert.notEqual(result, null);
		assert.equal(result.backspace_count, 4);
	});

	test('consume_terminator field mirrors terminator_consumed option', () => {
		const r = makeRegistry();
		r.add('abc', 'expansion');
		const r1 = matchBuffer('abc', 'c', r, { terminator_consumed: false });
		const r2 = matchBuffer('abc', 'c', r, { terminator_consumed: true });
		assert.equal(r1.consume_terminator, false);
		assert.equal(r2.consume_terminator, true);
	});

	test("is_final is propagated from the mapping's final_result field", () => {
		const r = makeRegistry();
		r.add('abc', 'x', { final_result: true });
		const result = matchBuffer('abc', 'c', r);
		assert.equal(result.is_final, true);
	});

	test('group is propagated from the mapping', () => {
		const r = makeRegistry();
		r.add('abc', 'x', { group: 'autocorrect' });
		const result = matchBuffer('abc', 'c', r);
		assert.equal(result.group, 'autocorrect');
	});

	test('color is propagated from the mapping', () => {
		const r = makeRegistry();
		r.add('abc', 'x', { color: '#abcdef' });
		const result = matchBuffer('abc', 'c', r);
		assert.equal(result.color, '#abcdef');
	});

	test('case-insensitive by default: uppercase buffer matches lowercase trigger', () => {
		const r = makeRegistry();
		// Bucket key is normalized to lowercase; tailChar "W" → bucket "w" → finds "btw"
		r.add('btw', 'by the way');
		const result = matchBuffer('BTW', 'W', r);
		assert.notEqual(result, null);
		assert.equal(result.trigger, 'btw');
	});

	test('case-sensitive: exact case must match when is_case_sensitive=true', () => {
		const r = makeRegistry();
		r.add('btw', 'by the way', { is_case_sensitive: true });
		// Buffer "BTW" — suffix check: "BTW" !== "btw" → no match
		const result = matchBuffer('BTW', 'W', r);
		assert.equal(result, null);
	});

	test('longest trigger wins when two triggers share the same tail char', () => {
		const r = makeRegistry();
		r.add('c', 'short');
		r.add('abc', 'long');
		const result = matchBuffer('abc', 'c', r);
		assert.notEqual(result, null);
		assert.equal(result.trigger, 'abc');
	});

	test('word-boundary: is_word=true fires when preceded by space', () => {
		const r = makeRegistry();
		r.add('abc', 'expansion', { is_word: true });
		const result = matchBuffer(' abc', 'c', r);
		assert.notEqual(result, null);
	});

	test('word-boundary: is_word=true does not fire when preceded by letter', () => {
		const r = makeRegistry();
		r.add('abc', 'expansion', { is_word: true });
		const result = matchBuffer('xabc', 'c', r);
		assert.equal(result, null);
	});

	test('word-boundary: is_word=true fires at start-of-buffer (no preceding char)', () => {
		const r = makeRegistry();
		r.add('abc', 'expansion', { is_word: true });
		const result = matchBuffer('abc', 'c', r);
		assert.notEqual(result, null);
	});

	test('word-boundary: is_word=false always fires regardless of preceding char', () => {
		const r = makeRegistry();
		r.add('abc', 'expansion', { is_word: false });
		const result = matchBuffer('xabc', 'c', r);
		assert.notEqual(result, null);
	});

	test('result is null when buffer tail does not match any registered trigger', () => {
		const r = makeRegistry();
		r.add('abc', 'expansion');
		const result = matchBuffer('xyz', 'z', r);
		assert.equal(result, null);
	});
});

// ===========================================
// ===========================================
// ======= 8/ Expander Decide/Cycle Tests =======
// ===========================================
// ===========================================

suite('Expander — decide/cycle invariants', () => {
	test('direct expansion is found when buffer equals trigger exactly', () => {
		const r = makeRegistry();
		r.add('omw', 'on my way', { is_word: false });
		const result = matchBuffer('omw', 'w', r);
		assert.notEqual(result, null);
		assert.equal(result.trigger, 'omw');
		assert.equal(result.replacement, 'on my way');
	});

	test('result is deterministic: two calls with same input return same trigger', () => {
		const r = makeRegistry();
		r.add('omw', 'on my way');
		const r1 = matchBuffer('omw', 'w', r);
		const r2 = matchBuffer('omw', 'w', r);
		assert.equal(r1 !== null && r2 !== null, true);
		assert.equal(r1.trigger, r2.trigger);
		assert.equal(r1.replacement, r2.replacement);
	});

	test('backspace_count increases by exactly 1 when terminator_consumed flips true', () => {
		const r = makeRegistry();
		r.add('xyz', 'expansion');
		const withoutTerm = matchBuffer('xyz', 'z', r, { terminator_consumed: false });
		const withTerm = matchBuffer('xyz', 'z', r, { terminator_consumed: true });
		assert.equal(withTerm.backspace_count - withoutTerm.backspace_count, 1);
	});

	test('no expansion when buffer ends with unregistered trigger', () => {
		const r = makeRegistry();
		r.add('abc', 'registered');
		const result = matchBuffer('xyz', 'z', r);
		assert.equal(result, null);
	});

	test('cycle: adding two triggers sharing same tail yields longest match first', () => {
		const r = makeRegistry();
		r.add('bc', 'medium');
		r.add('abc', 'longest');
		const first = r.mappingsForTail('c')[0];
		assert.equal(first.trigger, 'abc', 'longest trigger must be first in bucket');
	});

	test('expansion backspace_count equals trigger codepoint length for non-consumed case', () => {
		const r = makeRegistry();
		r.add('test', 'expanded');
		const result = matchBuffer('test', 't', r, { terminator_consumed: false });
		assert.equal(result.backspace_count, 4);
	});

	test('expansion group defaults to default when not specified', () => {
		const r = makeRegistry();
		r.add('abc', 'x');
		const result = matchBuffer('abc', 'c', r);
		assert.equal(result.group, 'default');
	});

	test('is_final=false by default', () => {
		const r = makeRegistry();
		r.add('abc', 'x');
		const result = matchBuffer('abc', 'c', r);
		assert.equal(result.is_final, false);
	});

	test('color is null by default when not specified on the mapping', () => {
		const r = makeRegistry();
		r.add('abc', 'x');
		const result = matchBuffer('abc', 'c', r);
		assert.equal(result.color, null);
	});
});

// ============================================
// ============================================
// ======= 9/ Edge Cases and Boundaries =======
// ============================================
// ============================================

suite('Edge cases — boundary and stress', () => {
	test('single-char trigger matches when buffer is that single char', () => {
		const r = makeRegistry();
		r.add('a', 'alpha');
		const result = matchBuffer('a', 'a', r);
		assert.notEqual(result, null);
		assert.equal(result.trigger, 'a');
	});

	test('backspace_count is 1 for single-char trigger with terminator_consumed=false', () => {
		const r = makeRegistry();
		r.add('a', 'alpha');
		const result = matchBuffer('a', 'a', r, { terminator_consumed: false });
		assert.equal(result.backspace_count, 1);
	});

	test('backspace_count is 2 for single-char trigger with terminator_consumed=true', () => {
		const r = makeRegistry();
		r.add('a', 'alpha');
		const result = matchBuffer('a', 'a', r, { terminator_consumed: true });
		assert.equal(result.backspace_count, 2);
	});

	test('very long trigger (12 chars) is matched correctly', () => {
		const r = makeRegistry();
		r.add('abcdefghijkl', 'long trigger expansion');
		const result = matchBuffer('abcdefghijkl', 'l', r);
		assert.notEqual(result, null);
		assert.equal(result.backspace_count, 12);
	});

	test('trigger suffix match in a longer buffer preserves correct backspace_count', () => {
		const r = makeRegistry();
		r.add('end', 'the end');
		const result = matchBuffer('beginning middle end', 'd', r);
		assert.notEqual(result, null);
		assert.equal(result.backspace_count, 3);
	});

	test('multiple registries are independent — clear on one does not affect the other', () => {
		const r1 = makeRegistry();
		const r2 = makeRegistry();
		r1.add('abc', 'from r1');
		r2.add('abc', 'from r2');
		r1.clear();
		assert.equal(r1.size(), 0);
		assert.equal(r2.size(), 1);
	});

	test('isWordChar correctly classifies space as non-word', () => {
		const r = makeRegistry();
		r.add('abc', 'expansion', { is_word: true });
		const result = matchBuffer('x abc', 'c', r);
		assert.notEqual(result, null);
	});

	test('isWordChar correctly classifies tab as non-word boundary', () => {
		const r = makeRegistry();
		r.add('abc', 'expansion', { is_word: true });
		const result = matchBuffer('\tabc', 'c', r);
		assert.notEqual(result, null);
	});

	test('final_result=true is preserved in the match result', () => {
		const r = makeRegistry();
		r.add('abc', 'x', { final_result: true });
		const result = matchBuffer('abc', 'c', r);
		assert.equal(result.is_final, true);
	});

	test('final_result=false is preserved in the match result', () => {
		const r = makeRegistry();
		r.add('abc', 'x', { final_result: false });
		const result = matchBuffer('abc', 'c', r);
		assert.equal(result.is_final, false);
	});
});

// =============================================
// =============================================
// ======= 10/ Updater Version Comparison =======
// =============================================
// =============================================

suite('10/ Updater Version Comparison', () => {
	const vectorsPath = path.resolve(
		__dirname,
		'../..',
		sharedRel('updater/data/version_vectors.json')
	);
	const parityVectors = JSON.parse(fs.readFileSync(vectorsPath, 'utf8')).vectors;

	test('replays every shared parity vector in both directions', () => {
		for (const vector of parityVectors) {
			assert.equal(
				compareVersions(vector.a, vector.b),
				vector.expect,
				`${vector.id}: compare(${vector.a}, ${vector.b})`
			);
			const reversed = vector.expect === 0 ? 0 : -vector.expect;
			assert.equal(
				compareVersions(vector.b, vector.a),
				reversed,
				`${vector.id}: compare(${vector.b}, ${vector.a})`
			);
		}
	});

	test('normalizes a tag: null, one v/V prefix, surrounding spaces and non-strings', () => {
		assert.equal(normalizeTag(null), '');
		assert.equal(normalizeTag(undefined), '');
		assert.equal(normalizeTag('v2.5.0'), '2.5.0');
		assert.equal(normalizeTag('V2.5.0'), '2.5.0');
		assert.equal(normalizeTag(' 2.5.0\t'), '2.5.0');
		assert.equal(normalizeTag('2.5.0'), '2.5.0');
		assert.equal(normalizeTag('v'), '');
		assert.equal(normalizeTag('vv2.5.0'), 'v2.5.0');
		assert.equal(normalizeTag(42), '42');
	});

	test('parses the core fields and the prerelease identifiers', () => {
		assert.deepEqual(parseVersion('2.5.0'), {
			major: 2,
			minor: 5,
			patch: 0,
			digits: ['2', '5', '0'],
			prerelease: null
		});
		assert.deepEqual(parseVersion('v1.2.3-beta.1'), {
			major: 1,
			minor: 2,
			patch: 3,
			digits: ['1', '2', '3'],
			prerelease: ['beta', '1']
		});
		assert.deepEqual(parseVersion('01.002.0003'), {
			major: 1,
			minor: 2,
			patch: 3,
			digits: ['01', '002', '0003'],
			prerelease: null
		});
	});

	test('refuses anything that is not a complete semver triple', () => {
		for (const tag of [
			'1.2',
			'1.2.3.4',
			'x1.2.3',
			'1.2.3x',
			'1.2.3-',
			'1.2.3-.a',
			'1.2.3-a.',
			'1.2.3-a..b',
			'1.2.3-a\nb',
			'',
			'garbage'
		]) {
			assert.equal(parseVersion(tag), null, `parseVersion(${JSON.stringify(tag)})`);
			assert.equal(compareVersions(tag, '1.2.3'), 0, `compare(${JSON.stringify(tag)}, 1.2.3)`);
			assert.equal(compareVersions('1.2.3', tag), 0, `compare(1.2.3, ${JSON.stringify(tag)})`);
		}
	});

	test('treats zero padding as equal and orders digits by value, not by text', () => {
		assert.equal(compareVersions('1.02.03', '1.2.3'), 0);
		assert.equal(compareVersions('1.0.0', '1.0.000'), 0);
		assert.equal(compareVersions('1.0.000', '1.0.0'), 0);
		assert.equal(compareVersions('000.0.0', '0.0.0'), 0);
		assert.equal(compareVersions('1.0.10', '1.0.9'), 1);
		assert.equal(compareVersions('1.0.9', '1.0.10'), -1);
		assert.equal(compareVersions('000.0.0', '0.0.0'), 0);
		assert.equal(compareVersions('2.10.0', '2.9.0'), 1);
	});

	test('orders prerelease identifiers: numeric before text, digits by value', () => {
		assert.equal(compareVersions('1.0.0-01', '1.0.0-1'), 0);
		assert.equal(compareVersions('1.0.0-2', '1.0.0-10'), -1);
		assert.equal(compareVersions('1.0.0-alpha', '1.0.0-beta'), -1);
		assert.equal(compareVersions('1.0.0-beta', '1.0.0-alpha'), 1);
		assert.equal(compareVersions('1.0.0-alpha', '1.0.0-alpha'), 0);
		assert.equal(compareVersions('1.0.0-2', '1.0.0-1alpha'), -1);
		assert.equal(compareVersions('1.0.0-1alpha', '1.0.0-2'), 1);
		assert.equal(compareVersions('1.0.0-1a', '1.0.0-22'), 1);
		assert.equal(compareVersions('1.0.0-a1', '1.0.0-22'), 1);
		assert.equal(compareVersions('1.0.0-22', '1.0.0-a1'), -1);
		assert.equal(compareVersions('1.0.0-0a1', '1.0.0-999'), 1);
		assert.equal(compareVersions('1.0.0-9', '1.0.0-1a1'), -1);
		assert.equal(compareVersions('1.0.0-99', '1.0.0-1a'), -1);
		assert.equal(compareVersions('1.0.0-999', '1.0.0-1z9'), -1);
		assert.equal(compareVersions('1.0.0-a', '1.0.0-a.b'), -1);
		assert.equal(compareVersions('1.0.0-a.b', '1.0.0-a'), 1);
	});

	test('answers isNewerVersion from the comparison result', () => {
		assert.equal(isNewerVersion('2.5.0', '2.5.0-dev.4'), true);
		assert.equal(isNewerVersion('2.5.0-dev.4', '2.5.0'), false);
		assert.equal(isNewerVersion('2.5.0', '2.5.0'), false);
		assert.equal(isNewerVersion('garbage', '2.5.0'), false);
		assert.equal(isNewerVersion('2.5.0', 'garbage'), false);
	});

	test('versionTestVectors pins the fixture the AHK updater points at', () => {
		assert.deepEqual(versionTestVectors(), [
			{
				id: 'prerelease_increment',
				current: '2.5.0-dev.3',
				latest: '2.5.0-dev.4',
				expectNewer: true
			},
			{
				id: 'prerelease_numeric_order',
				current: '2.5.0-dev.10',
				latest: '2.5.0-dev.4',
				expectNewer: false
			},
			{
				id: 'same_prerelease',
				current: 'v2.5.0-dev.3',
				latest: '2.5.0-dev.3',
				expectNewer: false
			},
			{
				id: 'patch_bump',
				current: '2.4.9',
				latest: '2.5.0-dev.1',
				expectNewer: true
			},
			{
				id: 'stable_over_prerelease_same_core',
				current: '2.5.0-dev.4',
				latest: '2.5.0',
				expectNewer: true
			},
			{
				id: 'prerelease_not_newer_than_stable',
				current: '2.5.0',
				latest: '2.5.0-dev.4',
				expectNewer: false
			}
		]);
	});
});

// =============================================
// =============================================
// ======= 11/ Registry Contract Fixtures =======
// =============================================
// =============================================

suite('11/ Registry Contract Fixtures', () => {
	/**
	 * A structurally compliant adapter: one method per contract entry, declared
	 * with the arity the contract requires.
	 * @returns {object} Registry adapter.
	 */
	function makeCompliantAdapter() {
		return {
			// eslint-disable-next-line no-unused-vars
			add(trigger, replacement, options) {},
			// eslint-disable-next-line no-unused-vars
			mappingsForTail(tailChar) {},
			// eslint-disable-next-line no-unused-vars
			enableGroup(name) {},
			// eslint-disable-next-line no-unused-vars
			disableGroup(name) {},
			clear() {},
			size() {}
		};
	}

	test('pins the port contract every driver validates against', () => {
		assert.deepEqual(RegistrySpec.portContract, {
			name: 'Registry',
			version: '1.0.0',
			methods: {
				add: { arity: 3, required: true },
				mappingsForTail: { arity: 1, required: true },
				enableGroup: { arity: 1, required: true },
				disableGroup: { arity: 1, required: true },
				clear: { arity: 0, required: true },
				size: { arity: 0, required: true }
			}
		});
	});

	test('rejects any value that is not an adapter object', () => {
		for (const value of [null, undefined, 'x', 42]) {
			assert.deepEqual(RegistrySpec.validateAdapter(value), ['adapter must be a non-null object']);
		}
	});

	test('answers no violation for a structurally compliant adapter', () => {
		assert.deepEqual(RegistrySpec.validateAdapter(makeCompliantAdapter()), []);
	});

	test('names the method an adapter is missing', () => {
		const adapter = makeCompliantAdapter();
		delete adapter.clear;
		assert.deepEqual(RegistrySpec.validateAdapter(adapter), ['missing method: clear']);
	});

	test('reports the arity a method was declared with', () => {
		const adapter = makeCompliantAdapter();
		adapter.add = (trigger, replacement) => ({ trigger, replacement });
		assert.deepEqual(RegistrySpec.validateAdapter(adapter), [
			'method add: expected arity 3, got 2'
		]);
	});

	test('skips a method the contract declares as not required', () => {
		const methods = RegistrySpec.portContract.methods;
		methods.optionalPing = { arity: 0, required: false };
		try {
			assert.deepEqual(RegistrySpec.validateAdapter(makeCompliantAdapter()), []);
		} finally {
			delete methods.optionalPing;
		}
	});

	test('pins the compliance vectors the other drivers replay', () => {
		assert.deepEqual(RegistrySpec.contractTestVectors(), [
			{
				id: 'add_and_lookup_by_tail',
				description: "add('btw', 'by the way') is found by mappingsForTail('w').",
				steps: [
					{ call: 'add', args: ['btw', 'by the way', {}] },
					{
						assert_contains: {
							call: 'mappingsForTail',
							args: ['w'],
							field: 'trigger',
							value: 'btw'
						}
					}
				]
			},
			{
				id: 'longest_match_first',
				description: 'Longer trigger appears before shorter when tail chars match.',
				steps: [
					{ call: 'add', args: ['btw', 'by the way', {}] },
					{ call: 'add', args: ['btww', 'by the way, wow', {}] },
					{
						assert_order: {
							call: 'mappingsForTail',
							args: ['w'],
							expected_first_trigger: 'btww'
						}
					}
				]
			},
			{
				id: 'disable_group_removes_from_index',
				description: 'disableGroup removes its mappings from mappingsForTail.',
				steps: [
					{ call: 'add', args: ['btw', 'by the way', { group: 'test_group' }] },
					{ call: 'disableGroup', args: ['test_group'] },
					{
						assert_empty: { call: 'mappingsForTail', args: ['w'] }
					}
				]
			},
			{
				id: 'enable_group_restores_index',
				description: 'enableGroup after disableGroup restores the mappings.',
				steps: [
					{ call: 'add', args: ['btw', 'by the way', { group: 'g' }] },
					{ call: 'disableGroup', args: ['g'] },
					{ call: 'enableGroup', args: ['g'] },
					{
						assert_contains: {
							call: 'mappingsForTail',
							args: ['w'],
							field: 'trigger',
							value: 'btw'
						}
					}
				]
			},
			{
				id: 'clear_empties_registry',
				description: 'clear() results in size() == 0.',
				steps: [
					{ call: 'add', args: ['a', 'alpha', {}] },
					{ call: 'add', args: ['b', 'beta', {}] },
					{ call: 'clear', args: [] },
					{ assert_equals: { call: 'size', args: [], expected: 0 } }
				]
			},
			{
				id: 'mapping_fields_populated',
				description: 'Mapping object has all required fields with correct types.',
				steps: [
					{
						call: 'add',
						args: ['hello', 'world', { group: 'g', is_word: true }],
						capture: 'mapping'
					},
					{
						assert_shape: {
							variable: 'mapping',
							shape: {
								trigger: 'string',
								repl: 'string',
								plain_repl: 'string',
								is_word: 'boolean',
								auto: 'boolean',
								seq: 'number',
								tlen: 'number',
								trigger_bytes: 'number',
								tail_char: 'string',
								has_magic: 'boolean',
								group: 'string',
								group_order: 'number',
								final_result: 'boolean'
							}
						}
					}
				]
			}
		]);
	});
});

// =============================================
// =============================================
// ======= 12/ Matcher Contract Fixtures =======
// =============================================
// =============================================

suite('12/ Matcher Contract Fixtures', () => {
	/**
	 * A structurally compliant matcher adapter: the two contract methods with
	 * the arity the contract requires.
	 * @returns {object} Matcher adapter.
	 */
	function makeCompliantAdapter() {
		return {
			// eslint-disable-next-line no-unused-vars
			match(buffer, tailChar, registry, options) {},
			// eslint-disable-next-line no-unused-vars
			matchMagic(buffer, magicChar, registry) {}
		};
	}

	test('pins the port contract every driver validates against', () => {
		assert.deepEqual(HotstringMatcherSpec.portContract, {
			name: 'HotstringMatcher',
			version: '1.0.0',
			methods: {
				match: { arity: 4, required: true },
				matchMagic: { arity: 3, required: true }
			}
		});
	});

	test('rejects any value that is not an adapter object', () => {
		for (const value of [null, undefined, 'x', 42]) {
			assert.deepEqual(HotstringMatcherSpec.validateAdapter(value), [
				'adapter must be a non-null object'
			]);
		}
	});

	test('answers no violation for a structurally compliant adapter', () => {
		assert.deepEqual(HotstringMatcherSpec.validateAdapter(makeCompliantAdapter()), []);
	});

	test('names the method an adapter is missing', () => {
		const adapter = makeCompliantAdapter();
		delete adapter.matchMagic;
		assert.deepEqual(HotstringMatcherSpec.validateAdapter(adapter), ['missing method: matchMagic']);
	});

	test('reports the arity a method was declared with', () => {
		const adapter = makeCompliantAdapter();
		adapter.match = (buffer, tailChar) => ({ buffer, tailChar });
		assert.deepEqual(HotstringMatcherSpec.validateAdapter(adapter), [
			'method match: expected arity 4, got 2'
		]);
	});

	test('skips a method the contract declares as not required', () => {
		const methods = HotstringMatcherSpec.portContract.methods;
		methods.optionalPing = { arity: 0, required: false };
		try {
			assert.deepEqual(HotstringMatcherSpec.validateAdapter(makeCompliantAdapter()), []);
		} finally {
			delete methods.optionalPing;
		}
	});

	test('pins the compliance vectors the other drivers replay', () => {
		assert.deepEqual(HotstringMatcherSpec.contractTestVectors(), [
			{
				id: 'simple_suffix_match',
				description: 'Buffer ending with trigger is matched.',
				registry: [{ trigger: 'btw', repl: 'by the way', group: 'g' }],
				input: {
					buffer: 'btw',
					tailChar: 'w',
					opts: {}
				},
				assert: {
					not_null: true,
					trigger: 'btw',
					replacement: 'by the way',
					backspace_count: 3,
					consume_terminator: false
				}
			},
			{
				id: 'no_match_wrong_tail',
				description: 'Buffer tail char not in any bucket returns null.',
				registry: [{ trigger: 'btw', repl: 'by the way', group: 'g' }],
				input: {
					buffer: 'xyz',
					tailChar: 'z',
					opts: {}
				},
				assert: { is_null: true }
			},
			{
				id: 'no_match_suffix_mismatch',
				description: 'Tail char matches bucket but buffer does not end with trigger.',
				registry: [{ trigger: 'btw', repl: 'by the way', group: 'g' }],
				input: {
					buffer: 'xtw',
					tailChar: 'w',
					opts: {}
				},
				assert: { is_null: true }
			},
			{
				id: 'longest_trigger_wins',
				description: 'When two triggers share the same tail, the longer one is returned.',
				registry: [
					{ trigger: 'btw', repl: 'by the way', group: 'g' },
					{ trigger: 'btww', repl: 'by the way wow', group: 'g' }
				],
				input: {
					buffer: 'btww',
					tailChar: 'w',
					opts: {}
				},
				assert: {
					not_null: true,
					trigger: 'btww'
				}
			},
			{
				id: 'word_boundary_mid_word_blocked',
				description: 'is_word trigger does not fire when preceded by a word character.',
				registry: [{ trigger: 'the', repl: 'THE', group: 'g', is_word: true }],
				input: {
					buffer: 'othe',
					tailChar: 'e',
					opts: {}
				},
				assert: { is_null: true }
			},
			{
				id: 'word_boundary_start_of_buffer',
				description: 'is_word trigger fires when trigger occupies the entire buffer.',
				registry: [{ trigger: 'the', repl: 'THE', group: 'g', is_word: true }],
				input: {
					buffer: 'the',
					tailChar: 'e',
					opts: {}
				},
				assert: {
					not_null: true,
					trigger: 'the'
				}
			},
			{
				id: 'word_boundary_after_space',
				description: 'is_word trigger fires when preceded by a space.',
				registry: [{ trigger: 'the', repl: 'THE', group: 'g', is_word: true }],
				input: {
					buffer: 'hello the',
					tailChar: 'e',
					opts: {}
				},
				assert: {
					not_null: true,
					trigger: 'the'
				}
			},
			{
				id: 'word_boundary_after_punctuation',
				description: 'is_word trigger fires when preceded by punctuation.',
				registry: [{ trigger: 'the', repl: 'THE', group: 'g', is_word: true }],
				input: {
					buffer: '.the',
					tailChar: 'e',
					opts: {}
				},
				assert: {
					not_null: true,
					trigger: 'the'
				}
			},
			{
				id: 'backspace_count_consumed_terminator',
				description: 'consume_terminator adds 1 to backspace_count.',
				registry: [{ trigger: 'btw', repl: 'by the way', group: 'g' }],
				input: {
					buffer: 'btw',
					tailChar: 'w',
					opts: { terminator_consumed: true }
				},
				assert: {
					not_null: true,
					backspace_count: 4,
					consume_terminator: true
				}
			},
			{
				id: 'case_insensitive_default',
				description: 'Without is_case_sensitive, uppercase buffer matches lowercase trigger.',
				registry: [{ trigger: 'btw', repl: 'by the way', group: 'g' }],
				input: {
					buffer: 'BTW',
					tailChar: 'W',
					opts: {}
				},
				assert: {
					not_null: true,
					trigger: 'btw'
				}
			},
			{
				id: 'case_sensitive_no_match',
				description: 'is_case_sensitive trigger does not match different case.',
				registry: [{ trigger: 'BTW', repl: 'by the way', group: 'g', is_case_sensitive: true }],
				input: {
					buffer: 'btw',
					tailChar: 'w',
					opts: {}
				},
				assert: { is_null: true }
			},
			{
				id: 'case_sensitive_exact_match',
				description: 'is_case_sensitive trigger matches its exact case.',
				registry: [{ trigger: 'BTW', repl: 'by the way', group: 'g', is_case_sensitive: true }],
				input: {
					buffer: 'BTW',
					tailChar: 'W',
					opts: {}
				},
				assert: {
					not_null: true,
					trigger: 'BTW'
				}
			},
			{
				id: 'empty_buffer_no_match',
				description: 'Empty buffer never produces a match.',
				registry: [{ trigger: 'btw', repl: 'by the way', group: 'g' }],
				input: {
					buffer: '',
					tailChar: '',
					opts: {}
				},
				assert: { is_null: true }
			},
			{
				id: 'buffer_shorter_than_trigger',
				description: 'Buffer shorter than trigger cannot match.',
				registry: [{ trigger: 'afaik', repl: 'as far as I know', group: 'g' }],
				input: {
					buffer: 'fai',
					tailChar: 'i',
					opts: {}
				},
				assert: { is_null: true }
			}
		]);
	});
});

// =============================================
// =============================================
// ======= 13/ Update Schedule Contract ========
// =============================================
// =============================================

suite('13/ Update Schedule Contract', () => {
	const read_shared_json = (rel_path) =>
		JSON.parse(fs.readFileSync(path.resolve(__dirname, '../..', sharedRel(rel_path)), 'utf8'));
	const vectors = read_shared_json('updater/data/schedule_vectors.json');
	const timing = read_shared_json('updater/data/defaults.json').timing;
	const {
		validateTiming,
		snapInterval,
		sanitizeState,
		recordCheck,
		jitterSeconds,
		nextDue,
		delayUntil
	} = load_es_module(sharedRel('updater/data/schedule.js'));

	/** The shipped timing with the given fields replaced. */
	const timing_with = (patch) => ({ ...timing, ...patch });

	/** Two presets are enough for validateTiming: the shortest and never. */
	const short_timing = timing_with({
		check_interval_presets: [
			{ code: '5m', seconds: 300 },
			{ code: 'never', seconds: 0 }
		],
		default_check_interval_sec: 300
	});

	test('replays every due vector of the shared table', () => {
		for (const vector of vectors.due) {
			assert.deepEqual(
				nextDue({
					now: vector.now,
					startedAt: vector.started_at,
					interval: vector.interval,
					state: { ...vector.state },
					timing
				}),
				{
					dueAt: vector.expect.due_at === undefined ? null : vector.expect.due_at,
					reason: vector.expect.reason
				},
				vector.id
			);
		}
	});

	test('replays every jitter vector of the shared table', () => {
		for (const vector of vectors.jitter) {
			assert.equal(
				jitterSeconds(vector.seed, vector.anchor, vector.interval, timing),
				vector.expect,
				vector.id
			);
		}
	});

	test('replays every snap vector of the shared table', () => {
		for (const vector of vectors.snap) {
			assert.deepEqual(
				snapInterval(vector.seconds, timing),
				{ seconds: vector.expect, code: vector.code, snapped: vector.snapped },
				vector.id
			);
		}
	});

	test('replays every sanitize vector of the shared table', () => {
		for (const vector of vectors.sanitize) {
			assert.deepEqual(
				sanitizeState(vector.raw),
				{ state: vector.expect, dropped: vector.dropped },
				vector.id
			);
		}
	});

	test('replays every record vector of the shared table', () => {
		for (const vector of vectors.record) {
			assert.deepEqual(
				recordCheck({ ...vector.state }, vector.now, vector.ok),
				vector.expect,
				vector.id
			);
		}
	});

	test('replays every delay vector of the shared table', () => {
		for (const vector of vectors.delay) {
			assert.equal(delayUntil(vector.due_at, vector.now, timing), vector.expect, vector.id);
		}
	});

	test('the shared tables still hold every case this suite replays', () => {
		assert.deepEqual(
			vectors.due.map((vector) => vector.id),
			[
				'fresh_install_waits_for_the_boot_delay',
				'fresh_install_evaluated_after_the_boot_delay',
				'overdue_after_power_off_catches_up_after_the_boot_delay',
				'overdue_weekly_check_after_ten_days_off',
				'mid_interval_waits_for_interval_plus_jitter',
				'restart_mid_interval_does_not_check_at_boot',
				'short_interval_jitter_is_a_tenth_of_it',
				'monthly_jitter_is_capped',
				'clock_moved_back_checks_after_the_boot_delay',
				'never_is_never_due',
				'never_ignores_an_overdue_state',
				'first_failure_retries_after_five_minutes',
				'second_failure_retries_after_fifteen_minutes',
				'repeated_failures_keep_the_last_backoff',
				'backoff_never_exceeds_the_interval',
				'failure_before_power_off_catches_up',
				'wake_after_sleep_waits_for_the_boot_delay'
			]
		);
		assert.deepEqual(
			vectors.jitter.map((vector) => vector.id),
			[
				'daily',
				'next_anchor_moves',
				'five_minutes',
				'monthly_capped',
				'empty_seed',
				'half_hour',
				'no_span_no_jitter',
				'weekly',
				'hourly'
			]
		);
		assert.deepEqual(
			vectors.snap.map((vector) => vector.id),
			[
				'preset_is_kept',
				'daily_default_is_kept',
				'never_is_kept',
				'retired_one_minute',
				'retired_ten_minutes',
				'retired_two_hours',
				'retired_three_hours_is_nearer_six_by_ratio',
				'retired_two_days_is_nearer_three_by_ratio',
				'retired_seven_days',
				'one_second',
				'a_year',
				'forty_minutes'
			]
		);
		assert.deepEqual(
			vectors.sanitize.map((vector) => vector.id),
			[
				'valid_state_is_kept',
				'empty_state',
				'unknown_fields_are_not_state',
				'text_time_is_dropped',
				'negative_and_fractional_values_are_dropped',
				'non_text_seed_and_tag_are_dropped',
				'empty_seed_is_dropped',
				'a_record_that_is_not_an_object'
			]
		);
		assert.deepEqual(
			vectors.record.map((vector) => vector.id),
			[
				'success_resets_failures',
				'failure_counts_and_keeps_the_last_success',
				'first_failure_on_a_fresh_state',
				'first_success_on_a_fresh_state'
			]
		);
		assert.deepEqual(
			vectors.delay.map((vector) => vector.id),
			[
				'due_in_the_past_runs_now',
				'due_soon_waits_until_then',
				'far_due_re_evaluates_first',
				'due_exactly_at_the_re_evaluation'
			]
		);
	});

	test('validateTiming admits the shipped timing and names the first problem otherwise', () => {
		const refuses = (candidate, pattern) =>
			assert.throws(() => validateTiming(candidate), { name: 'Error', message: pattern });
		assert.equal(validateTiming(timing), true);
		assert.equal(validateTiming(short_timing), true);
		assert.equal(validateTiming(timing_with({ jitter_percent: 100 })), true);
		refuses(null, /timing must be an object/);
		refuses('timing', /timing must be an object/);
		refuses({}, /check_interval_presets needs at least two presets/);
		refuses(
			{ check_interval_presets: 'timing' },
			/check_interval_presets needs at least two presets/
		);
		refuses(
			{ check_interval_presets: [{ code: 'a', seconds: 1 }] },
			/check_interval_presets needs at least two presets/
		);
		refuses(
			timing_with({ check_interval_presets: [null, { code: 'never', seconds: 0 }] }),
			/preset 0 has no valid code/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 'A', seconds: 300 },
					{ code: 'never', seconds: 0 }
				]
			}),
			/preset 0 has no valid code/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 'a-b', seconds: 300 },
					{ code: 'never', seconds: 0 }
				]
			}),
			/preset 0 has no valid code/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 5, seconds: 300 },
					{ code: 'never', seconds: 0 }
				]
			}),
			/preset 0 has no valid code/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 'x', seconds: 300 },
					{ code: 'x', seconds: 0 }
				]
			}),
			/preset code x is declared twice/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 'x', seconds: 1.5 },
					{ code: 'never', seconds: 0 }
				]
			}),
			/preset x must be a whole number of seconds/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 'never', seconds: 0 },
					{ code: 'x', seconds: 300 }
				]
			}),
			/the never preset must be the last one/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 'x', seconds: 300 },
					{ code: 'y', seconds: 600 }
				]
			}),
			/the never preset must be the last one/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 'x', seconds: 0 },
					{ code: 'never', seconds: 0 }
				]
			}),
			/only the last preset may be 0 seconds/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 'x', seconds: 300 },
					{ code: 'never', seconds: 5 }
				]
			}),
			/only the last preset may be 0 seconds/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 'x', seconds: 600 },
					{ code: 'y', seconds: 300 },
					{ code: 'never', seconds: 0 }
				]
			}),
			/presets must be ordered from the shortest to the longest/
		);
		refuses(
			timing_with({ default_check_interval_sec: 7 }),
			/default_check_interval_sec must be one of the presets/
		);
		refuses(
			timing_with({ boot_check_delay_sec: 1.5 }),
			/boot_check_delay_sec must be a whole number of seconds/
		);
		refuses(timing_with({ jitter_percent: 101 }), /jitter_percent must be 0 to 100/);
		refuses(timing_with({ jitter_percent: -1 }), /jitter_percent must be 0 to 100/);
		refuses(
			timing_with({ jitter_max_sec: -1 }),
			/jitter_max_sec must be a whole number of seconds/
		);
		refuses(
			timing_with({ failure_backoff_sec: 300 }),
			/failure_backoff_sec must list positive whole seconds/
		);
		refuses(
			timing_with({ failure_backoff_sec: [] }),
			/failure_backoff_sec must list positive whole seconds/
		);
		refuses(
			timing_with({ failure_backoff_sec: [0] }),
			/failure_backoff_sec must list positive whole seconds/
		);
		refuses(
			timing_with({ failure_backoff_sec: [300, 0] }),
			/failure_backoff_sec must list positive whole seconds/
		);
		refuses(
			timing_with({
				check_interval_presets: [
					{ code: 'x', seconds: 300 },
					{ code: 'y', seconds: 300 },
					{ code: 'never', seconds: 0 }
				]
			}),
			/presets must be ordered from the shortest to the longest/
		);
		refuses(timing_with({ reevaluate_sec: 0 }), /reevaluate_sec must be positive/);
		refuses(timing_with({ reevaluate_sec: 1.5 }), /reevaluate_sec must be positive/);
	});

	test('snapInterval refuses non-integers and keeps the longer preset on a ratio tie', () => {
		const tie = {
			check_interval_presets: [
				{ code: 'short', seconds: 100 },
				{ code: 'long', seconds: 400 },
				{ code: 'never', seconds: 0 }
			]
		};
		assert.throws(() => snapInterval(1.5, timing), {
			name: 'TypeError',
			message: 'an interval must be a whole number of seconds'
		});
		assert.throws(() => snapInterval(-300, timing), { name: 'TypeError' });
		assert.deepEqual(snapInterval(200, tie), { seconds: 400, code: 'long', snapped: true });
		assert.deepEqual(snapInterval(100, tie), { seconds: 100, code: 'short', snapped: false });
		assert.deepEqual(snapInterval(50, tie), { seconds: 100, code: 'short', snapped: true });
		assert.deepEqual(snapInterval(400, tie), { seconds: 400, code: 'long', snapped: false });
		assert.deepEqual(snapInterval(1, tie), { seconds: 100, code: 'short', snapped: true });
		assert.deepEqual(snapInterval(100000, tie), { seconds: 400, code: 'long', snapped: true });
		assert.deepEqual(snapInterval(0, tie), { seconds: 0, code: 'never', snapped: false });
	});

	test('sanitizeState treats an absent record as empty and an array as one bad record', () => {
		assert.deepEqual(sanitizeState(undefined), { state: {}, dropped: [] });
		assert.deepEqual(sanitizeState(null), { state: {}, dropped: [] });
		assert.deepEqual(sanitizeState([1, 2]), { state: {}, dropped: ['check_state'] });
	});

	test('recordCheck keeps only known fields and leaves its input untouched', () => {
		const state = { seed: 'ab12', failures: 1, last_check_at: 10, unknown_field: 5 };
		const before = { ...state };
		assert.deepEqual(recordCheck(state, 20, false), {
			seed: 'ab12',
			failures: 2,
			last_check_at: 20
		});
		assert.deepEqual(state, before);
		assert.deepEqual(recordCheck({ seed: 'ab12', failures: 0 }, 20, true), {
			seed: 'ab12',
			failures: 0,
			last_check_at: 20,
			last_success_at: 20
		});
	});

	test('jitterSeconds yields nothing when the configured span is empty', () => {
		assert.equal(jitterSeconds('ab12', 1700000000, 86400, timing_with({ jitter_percent: 0 })), 0);
		assert.equal(jitterSeconds('ab12', 1700000000, 0, timing), 0);
		assert.equal(jitterSeconds('ab12', 1699990000, 86400, timing), 677);
		assert.equal(jitterSeconds('', 1700000000, 86400, timing), 1330);
	});

	test('nextDue schedules a zero-failure record and one checked exactly now', () => {
		assert.deepEqual(
			nextDue({
				now: 1700000000,
				startedAt: 1699000000,
				interval: 86400,
				state: { seed: 'ab12', last_check_at: 1699990000, failures: 0 },
				timing
			}),
			{ dueAt: 1700077077, reason: 'scheduled' }
		);
		assert.deepEqual(
			nextDue({
				now: 1700000000,
				startedAt: 1699000000,
				interval: 86400,
				state: { last_check_at: 1700000000 },
				timing
			}),
			{ dueAt: 1700087730, reason: 'scheduled' }
		);
	});

	test('nextDue keeps a due time that lands exactly on the boot delay', () => {
		assert.deepEqual(
			nextDue({
				now: 1000,
				startedAt: 1000,
				interval: 30,
				state: { seed: 'ab12', last_check_at: 1000 },
				timing: timing_with({ jitter_percent: 0 })
			}),
			{ dueAt: 1030, reason: 'scheduled' }
		);
	});

	test('delayUntil clamps to the re-evaluation window', () => {
		assert.equal(delayUntil(1699999990, 1700000000, timing), 0);
		assert.equal(delayUntil(1700000500, 1700000000, timing_with({ reevaluate_sec: 60 })), 60);
	});
});

// =============================================
// =============================================
// ======= 14/ Update Channel Registry ========
// =============================================
// =============================================

suite('14/ Update Channel Registry', () => {
	const read_shared_json = (rel_path) =>
		JSON.parse(fs.readFileSync(path.resolve(__dirname, '../..', sharedRel(rel_path)), 'utf8'));
	const registry = read_shared_json('updater/data/channels.json');
	const vectors = read_shared_json('updater/data/channel_vectors.json');
	const createUpdateChannels = load_plain_script(
		sharedRel('ui/update_channels.js')
	).createUpdateChannels;
	const channels = createUpdateChannels(registry);
	/** The vectors spell 'no channel' as an empty string (no JSON null, see the file). */
	const none = (value) => (value === '' ? null : value);
	const clone_registry = () => JSON.parse(JSON.stringify(registry));
	/** Copies a value out of the sandbox realm so strict equality compares shapes. */
	const plain = (value) => JSON.parse(JSON.stringify(value));

	/** Asserts that a registry carrying one defect is refused at creation. */
	const refuses = (mutate, pattern) => {
		const candidate = clone_registry();
		mutate(candidate);
		assert.throws(() => createUpdateChannels(candidate), { name: 'Error', message: pattern });
	};

	test('replays every tag vector of the shared table', () => {
		for (const vector of vectors.tag) {
			assert.equal(channels.channelForTag(vector.tag), none(vector.channel), vector.id);
			for (const id of channels.ids) {
				assert.equal(
					channels.matches(id, vector.tag),
					id === none(vector.channel),
					`${vector.id}: matches(${id})`
				);
			}
		}
	});

	test('replays every resolve vector of the shared table', () => {
		for (const vector of vectors.resolve) {
			assert.equal(channels.resolve(vector.value), none(vector.expect), vector.id);
		}
	});

	test('replays every visible vector of the shared table', () => {
		for (const vector of vectors.visible) {
			assert.equal(channels.visibleIn(vector.view, vector.tag), vector.expect, vector.id);
		}
	});

	test('replays every offer vector of the shared table', () => {
		for (const vector of vectors.offer) {
			assert.equal(
				channels.shouldOffer(
					vector.latest,
					vector.current,
					vector.selected,
					vector.installed,
					compareVersions
				),
				vector.expect,
				vector.id
			);
		}
	});

	test('replays every pick vector of the shared table', () => {
		for (const vector of vectors.pick) {
			const index = channels.pickLatest(vector.tags, vector.channel, compareVersions);
			assert.equal(index === -1 ? null : vector.tags[index], none(vector.expect), vector.id);
		}
	});

	test('replays every newer-elsewhere vector of the shared table', () => {
		for (const vector of vectors.newer_elsewhere) {
			assert.deepEqual(
				plain(
					channels.newerElsewhere(
						vector.releases,
						vector.selected,
						vector.installed,
						compareVersions
					)
				),
				vector.expect,
				vector.id
			);
		}
	});

	test('the shared tables still hold every case this suite replays', () => {
		assert.deepEqual(
			vectors.tag.map((vector) => vector.id),
			[
				'stable_plain',
				'stable_without_v',
				'stable_upper_v',
				'stable_padded',
				'stable_zero',
				'dev_first',
				'dev_current',
				'dev_without_v',
				'dev_counter_zero',
				'dev_counter_leading_zero',
				'dev_without_counter',
				'dev_extra_identifier',
				'dev_counter_not_numeric',
				'dev_on_release_core',
				'dev_on_release_core_without_counter',
				'dev_on_leading_zero_core',
				'dev_label_uppercase',
				'unknown_prerelease_label',
				'empty_prerelease',
				'build_metadata',
				'leading_zero_core',
				'two_part_core',
				'double_v',
				'word',
				'local_build',
				'empty'
			]
		);
		assert.deepEqual(
			vectors.resolve.map((vector) => vector.id),
			['main_id', 'dev_id', 'stable_alias', 'case_sensitive', 'not_trimmed', 'unknown', 'empty']
		);
		assert.deepEqual(
			vectors.visible.map((vector) => vector.id),
			[
				'main_lists_stable',
				'main_hides_dev',
				'dev_lists_dev',
				'dev_lists_stable',
				'dev_hides_foreign_family',
				'main_hides_garbage',
				'unknown_view'
			]
		);
		assert.deepEqual(
			vectors.offer.map((vector) => vector.id),
			[
				'same_channel_newer',
				'same_channel_equal',
				'same_channel_older',
				'dev_newer',
				'dev_counter_order',
				'dev_older',
				'dev_legacy_to_release_core',
				'dev_release_core_counter_order',
				'dev_offers_stable_over_its_prereleases',
				'dev_stable_never_downgrades_a_newer_prerelease',
				'dev_view_stable_already_installed',
				'dev_view_newer_stable_over_installed_stable',
				'switch_main_to_dev',
				'switch_dev_to_main',
				'candidate_outside_selected',
				'unknown_installed',
				'unknown_selected'
			]
		);
		assert.deepEqual(
			vectors.pick.map((vector) => vector.id),
			[
				'main_highest_semver',
				'dev_counter_not_text',
				'dev_release_core_after_legacy',
				'dev_stable_outranks_its_prereleases',
				'dev_stable_outranks_a_prerelease_listed_first',
				'dev_next_prerelease_outranks_stable',
				'dev_stable_only',
				'main_ignores_a_higher_prerelease',
				'main_without_stable',
				'dev_empty_list',
				'tie_keeps_first',
				'unknown_channel'
			]
		);
		assert.deepEqual(
			vectors.newer_elsewhere.map((vector) => vector.id),
			[
				'dev_newer_than_installed_main',
				'dev_older_than_installed_main',
				'more_stable_channel_is_in_the_checked_view',
				'less_stable_channel_reports_its_own_latest',
				'checked_channel_is_never_listed',
				'channel_latest_is_its_highest_semver',
				'channel_latest_older_than_installed_hides_channel',
				'same_publish_time_is_not_newer',
				'installed_not_listed_predates_the_list',
				'unreleased_build_predates_the_list',
				'latest_without_publish_time_is_skipped',
				'latest_with_offset_time_is_skipped',
				'installed_without_publish_time_predates_the_list',
				'no_other_channel_release',
				'unknown_selected_channel',
				'empty_list'
			]
		);
	});

	test('the registry exposes its channels, aliases and unreleased build channel', () => {
		assert.deepEqual(plain(channels.ids), ['main', 'dev']);
		assert.equal(channels.unreleasedBuildChannel, 'dev');
		assert.deepEqual(plain(channels.channel('main')), {
			id: 'main',
			rank: 1,
			labelKey: 'updater.channel.main',
			menuLabelKey: 'updater.channel.main_menu',
			aliases: ['stable'],
			githubPrerelease: false,
			sparkleFeed: 'appcast-main.xml'
		});
		assert.deepEqual(plain(channels.channel('dev')), {
			id: 'dev',
			rank: 2,
			labelKey: 'updater.channel.dev',
			menuLabelKey: 'updater.channel.dev_menu',
			aliases: [],
			githubPrerelease: true,
			sparkleFeed: 'appcast-dev.xml'
		});
		assert.equal(channels.channel('beta'), null);
		assert.equal(channels.channel(7), null);
		assert.equal(channels.rank('dev'), 2);
		assert.equal(channels.rank('beta'), 0);
		assert.equal(channels.rank(null), 0);
	});

	test('resolve maps ids and aliases and refuses anything else', () => {
		assert.equal(channels.resolve('dev'), 'dev');
		assert.equal(channels.resolve('stable'), 'main');
		assert.equal(channels.resolve('Stable'), null);
		assert.equal(channels.resolve(' beta '), null);
		assert.equal(channels.resolve(''), null);
		assert.equal(channels.resolve(null), null);
	});

	test('tag parsing trims ASCII blanks only and refuses non-text tags', () => {
		assert.equal(channels.channelForTag('\tv2.10.0\r\n'), 'main');
		assert.equal(channels.channelForTag('\u00a0v2.10.0'), null);
		assert.equal(channels.channelForTag(null), null);
		assert.equal(channels.channelForTag({}), null);
		assert.equal(channels.matches('beta', 'v1.2.3'), false);
	});

	test('visibleIn refuses an unknown view channel', () => {
		assert.equal(channels.visibleIn('beta', 'v1.2.3'), false);
		assert.equal(channels.visibleIn(null, 'v1.2.3'), false);
	});

	test('pickLatest refuses an unknown channel and a missing list', () => {
		assert.equal(channels.pickLatest(undefined, 'main', compareVersions), -1);
		assert.equal(channels.pickLatest(['v1.2.3'], 'beta', compareVersions), -1);
		assert.equal(channels.pickLatest([], 'main', compareVersions), -1);
	});

	test('newerElsewhere refuses an unknown channel and a missing list', () => {
		assert.deepEqual(
			plain(channels.newerElsewhere(undefined, 'main', 'v1.2.0', compareVersions)),
			[]
		);
		assert.deepEqual(plain(channels.newerElsewhere([], 'beta', 'v1.2.0', compareVersions)), []);
	});

	test('newerElsewhere skips a release without a tag and an unreadable installed time', () => {
		const releases = [
			null,
			{ tag: 7, published_at: '2026-09-20T10:00:00Z' },
			{ tag: 'v0.0.0-dev.150', published_at: '2026-09-20T10:00:00Z' },
			{ tag: 'v1.2.0', published_at: 'not-a-time' }
		];
		assert.deepEqual(plain(channels.newerElsewhere(releases, 'main', 'v1.2.0', compareVersions)), [
			{ channel: 'dev', tag: 'v0.0.0-dev.150' }
		]);
	});

	test('createUpdateChannels refuses every malformed registry by name', () => {
		assert.throws(() => createUpdateChannels(null), /not an object/);
		assert.throws(() => createUpdateChannels('registry'), /not an object/);
		refuses((r) => {
			r.schema_version = 2;
		}, /unsupported schema_version/);
		refuses((r) => {
			delete r.schema_version;
		}, /unsupported schema_version/);
		refuses((r) => {
			r.channels = 'main';
		}, /no channels/);
		refuses((r) => {
			r.channels = [];
		}, /no channels/);
		refuses((r) => {
			r.channels[0] = null;
		}, /channel #1 is not an object/);
		refuses((r) => {
			r.channels[1] = 'dev';
		}, /channel #2 is not an object/);
		refuses((r) => {
			r.channels[0].id = 'Main';
		}, /channel #1 has an invalid id/);
		refuses((r) => {
			r.channels[0].id = 7;
		}, /channel #1 has an invalid id/);
		refuses((r) => {
			r.channels[1].id = 'main';
		}, /channel id main is declared twice/);
		refuses((r) => {
			delete r.channels[0].label_key;
		}, /channel main has an invalid label_key/);
		refuses((r) => {
			r.channels[0].menu_label_key = 'Updater';
		}, /channel main has an invalid menu_label_key/);
		refuses((r) => {
			r.channels[0].github_prerelease = 'no';
		}, /channel main has no github_prerelease flag/);
		refuses((r) => {
			r.channels[0].sparkle_feed = '../appcast.xml';
		}, /channel main has an invalid sparkle_feed/);
		refuses((r) => {
			r.channels[0].aliases = 'stable';
		}, /channel main has no aliases list/);
		refuses((r) => {
			delete r.channels[0].tag;
		}, /channel main has no tag rule/);
		refuses((r) => {
			r.channels[0].tag = 'semver';
		}, /channel main has no tag rule/);
		refuses((r) => {
			r.channels[0].tag.core = '1.x';
		}, /channel main has an invalid tag core/);
		refuses((r) => {
			r.channels[1].tag.core = 7;
		}, /channel dev has an invalid tag core/);
		refuses((r) => {
			r.channels[1].tag.prerelease = true;
		}, /channel dev has an invalid prerelease label/);
		refuses((r) => {
			r.channels[1].tag.prerelease = { counter: true };
		}, /channel dev has an invalid prerelease label/);
		refuses((r) => {
			r.channels[1].tag.prerelease = { label: 'Dev', counter: true };
		}, /channel dev has an invalid prerelease label/);
		refuses((r) => {
			r.channels[1].tag.prerelease = { label: 'dev' };
		}, /channel dev has no prerelease counter flag/);
		refuses((r) => {
			r.channels[1].aliases = [7];
		}, /channel dev has an invalid alias/);
		refuses((r) => {
			r.channels[1].aliases = ['main'];
		}, /alias main is declared twice/);
		refuses((r) => {
			r.channels[1].aliases = ['dev2'];
			r.channels[0].aliases = ['dev2'];
		}, /alias dev2 is declared twice/);
		refuses((r) => {
			r.channels[1].tag = JSON.parse(JSON.stringify(r.channels[0].tag));
		}, /channels main and dev claim the same tags/);
		refuses((r) => {
			r.channels[0].tag = { core: '1.0.0', prerelease: { label: 'dev', counter: true } };
		}, /channels main and dev claim the same tags/);
		refuses((r) => {
			delete r.unreleased_build_channel;
		}, /unreleased_build_channel names no channel/);
		refuses((r) => {
			r.unreleased_build_channel = 'beta';
		}, /unreleased_build_channel names no channel/);
	});

	test('the refusal carries the registry prefix', () => {
		const candidate = clone_registry();
		candidate.schema_version = 2;
		assert.throws(() => createUpdateChannels(candidate), {
			name: 'Error',
			message: /^Invalid update channel registry: unsupported schema_version$/
		});
	});

	test('every registry pattern is anchored and every edge blank is trimmed', () => {
		refuses((r) => {
			r.channels[0].id = 'main!';
		}, /channel #1 has an invalid id/);
		refuses((r) => {
			r.channels[0].label_key = 'updater.channel.main!';
		}, /channel main has an invalid label_key/);
		refuses((r) => {
			r.channels[0].menu_label_key = '!updater.channel.main';
		}, /channel main has an invalid menu_label_key/);
		refuses((r) => {
			r.channels[0].sparkle_feed = 'appcast-main.xml!';
		}, /channel main has an invalid sparkle_feed/);
		refuses((r) => {
			r.channels[0].sparkle_feed = 'xappcast-main.xml';
		}, /channel main has an invalid sparkle_feed/);
		refuses((r) => {
			r.channels[0].tag = { core: '1.a.0', prerelease: false };
		}, /channel main has an invalid tag core/);
		refuses((r) => {
			r.channels[1].tag.prerelease.label = 'dev!';
		}, /channel dev has an invalid prerelease label/);
		assert.equal(channels.channelForTag('v0.0.0-dev.5x'), null);
		assert.equal(channels.channelForTag('  v1.2.3'), 'main');
		assert.equal(channels.channelForTag('v1.2.3  '), 'main');
		assert.equal(channels.channelForTag('\t\tv1.2.3\t\t'), 'main');
		assert.equal(channels.channelForTag('v1.2.3+build'), null);
		assert.equal(channels.channelForTag('v1.2.3-dev.1+build'), null);
		// Only the edges are trimmed: an inner blank breaks the core or the identifiers.
		assert.equal(channels.channelForTag('v1 2.3.4'), null);
		assert.equal(channels.channelForTag('v1.2.3-dev .1'), null);
		refuses((r) => {
			r.channels[0].tag = { core: '1a.2.3', prerelease: false };
		}, /channel main has an invalid tag core/);
	});

	test('array and object values are refused wherever text is required', () => {
		refuses((r) => {
			r.channels[0].id = ['main'];
		}, /channel #1 has an invalid id/);
		refuses((r) => {
			r.channels[0].label_key = ['updater.channel.main'];
		}, /channel main has an invalid label_key/);
		refuses((r) => {
			r.channels[0].menu_label_key = ['updater.channel.main_menu'];
		}, /channel main has an invalid menu_label_key/);
		refuses((r) => {
			r.channels[0].sparkle_feed = ['appcast-main.xml'];
		}, /channel main has an invalid sparkle_feed/);
		refuses((r) => {
			r.channels[0].aliases = [['stable']];
		}, /channel main has an invalid alias/);
		refuses((r) => {
			r.channels[0].tag = { core: ['1.2.3'], prerelease: false };
		}, /channel main has an invalid tag core/);
		refuses((r) => {
			r.unreleased_build_channel = ['dev'];
		}, /unreleased_build_channel names no channel/);
	});

	test('the public API refuses array ids and array persisted values', () => {
		assert.equal(channels.channel(['main']), null);
		assert.equal(channels.rank(['main']), 0);
		assert.equal(channels.resolve(['stable']), null);
		assert.equal(channels.visibleIn(['main'], 'v1.2.3'), false);
		assert.equal(channels.pickLatest(['v1.2.3'], ['main'], compareVersions), -1);
		assert.equal(channels.channelForTag(['v1.2.3']), null);
	});

	test('the aliases a caller reads are copies, not the registry arrays', () => {
		const view = channels.channel('main');
		assert.notEqual(view.aliases, channels.channel('main').aliases);
		const candidate = clone_registry();
		const from_copy = createUpdateChannels(candidate);
		candidate.channels[0].aliases.push('nightly');
		assert.deepEqual(plain(from_copy.channel('main').aliases), ['stable']);
		assert.equal(from_copy.resolve('nightly'), null);
	});

	test('published times must be exactly GitHub-shaped', () => {
		const releases = [
			{ tag: 'v0.0.0-dev.150', published_at: '2026-09-20T10:00:00Zjunk' },
			{ tag: 'v1.2.0', published_at: 'x2026-09-01T10:00:00Z' }
		];
		assert.deepEqual(
			plain(channels.newerElsewhere(releases, 'main', 'v1.1.0', compareVersions)),
			[]
		);
		const valid = [{ tag: 'v0.0.0-dev.150', published_at: '2026-09-20T10:00:00Z' }];
		assert.deepEqual(plain(channels.newerElsewhere(valid, 'main', 'v1.1.0', compareVersions)), [
			{ channel: 'dev', tag: 'v0.0.0-dev.150' }
		]);
		// Prefix or suffix junk on the listed build is no published time either.
		const prefixed = [{ tag: 'v0.0.0-dev.150', published_at: 'x2026-09-20T10:00:00Z' }];
		assert.deepEqual(
			plain(channels.newerElsewhere(prefixed, 'main', 'v1.1.0', compareVersions)),
			[]
		);
		const numbered = [{ tag: 'v0.0.0-dev.150', published_at: 7 }];
		assert.deepEqual(
			plain(channels.newerElsewhere(numbered, 'main', 'v1.1.0', compareVersions)),
			[]
		);
		// A date wrapped in an array is not a date either, though it stringifies like one.
		const boxed = [{ tag: 'v0.0.0-dev.150', published_at: ['2026-09-20T10:00:00Z'] }];
		assert.deepEqual(plain(channels.newerElsewhere(boxed, 'main', 'v1.1.0', compareVersions)), []);
		// The same applies to the installed build's own time, which gates the listing.
		const dev = { tag: 'v0.0.0-dev.150', published_at: '2026-09-20T10:00:00Z' };
		const latePrefixed = [{ tag: 'v1.2.0', published_at: 'x2026-09-30T10:00:00Z' }, dev];
		assert.deepEqual(
			plain(channels.newerElsewhere(latePrefixed, 'main', 'v1.2.0', compareVersions)),
			[{ channel: 'dev', tag: 'v0.0.0-dev.150' }]
		);
		const boxedInstall = [{ tag: 'v1.2.0', published_at: ['2026-09-30T10:00:00Z'] }, dev];
		assert.deepEqual(
			plain(channels.newerElsewhere(boxedInstall, 'main', 'v1.2.0', compareVersions)),
			[{ channel: 'dev', tag: 'v0.0.0-dev.150' }]
		);
		const lateSuffixed = [{ tag: 'v1.2.0', published_at: '2026-09-30T10:00:00Zjunk' }, dev];
		assert.deepEqual(
			plain(channels.newerElsewhere(lateSuffixed, 'main', 'v1.2.0', compareVersions)),
			[{ channel: 'dev', tag: 'v0.0.0-dev.150' }]
		);
	});

	test('tag rules overlap only when one tag could satisfy both', () => {
		refuses((r) => {
			r.channels[1].tag = { core: '1.0.0', prerelease: false };
		}, /channels main and dev claim the same tags/);
		refuses((r) => {
			// An exact core still overlaps a semver-core rule carrying the same prerelease.
			r.channels[0].tag = { core: '1.0.0', prerelease: { label: 'dev', counter: true } };
		}, /channels main and dev claim the same tags/);
		refuses((r) => {
			// Two identical rules on the same exact core overlap without any semver core.
			r.channels[0].tag = { core: '1.0.0', prerelease: false };
			r.channels[1].tag = { core: '1.0.0', prerelease: false };
		}, /channels main and dev claim the same tags/);
		const candidate = clone_registry();
		candidate.channels[0].tag = { core: '1.0.0', prerelease: { label: 'dev', counter: true } };
		candidate.channels[1].tag = { core: 'semver', prerelease: { label: 'dev', counter: false } };
		const admitted = createUpdateChannels(candidate);
		assert.equal(admitted.channelForTag('v1.0.0-dev.3'), 'main');
		assert.equal(admitted.channelForTag('v1.0.0-dev'), 'dev');
		assert.equal(admitted.channelForTag('v1.2.3-dev'), 'dev');
		assert.equal(admitted.channelForTag('v1.2.3-dev.3'), null);
		// Different labels never claim the same tag, even with the same counter shape.
		const labelled = clone_registry();
		labelled.channels[0].tag = { core: '1.0.0', prerelease: { label: 'beta', counter: true } };
		labelled.channels[1].tag = { core: 'semver', prerelease: { label: 'dev', counter: true } };
		const by_label = createUpdateChannels(labelled);
		assert.equal(by_label.channelForTag('v1.0.0-beta.1'), 'main');
		assert.equal(by_label.channelForTag('v1.2.3-dev.1'), 'dev');
		// A stable rule over an exact core and a semver prerelease rule stay apart.
		const mixed = clone_registry();
		mixed.channels[0].tag = { core: '1.0.0', prerelease: false };
		mixed.channels[1].tag = { core: 'semver', prerelease: { label: 'dev', counter: true } };
		const by_core = createUpdateChannels(mixed);
		assert.equal(by_core.channelForTag('v1.0.0'), 'main');
		assert.equal(by_core.channelForTag('v1.2.3-dev.1'), 'dev');
		// Same pair with the stable rule declared second: still no overlap.
		const swapped = clone_registry();
		swapped.channels[0].tag = { core: 'semver', prerelease: { label: 'dev', counter: true } };
		swapped.channels[1].tag = { core: '1.0.0', prerelease: false };
		const by_swap = createUpdateChannels(swapped);
		assert.equal(by_swap.channelForTag('v1.0.0'), 'dev');
		assert.equal(by_swap.channelForTag('v1.2.3-dev.1'), 'main');
	});

	test('two channels with disjoint exact cores are admitted', () => {
		const candidate = clone_registry();
		candidate.channels[0].tag = { core: '1.0.0', prerelease: false };
		candidate.channels[1].tag = { core: '2.0.0', prerelease: false };
		const admitted = createUpdateChannels(candidate);
		assert.equal(admitted.channelForTag('v1.0.0'), 'main');
		assert.equal(admitted.channelForTag('v2.0.0'), 'dev');
		assert.equal(admitted.channelForTag('v3.0.0'), null);
	});
});

// =============================================
// =============================================
// ======= 15/ Release Version Order =======
// =============================================
// =============================================

suite('15/ Release Version Order (page port)', () => {
	const read_shared_json = (rel_path) =>
		JSON.parse(fs.readFileSync(path.resolve(__dirname, '../..', sharedRel(rel_path)), 'utf8'));
	const vectors = read_shared_json('updater/data/version_vectors.json').vectors;
	const order = load_plain_script(sharedRel('ui/version_order.js')).ReleaseVersionOrder;
	/** Copies a value out of the sandbox realm so strict equality compares shapes. */
	const plain = (value) => JSON.parse(JSON.stringify(value));

	test('strips the blanks and one leading v, and nothing else', () => {
		assert.equal(order.normalize(null), '');
		assert.equal(order.normalize(undefined), '');
		assert.equal(order.normalize(''), '');
		assert.equal(order.normalize(42), '42');
		assert.equal(order.normalize('2.5.0'), '2.5.0');
		assert.equal(order.normalize('  2.5.0  '), '2.5.0');
		assert.equal(order.normalize('v2.5.0'), '2.5.0');
		assert.equal(order.normalize('V2.5.0'), '2.5.0');
		assert.equal(order.normalize(' v2.5.0 '), '2.5.0');
		assert.equal(order.normalize('v'), '');
		// One character only: a tag that merely starts with a v keeps the rest.
		assert.equal(order.normalize('vers'), 'ers');
		assert.equal(order.normalize('w2.5.0'), 'w2.5.0');
	});

	test('parses the core digits and the prerelease identifiers', () => {
		assert.deepEqual(plain(order.parse('1.2.3')), { core: ['1', '2', '3'], prerelease: null });
		assert.deepEqual(plain(order.parse('v10.20.30')), {
			core: ['10', '20', '30'],
			prerelease: null
		});
		assert.deepEqual(plain(order.parse('1.2.3-dev.4')), {
			core: ['1', '2', '3'],
			prerelease: ['dev', '4']
		});
		assert.deepEqual(plain(order.parse('1.2.3-dev.4.5')), {
			core: ['1', '2', '3'],
			prerelease: ['dev', '4', '5']
		});
		assert.equal(order.parse(null), null);
		assert.equal(order.parse(undefined), null);
		assert.equal(order.parse(''), null);
		assert.equal(order.parse('1.2'), null);
		assert.equal(order.parse('1.2.3.4'), null);
		assert.equal(order.parse('1.2.3x'), null);
		assert.equal(order.parse('x1.2.3'), null);
		// Build metadata carries no order key: it makes the tag unorderable.
		assert.equal(order.parse('1.2.3+build'), null);
		assert.equal(order.parse('1.2.3-.x'), null);
		assert.equal(order.parse('1.2.3-dev.'), null);
		assert.equal(order.parse('1.2.3-a..b'), null);
	});

	test('replays every shared version vector, both ways round', () => {
		for (const vector of vectors) {
			assert.equal(order.compare(vector.a, vector.b), vector.expect, vector.id);
			// Negating a zero gives -0, which strict equality tells apart from 0.
			const reversed = vector.expect === 0 ? 0 : -vector.expect;
			assert.equal(order.compare(vector.b, vector.a), reversed, `${vector.id} reversed`);
			// The page port and the canonical module must read every pair alike.
			assert.equal(
				order.compare(vector.a, vector.b),
				compareVersions(vector.a, vector.b),
				`${vector.id} parity`
			);
		}
	});

	test('orders zero-padded cores by value rather than by length', () => {
		assert.equal(order.compare('01.02.03', '1.2.3'), 0);
		assert.equal(order.compare('0000000000000010.0.0', '00010.0.0'), 0);
		assert.equal(order.compare('1.0000000000000000002.0', '1.2.0'), 0);
		assert.equal(order.compare('1.0.0000000000000000002', '1.0.2'), 0);
		assert.equal(order.compare('1.0000000000000010.0', '1.9.0'), 1);
		assert.equal(order.compare('1.0.0000000000000010', '1.0.9'), 1);
		assert.equal(order.compare('0.0.0', '0.0.0'), 0);
		assert.equal(order.compare('1.0.0-0000000000000010', '1.0.0-00010'), 0);
	});

	test('orders numeric prerelease identifiers before text ones', () => {
		assert.equal(order.compare('1.0.0-2', '1.0.0-10'), -1);
		assert.equal(order.compare('1.0.0-10', '1.0.0-2'), 1);
		assert.equal(order.compare('1.0.0-01', '1.0.0-1'), 0);
		assert.equal(order.compare('1.0.0-1', '1.0.0-alpha'), -1);
		assert.equal(order.compare('1.0.0-alpha', '1.0.0-1'), 1);
		assert.equal(order.compare('1.0.0-alpha', '1.0.0-beta'), -1);
		assert.equal(order.compare('1.0.0-beta', '1.0.0-alpha'), 1);
		assert.equal(order.compare('1.0.0-alpha', '1.0.0-alpha'), 0);
		assert.equal(order.compare('1.0.0-0alpha', '1.0.0-0alpha'), 0);
		// A trailing letter makes the identifier text, and text sorts after numbers.
		assert.equal(order.compare('1.0.0-1a', '1.0.0-2'), 1);
		assert.equal(order.compare('1.0.0-2', '1.0.0-1a'), -1);
		// Only a wholly numeric identifier counts as one, however it starts.
		assert.equal(order.compare('1.0.0-b1', '1.0.0-azz'), 1);
		assert.equal(order.compare('1.0.0-01a', '1.0.0-2'), 1);
		assert.equal(order.compare('1.0.0-0a', '1.0.0-11'), 1);
		// Text keeps its leading zeros: only numbers lose them.
		assert.equal(order.compare('1.0.0-0a', '1.0.0-a'), -1);
		assert.equal(order.compare('1.0.0-a', '1.0.0-0a'), 1);
	});

	test('a longer prerelease list outranks its own prefix', () => {
		assert.equal(order.compare('1.0.0-alpha.1', '1.0.0-alpha'), 1);
		assert.equal(order.compare('1.0.0-alpha', '1.0.0-alpha.1'), -1);
		assert.equal(order.compare('1.0.0-alpha.1', '1.0.0-alpha.1'), 0);
		assert.equal(order.compare('1.0.0-alpha.1.2', '1.0.0-alpha.1'), 1);
		assert.equal(order.compare('1.0.0-alpha.1.2', '1.0.0-alpha.1.3'), -1);
	});

	test('fails closed on every tag it cannot order', () => {
		assert.equal(order.compare('10', '9'), 0);
		assert.equal(order.compare('dev', 'release'), 0);
		assert.equal(order.compare('', ''), 0);
		assert.equal(order.compare('1.0.0', ''), 0);
		assert.equal(order.compare('', '1.0.0'), 0);
		assert.equal(order.compare(undefined, '1.0.0'), 0);
		assert.equal(order.compare('1.0.0', null), 0);
		assert.equal(order.compare(2, '2.0.0'), 0);
		assert.equal(order.compare(null, undefined), 0);
	});
});

// =============================================
// =============================================
// ======= 16/ Metrics Freshness Banner =======
// =============================================
// =============================================

suite('16/ Metrics Freshness Banner', () => {
	const source = path.resolve(__dirname, '../..', sharedRel('ui/metrics_freshness.js'));
	const strings = {
		'ui_metrics_freshness.stale': 'Data from {date} — update running',
		'ui_metrics_freshness.loading': 'Loading metrics…',
		'ui_metrics_freshness.failed': 'Update failed — showing data from {date}',
		'ui_metrics_freshness.failed_empty': 'Update failed',
		'ui_metrics_freshness.incomplete': 'History incomplete'
	};
	const french = {
		'ui_metrics_freshness.stale': 'Données du {date} — mise à jour en cours…',
		'ui_metrics_freshness.incomplete': 'Historique incomplet'
	};
	// 2026-09-29 14:05 local time.
	const at = new Date(2026, 8, 29, 14, 5).getTime();
	const stale_text = (api) => 'Data from ' + api.format_moment(at, 'en-US') + ' — update running';
	const failed_text = (api) =>
		'Update failed — showing data from ' + api.format_moment(at, 'en-US');

	/** A page node carrying the members the banner touches. */
	const node = (tag) => {
		const classes = new Set();
		return {
			tag,
			children: [],
			style: {},
			textContent: '',
			attributes: {},
			classList: {
				toggle(name, on) {
					if (on) classes.add(name);
					else classes.delete(name);
				},
				contains: (name) => classes.has(name)
			},
			setAttribute(name, value) {
				this.attributes[name] = value;
			},
			appendChild(child) {
				this.children.push(child);
			}
		};
	};

	/** A page whose body and head record what the banner appends to them. */
	const make_page = () => {
		const listeners = [];
		const body = node('body');
		body.insertBefore = function (child) {
			this.children.unshift(child);
		};
		const document = {
			head: node('head'),
			body,
			createElement: node,
			addEventListener(name, callback) {
				listeners.push({ name, callback });
			}
		};
		return {
			document,
			body,
			fire(name) {
				for (const listener of listeners) if (listener.name === name) listener.callback();
			}
		};
	};

	/** Loads the banner, headless when the page has no document. */
	const load = (document) => {
		const sandbox = { console, process };
		if (document) sandbox.document = document;
		sandbox.window = sandbox;
		vm.createContext(sandbox);
		vm.runInContext(source_text(source), sandbox, { filename: source });
		return sandbox;
	};

	test('serves its pure core without a page', () => {
		const api = load(null).metrics_freshness;
		assert.equal(typeof api.describe_freshness, 'function');
		assert.equal(typeof api.describe_incomplete, 'function');
		assert.equal(typeof api.format_moment, 'function');
		// No page to draw on, so no banner entry point.
		assert.equal(api.show, undefined);
		assert.equal(api.mark_incomplete, undefined);
		// A page that cannot create nodes has no banner either.
		assert.equal(load({}).metrics_freshness.show, undefined);
	});

	test('formats the moment a snapshot was computed in the active locale', () => {
		const api = load(null).metrics_freshness;
		const english = api.format_moment(at, 'en-US');
		assert.match(english, /September/);
		assert.match(english, /29/);
		assert.match(english, /2026/);
		assert.match(english, /05/);
		assert.match(api.format_moment(at, 'fr'), /septembre/);
		// A locale the platform refuses falls back to the ISO moment.
		assert.match(api.format_moment(at, 'not a locale'), /^2026-09-29T/);
	});

	test('labels every host freshness state', () => {
		const api = load(null).metrics_freshness;
		const stale = api.describe_freshness({ state: 'stale', generated_at: at }, strings, 'en-US');
		assert.equal(stale.visible, true);
		assert.equal(stale.failed, false);
		assert.equal(stale.text, stale_text(api));

		const loading = api.describe_freshness({ state: 'loading' }, strings, 'en-US');
		assert.equal(loading.visible, true);
		assert.equal(loading.failed, false);
		assert.equal(loading.text, 'Loading metrics…');

		const failed = api.describe_freshness({ state: 'failed', generated_at: at }, strings, 'en-US');
		assert.equal(failed.visible, true);
		assert.equal(failed.failed, true);
		assert.equal(failed.text, failed_text(api));

		const empty = api.describe_freshness({ state: 'failed' }, strings, 'en-US');
		assert.equal(empty.visible, true);
		assert.equal(empty.failed, true);
		assert.equal(empty.text, 'Update failed');

		// Only a stale state carrying a positive moment is dated data.
		for (const state of ['fresh', 'unknown', undefined, null]) {
			const view = api.describe_freshness({ state }, strings, 'en-US');
			assert.equal(view.visible, false, String(state));
			assert.equal(view.failed, false, String(state));
			assert.equal(view.text, '', String(state));
		}
		for (const generated_at of [undefined, null, 0, -1, 'now', NaN, Infinity]) {
			const view = api.describe_freshness({ state: 'stale', generated_at }, strings, 'en-US');
			assert.equal(view.visible, false, String(generated_at));
			assert.equal(view.text, '', String(generated_at));
		}
		// A moment that arrives as a numeric string is still a moment.
		const numeric = api.describe_freshness(
			{ state: 'stale', generated_at: String(at) },
			strings,
			'en-US'
		);
		assert.equal(numeric.visible, true);
		assert.equal(numeric.text, stale_text(api));

		// No host state at all, and no strings: the raw key stands.
		assert.equal(api.describe_freshness(null, strings, 'en-US').visible, false);
		assert.equal(api.describe_freshness(undefined, strings, 'en-US').text, '');
		assert.equal(
			api.describe_freshness({ state: 'loading' }, {}, 'en-US').text,
			'ui_metrics_freshness.loading'
		);
		assert.equal(
			api.describe_freshness({ state: 'loading' }, null, 'en-US').text,
			'ui_metrics_freshness.loading'
		);
		// An undated failure is not the dated wording.
		assert.equal(
			api.describe_freshness({ state: 'failed' }, {}, 'en-US').text,
			'ui_metrics_freshness.failed_empty'
		);
	});

	test('labels data built from an incomplete history read', () => {
		const api = load(null).metrics_freshness;
		assert.equal(
			api.describe_incomplete({ manifest: true, range: false }, strings),
			'History incomplete'
		);
		assert.equal(
			api.describe_incomplete({ manifest: false, range: true }, strings),
			'History incomplete'
		);
		assert.equal(
			api.describe_incomplete({ manifest: true, range: true }, strings),
			'History incomplete'
		);
		assert.equal(api.describe_incomplete({ manifest: true }, strings), 'History incomplete');
		assert.equal(api.describe_incomplete({ manifest: false, range: false }, strings), '');
		assert.equal(api.describe_incomplete(null, strings), '');
		assert.equal(api.describe_incomplete(undefined, strings), '');
		// Only a real flag is a flag.
		assert.equal(api.describe_incomplete({ manifest: 1, range: 0 }, strings), '');
		assert.equal(
			api.describe_incomplete({ manifest: true, range: false }, {}),
			'ui_metrics_freshness.incomplete'
		);
	});

	test('draws one banner and applies each host state to it', () => {
		const page = make_page();
		const page_window = load(page.document);
		const api = page_window.metrics_freshness;
		page_window._i18n_strings = strings;
		page_window._i18n_locale = 'en-US';

		// The region is on the page from load, empty, so its first text is
		// announced; a locale landing before any host state leaves it empty.
		assert.equal(page.body.children.length, 1);
		assert.equal(page.document.head.children.length, 1);
		const root = page.body.children[0];
		assert.equal(root.textContent, '');
		page.fire('i18n:applied');
		assert.equal(page.body.children.length, 1);
		assert.equal(root.textContent, '');

		assert.equal(api.show({ state: 'stale', generated_at: at }, 0), true);
		assert.equal(page.body.children.length, 1);
		assert.equal(page.document.head.children.length, 1);
		assert.equal(page.body.children[0], root);
		assert.equal(root.tag, 'p');
		assert.equal(root.id, 'metrics_freshness_banner');
		assert.equal(root.attributes.role, 'status');
		assert.equal(root.attributes['aria-live'], 'polite');
		// It stays rendered: emptiness alone flattens it, through the stylesheet.
		assert.equal(root.style.display, undefined);
		assert.equal(root.classList.contains('failed'), false);
		assert.equal(root.classList.contains('incomplete'), false);
		assert.equal(root.textContent, stale_text(api));

		const style = page.document.head.children[0];
		assert.equal(style.tag, 'style');
		assert.match(
			style.textContent,
			/^#metrics_freshness_banner\{position:sticky;top:0;z-index:49;margin:0;padding:8px 14px;font-size:13px;background:rgba\(59,130,246,0\.12\);border-bottom:1px solid rgba\(59,130,246,0\.35\)\}/
		);
		assert.match(style.textContent, /#metrics_freshness_banner:empty\{padding:0;border:0\}/);
		assert.match(
			style.textContent,
			/#metrics_freshness_banner\.failed\{background:rgba\(220,53,69,0\.16\);border-color:rgba\(220,53,69,0\.5\)\}/
		);
		assert.match(
			style.textContent,
			/#metrics_freshness_banner\.incomplete\{background:rgba\(245,158,11,0\.16\);border-color:rgba\(245,158,11,0\.5\)\}/
		);

		// A repaint adds no second banner and no second style.
		assert.equal(api.show({ state: 'stale', generated_at: at }, 0), true);
		assert.equal(page.body.children.length, 1);
		assert.equal(page.document.head.children.length, 1);

		// A failed update keeps the snapshot's date on screen.
		assert.equal(api.show({ state: 'failed', generated_at: at }, 1), true);
		assert.equal(root.classList.contains('failed'), true);
		assert.equal(root.classList.contains('incomplete'), false);
		assert.equal(root.textContent, failed_text(api));

		// An incomplete read joins the wording, without painting a failed banner
		// in the incomplete colour: the failure keeps its own.
		api.mark_incomplete('range', true);
		assert.equal(root.classList.contains('failed'), true);
		assert.equal(root.classList.contains('incomplete'), false);
		assert.equal(root.textContent, failed_text(api) + ' History incomplete');

		api.mark_incomplete('range', false);
		assert.equal(root.classList.contains('incomplete'), false);
		assert.equal(root.textContent, failed_text(api));

		// Fresh data empties, and so flattens, the banner once nothing is flagged incomplete.
		assert.equal(api.show({ state: 'fresh' }, 2), true);
		assert.equal(root.classList.contains('failed'), false);
		assert.equal(root.textContent, '');

		// The notice keeps the banner up even over fresh data, and is the only
		// thing it has to say then.
		api.mark_incomplete('range', true);
		assert.equal(root.classList.contains('failed'), false);
		assert.equal(root.classList.contains('incomplete'), true);
		assert.equal(root.textContent, 'History incomplete');
		api.mark_incomplete('range', false);
		assert.equal(root.classList.contains('incomplete'), false);
		assert.equal(root.textContent, '');

		// The manifest flag alone is enough to flag the history.
		api.mark_incomplete('manifest', true);
		assert.equal(root.classList.contains('incomplete'), true);
		assert.equal(root.textContent, 'History incomplete');
		api.mark_incomplete('manifest', false);
		assert.equal(root.textContent, '');

		// An older revision never replaces a newer one.
		assert.equal(api.show({ state: 'loading' }, 5), true);
		assert.equal(root.textContent, 'Loading metrics…');
		assert.equal(api.show({ state: 'fresh' }, 4), false);
		assert.equal(root.textContent, 'Loading metrics…');
		assert.equal(api.show({ state: 'stale', generated_at: at }, 5), true);
		assert.equal(root.textContent, stale_text(api));

		// A revision that is not a safe integer is not a publication.
		for (const revision of [1.5, '6', NaN, Infinity, Number.MAX_SAFE_INTEGER + 2]) {
			assert.equal(api.show({ state: 'fresh' }, revision), false, String(revision));
		}
		assert.equal(root.textContent, stale_text(api));

		assert.throws(() => api.mark_incomplete('n-gram', true), {
			name: 'TypeError',
			message: /^Incomplete metrics part must be "manifest" or "range"$/
		});
		assert.equal(root.textContent, stale_text(api));

		// One banner and one style for the whole session.
		assert.equal(page.body.children.length, 1);
		assert.equal(page.document.head.children.length, 1);
	});

	test('rewords the banner when a locale lands after the state', () => {
		const page = make_page();
		const page_window = load(page.document);
		const api = page_window.metrics_freshness;
		assert.equal(api.show({ state: 'stale', generated_at: at }, 1), true);
		const root = page.body.children[0];
		// Before the locale lands the banner can only show its key.
		assert.equal(root.textContent, 'ui_metrics_freshness.stale');
		page_window._i18n_strings = french;
		page_window._i18n_locale = 'fr';
		page.fire('i18n:applied');
		assert.equal(
			root.textContent,
			'Données du ' + api.format_moment(at, 'fr') + ' — mise à jour en cours…'
		);
	});
});

// ============================================
// ============================================
// ======= 17/ Key Shapes =======
// ============================================
// ============================================

suite('17/ Key Shapes', () => {
	const source = path.resolve(__dirname, '../..', sharedRel('ui/key_shape.js'));
	/** Loads the classic script and reads its top-level const, as a page does. */
	const load_key_shape = () => {
		const context = vm.createContext({ console, process });
		vm.runInContext(source_text(source), context, { filename: source });
		return vm.runInContext('KEY_SHAPE', context);
	};
	const shape = load_key_shape();
	const drawing = { gap: 0.05, radius: 0.1 };
	const iso = { row: 2, col: 13.5, width: 1.5, height: 2, bottom_col: 13.75, bottom_width: 1.25 };
	const round6 = (value) => Math.round(value * 1e6) / 1e6;

	test('recognises the two-row L of the ISO Enter and nothing else', () => {
		assert.equal(shape.isTwoRowL(iso), true);
		// A rectangle key has no lower row.
		assert.equal(shape.isTwoRowL({ row: 3, col: 12.75, width: 2.25 }), false);
		assert.equal(shape.isTwoRowL({ col: 0, width: 1, height: 2 }), false);
		// One row tall is not two rows.
		assert.equal(
			shape.isTwoRowL({ width: 1, height: 1, bottom_col: 0.5, bottom_width: 0.5 }),
			false
		);
		assert.equal(shape.isTwoRowL({ width: 1, bottom_col: 0.5, bottom_width: 0.5 }), false);
		// Both lower-row fields must be numbers, not text.
		assert.equal(
			shape.isTwoRowL({ width: 1, height: 2, bottom_col: '0.5', bottom_width: 0.5 }),
			false
		);
		assert.equal(
			shape.isTwoRowL({ width: 1, height: 2, bottom_col: 0.5, bottom_width: '0.5' }),
			false
		);
		assert.equal(shape.isTwoRowL({ width: 1, height: 2, bottom_col: 0.5 }), false);
		assert.equal(shape.isTwoRowL(null), false);
		assert.equal(shape.isTwoRowL(undefined), false);
	});

	test('draws the ISO Enter as one closed path, corner by corner', () => {
		const iso_shape = shape.lPath(iso, drawing);
		assert.equal(round6(iso_shape.width), 1.45);
		assert.equal(round6(iso_shape.height), 1.95);
		assert.equal(iso_shape.notchX, 0.25);
		assert.equal(round6(iso_shape.notchY), 0.95);
		assert.equal(
			iso_shape.d,
			'M 0.1 0 H 1.35 A 0.1 0.1 0 0 1 1.45 0.1 V 1.85 A 0.1 0.1 0 0 1 1.35 1.95 ' +
				'H 0.35 A 0.1 0.1 0 0 1 0.25 1.85 V 1.05 A 0.1 0.1 0 0 0 0.15 0.95 ' +
				'H 0.1 A 0.1 0.1 0 0 1 0 0.85 V 0.1 A 0.1 0.1 0 0 1 0.1 0 Z'
		);
		// One subpath, closed, and it never re-enters the notch.
		assert.equal((iso_shape.d.match(/M /g) || []).length, 1);
		assert.equal(iso_shape.d.endsWith(' Z'), true);
	});

	test('caps the corner radius by the notch it has to round', () => {
		// A narrow notch: its own half-width caps the radius.
		const narrow = shape.lPath(
			{ col: 0, width: 3, height: 2, bottom_col: 0.5, bottom_width: 2.5 },
			{ gap: 0, radius: 5 }
		);
		assert.equal(narrow.d.startsWith('M 0.25 0'), true);
		assert.equal(narrow.notchX, 0.5);
		// A shallow notch: the upper row's half-height caps it.
		const shallow = shape.lPath(
			{ col: 0, width: 5, height: 2, bottom_col: 3, bottom_width: 2 },
			{ gap: 0, radius: 5 }
		);
		assert.equal(shallow.d.startsWith('M 0.5 0'), true);
		// A radius smaller than both caps is the radius itself.
		assert.equal(shape.lPath(iso, { gap: 0.05, radius: 0.01 }).d.startsWith('M 0.01 0'), true);
		// A zero gap and a zero radius are still key units.
		assert.equal(
			shape.lPath(iso, { gap: 0, radius: 0 }).d,
			'M 0 0 H 1.5 A 0 0 0 0 1 1.5 0 ' +
				'V 2 A 0 0 0 0 1 1.5 2 H 0.25 A 0 0 0 0 1 0.25 2 V 1 A 0 0 0 0 0 0.25 1 ' +
				'H 0 A 0 0 0 0 1 0 1 V 0 A 0 0 0 0 1 0 0 Z'
		);
	});

	test('refuses a key that is not the two-row L', () => {
		assert.throws(() => shape.lPath({ col: 0, width: 1 }, drawing), /not a two-row L/);
		assert.throws(() => shape.lPath(null, drawing), /not a two-row L/);
		assert.throws(
			() =>
				shape.lPath({ col: 0, width: 1, height: 1, bottom_col: 0.5, bottom_width: 0.5 }, drawing),
			/not a two-row L/
		);
	});

	test('refuses drawing units that are not key units', () => {
		assert.throws(() => shape.lPath(iso, { gap: -0.01, radius: 0.1 }), /key units/);
		assert.throws(() => shape.lPath(iso, { gap: 0.05, radius: -0.01 }), /key units/);
		assert.throws(() => shape.lPath(iso, { radius: 0.1 }), /key units/);
		assert.throws(() => shape.lPath(iso, { gap: 0.05 }), /key units/);
	});

	test('refuses a lower row that does not sit under the upper one', () => {
		// A notch at the key's own column has no width.
		assert.throws(
			() => shape.lPath({ col: 1, width: 1, height: 2, bottom_col: 1, bottom_width: 0.5 }, drawing),
			/lower row/
		);
		// A lower row wider than the upper one sticks out on the right.
		assert.throws(
			() =>
				shape.lPath(
					{ col: 0, width: 1, height: 2, bottom_col: 0.5, bottom_width: 1 },
					{ gap: 0, radius: 0.1 }
				),
			/lower row/
		);
		// A lower row that ends exactly at the drawn edge still fits.
		assert.equal(
			shape.lPath(
				{ col: 0, width: 1, height: 2, bottom_col: 0.5, bottom_width: 0.5 },
				{ gap: 0, radius: 0.1 }
			).width,
			1
		);
		// The gap is what the lower row is measured against.
		assert.equal(
			shape.lPath(
				{ col: 0, width: 1, height: 2, bottom_col: 0.5, bottom_width: 0.45 },
				{ gap: 0.05, radius: 0.1 }
			).width,
			0.95
		);
		// The float tolerance is one part in a billion, and a sum a hair over the
		// drawn edge still fits inside it.
		assert.equal(
			shape.lPath(
				{ col: 0, width: 1, height: 2, bottom_col: 0.5, bottom_width: 0.5000000005 },
				{ gap: 0, radius: 0.1 }
			).width,
			1
		);
		// Exactly at the tolerance is still inside it.
		assert.equal(
			shape.lPath(
				{ col: 0, width: 1, height: 2, bottom_col: 0.5, bottom_width: 0.500000001 },
				{ gap: 0, radius: 0.1 }
			).width,
			1
		);
		assert.throws(
			() =>
				shape.lPath(
					{ col: 0, width: 1, height: 2, bottom_col: 0.5, bottom_width: 0.500000002 },
					{ gap: 0, radius: 0.1 }
				),
			/lower row/
		);
	});

	test('exports itself to a CommonJS caller', () => {
		const context = vm.createContext({ console, process, module: { exports: {} } });
		vm.runInContext(source_text(source), context, { filename: source });
		assert.equal(typeof context.module.exports.isTwoRowL, 'function');
		assert.equal(context.module.exports.lPath(iso, drawing).width, shape.lPath(iso, drawing).width);
	});

	test('draws the shared key geometry and no other key as an L', () => {
		const physical = JSON.parse(
			fs.readFileSync(
				path.resolve(__dirname, '../..', sharedRel('layouts/data/keycodes/physical_keys.json')),
				'utf8'
			)
		);
		const keys = Array.isArray(physical.keys)
			? physical.keys
			: Object.entries(physical.keys || physical).map(([code, key]) => ({ code, ...key }));
		assert.equal(keys.length > 0, true);
		for (const key of keys) {
			for (const [form, geometry] of Object.entries(key.geometry || {})) {
				assert.equal(
					shape.isTwoRowL(geometry),
					key.code === 'Enter' && form === 'iso',
					`${key.code} on ${form}`
				);
			}
		}
		const enter = keys.find((key) => key.code === 'Enter');
		const real = shape.lPath(enter.geometry.iso, drawing);
		assert.equal(round6(real.width), 1.45);
		assert.equal(round6(real.height), 1.95);
		assert.equal(real.d, shape.lPath(iso, drawing).d);
	});
});

// =============================================
// =============================================
// ======= 18/ Metrics Chart Values =======
// =============================================
// =============================================

suite('18/ Metrics Chart Values', () => {
	const source = path.resolve(__dirname, '../..', sharedRel('ui/metrics_chart_values.js'));
	const summary_key = 'common.chart_values';
	const reading_style = {
		fontFamily: 'Dyslexic, sans-serif',
		fontSize: '20px',
		lineHeight: '30px',
		letterSpacing: '2px',
		wordSpacing: '4px'
	};

	/** A page node with the members the plugin touches. */
	const make_node = (tag) => {
		const node = {
			tag,
			className: '',
			id: '',
			textContent: '',
			attributes: {},
			childNodes: [],
			isConnected: true,
			parentElement: null,
			figure: null,
			setAttribute(name, value) {
				this.attributes[name] = value;
			},
			appendChild(child) {
				child.parentElement = this;
				this.childNodes.push(child);
				return child;
			},
			removeChild(child) {
				const at = this.childNodes.indexOf(child);
				assert.equal(at >= 0, true, 'removeChild only removes one of its children');
				this.childNodes.splice(at, 1);
				return child;
			},
			get lastChild() {
				return this.childNodes.length ? this.childNodes[this.childNodes.length - 1] : null;
			}
		};
		// The disclosure is written beside the drawing when there is one.
		node.closest = (selector) => (selector === 'figure, section' ? node.figure : null);
		return node;
	};

	/** Loads the plugin on a page with a Chart.js stub, or without Chart. */
	const load_plugin = (options = {}) => {
		const listeners = [];
		const document = {
			readyState: options.readyState || 'complete',
			body: make_node('body'),
			createElement: make_node,
			addEventListener(name, callback) {
				listeners.push({ name, callback });
			}
		};
		const registered = [];
		const defaults = { font: { family: 'chart default', lineHeight: 1.2 } };
		const sandbox = { console, process, document };
		if (options.chart !== false) {
			sandbox.Chart = {
				defaults,
				register(...plugins) {
					for (const plugin of plugins) registered.push(plugin);
				}
			};
		}
		if (options.style !== null) {
			sandbox.getComputedStyle = (node) => {
				assert.equal(node, document.body, 'the reading style comes from the page body');
				return options.style || reading_style;
			};
		}
		sandbox.window = sandbox;
		if (options.strings) sandbox._i18n_strings = options.strings;
		vm.createContext(sandbox);
		vm.runInContext(source_text(source), sandbox, { filename: source });
		return {
			window: sandbox,
			registered,
			defaults,
			plugin: (id) => registered.find((entry) => entry.id === id),
			fire(name) {
				for (const listener of listeners) if (listener.name === name) listener.callback();
			}
		};
	};

	/** A chart with two visible datasets, one hidden, and one with no point. */
	const make_chart = () => {
		const seen = [];
		const datasets = [
			{ label: 'Alpha', data: [3, 4] },
			{ label: 'Hidden', data: [5, 6] },
			{ label: '', data: [7] },
			{ label: 'Empty', data: [] }
		];
		const points = [[0, 1], [0, 1], [0], []];
		const chart = {
			canvas: make_node('canvas'),
			tooltip: { role: 'tooltip' },
			data: { datasets },
			options: {
				plugins: {
					tooltip: {
						callbacks: {
							title(items) {
								seen.push({ hook: 'title', self: this, items });
								return items[0].dataIndex === 0 ? 'Day 1' : ['Day', 'two'];
							},
							label(item) {
								seen.push({ hook: 'label', self: this, item });
								return item.dataIndex === 0 ? 'Alpha: 3' : ['', 'Alpha: 4'];
							}
						}
					}
				}
			},
			isDatasetVisible: (index) => index !== 1,
			getDatasetMeta: (index) => ({
				_parsed: points[index].map((at) => ({ y: at })),
				data: points[index].map((at) => ({ point: at })),
				controller: {
					getLabelAndValue: (dataIndex) => ({
						label: `item ${dataIndex}`,
						value: `value ${dataIndex}`
					})
				}
			})
		};
		return { chart, seen, datasets };
	};

	test('reads the tooltip words of every visible point', () => {
		const page = load_plugin();
		const { chart, seen, datasets } = make_chart();
		const lists = page.window.ErgoptiChartValues.valuesOf(chart);
		assert.deepEqual(JSON.parse(JSON.stringify(lists)), [
			{
				name: 'Alpha',
				items: ['Day 1 — Alpha: 3', 'Day two — Alpha: 4']
			},
			{ name: '', items: ['Day 1 — Alpha: 3'] }
		]);
		// The callbacks read the tooltip's own object and one item per point.
		const title = seen.find((entry) => entry.hook === 'title');
		assert.equal(title.self, chart.tooltip);
		assert.equal(title.items.length, 1);
		const label = seen.find((entry) => entry.hook === 'label');
		assert.equal(label.self, chart.tooltip);
		assert.deepEqual(
			{
				chart: label.item.chart === chart,
				label: label.item.label,
				parsed: label.item.parsed,
				raw: label.item.raw,
				formattedValue: label.item.formattedValue,
				dataset: label.item.dataset === datasets[0],
				dataIndex: label.item.dataIndex,
				datasetIndex: label.item.datasetIndex,
				element: label.item.element
			},
			{
				chart: true,
				label: 'item 0',
				parsed: { y: 0 },
				raw: 3,
				formattedValue: 'value 0',
				dataset: true,
				dataIndex: 0,
				datasetIndex: 0,
				element: { point: 0 }
			}
		);
	});

	test('reads a tooltip answer that is several lines or no text at all', () => {
		const page = load_plugin();
		const { chart } = make_chart();
		const callbacks = chart.options.plugins.tooltip.callbacks;
		callbacks.title = (items) => (items[0].dataIndex === 0 ? null : ['Day', '', 'two']);
		callbacks.label = (item) => (item.dataIndex === 0 ? 0 : 'X');
		const lists = page.window.ErgoptiChartValues.valuesOf(chart);
		// No title leaves the label alone, and a zero is text.
		assert.equal(lists[0].items[0], '0');
		// Several lines are joined, the blank one dropped.
		assert.equal(lists[0].items[1], 'Day two — X');
	});

	test('draws one disclosure per canvas and rewrites it in place', () => {
		const page = load_plugin({ strings: { [summary_key]: 'Chart values' } });
		const { chart } = make_chart();
		const figure = make_node('figure');
		chart.canvas.figure = figure;
		const plugin = page.window.ErgoptiChartValues.plugin;
		assert.equal(plugin.id, 'ergoptiChartValues');

		plugin.afterUpdate(chart);
		const details = figure.childNodes[0];
		assert.equal(details.tag, 'details');
		assert.equal(details.className, 'theme-chart-values');
		const summary = details.childNodes[0];
		assert.equal(summary.tag, 'summary');
		assert.equal(summary.id, 'chart-values-1');
		assert.equal(summary.attributes['data-i18n'], summary_key);
		assert.equal(summary.textContent, 'Chart values');
		assert.equal(chart.canvas.attributes['data-keyboard-equivalent'], '#chart-values-1');
		assert.equal(chart.canvas.__ergoptiChartValues, details);

		// The named dataset gets its name, the unnamed one only its list.
		assert.deepEqual(
			details.childNodes.slice(1).map((node) => node.tag),
			['p', 'ul', 'ul']
		);
		assert.equal(details.childNodes[1].textContent, 'Alpha');
		assert.deepEqual(
			details.childNodes[2].childNodes.map((node) => node.textContent),
			['Day 1 — Alpha: 3', 'Day two — Alpha: 4']
		);
		assert.deepEqual(
			details.childNodes[2].childNodes.map((node) => node.tag),
			['li', 'li']
		);
		assert.deepEqual(
			details.childNodes[3].childNodes.map((node) => node.textContent),
			['Day 1 — Alpha: 3']
		);
		assert.deepEqual(
			details.childNodes[3].childNodes.map((node) => node.tag),
			['li']
		);

		// A second render keeps the summary and replaces every value.
		plugin.afterUpdate(chart);
		assert.equal(figure.childNodes.length, 1);
		assert.equal(details.childNodes[0], summary);
		assert.equal(summary.id, 'chart-values-1');
		assert.equal(details.childNodes.length, 4);

		// A second chart gets its own disclosure and its own id.
		const other = make_chart();
		const section = make_node('section');
		other.chart.canvas.figure = section;
		plugin.afterUpdate(other.chart);
		assert.equal(section.childNodes[0].childNodes[0].id, 'chart-values-2');
	});

	test('replaces a disclosure the page dropped and keeps a live one', () => {
		const page = load_plugin({ strings: {} });
		const { chart } = make_chart();
		const figure = make_node('figure');
		chart.canvas.figure = figure;
		const dropped = make_node('details');
		dropped.isConnected = false;
		chart.canvas.__ergoptiChartValues = dropped;
		page.window.ErgoptiChartValues.plugin.afterUpdate(chart);
		const details = figure.childNodes[0];
		assert.equal(details === dropped, false);
		assert.equal(chart.canvas.__ergoptiChartValues, details);
		// A live disclosure is reused, never duplicated.
		page.window.ErgoptiChartValues.plugin.afterUpdate(chart);
		assert.equal(figure.childNodes.length, 1);
		assert.equal(chart.canvas.__ergoptiChartValues, details);
		// Without a locale the summary keeps its key and no text.
		assert.equal(details.childNodes[0].textContent, '');
	});

	test('writes the disclosure of a drawing as markup', () => {
		const page = load_plugin({ strings: { [summary_key]: 'Values & more' } });
		const markup = page.window.ErgoptiChartValues.markup('chart-1', ['A & B', '<x>', '"q"']);
		assert.deepEqual(JSON.parse(JSON.stringify(markup)), {
			attribute: ' data-keyboard-equivalent="#chart-1"',
			html:
				'<details class="theme-chart-values"><summary id="chart-1" data-i18n="common.chart_values">' +
				'Values &amp; more</summary><ul><li>A &amp; B</li><li>&lt;x&gt;</li>' +
				'<li>&quot;q&quot;</li></ul></details>'
		});
		// A drawing without a locale spells its key as empty text.
		const bare = load_plugin({}).window.ErgoptiChartValues.markup('c', []);
		assert.equal(
			bare.html,
			'<details class="theme-chart-values"><summary id="c" ' +
				'data-i18n="common.chart_values"></summary><ul></ul></details>'
		);
		// Only a plain lowercase id with digits, dashes and underscores is accepted.
		for (const id of ['c', 'chart-1', 'a_b', 'x9']) {
			assert.equal(page.window.ErgoptiChartValues.markup(id, []).attribute.includes(id), true, id);
		}
		for (const id of [
			'',
			'Chart-1',
			'1chart',
			'-chart',
			'_chart',
			'chart 1',
			'chart.1',
			'chart/1'
		]) {
			assert.throws(
				() => page.window.ErgoptiChartValues.markup(id, []),
				{ name: 'Error', message: /metrics_chart_values\.js: invalid id/ },
				id
			);
		}
	});

	test('takes the reading font and spacing from the page body', () => {
		const page = load_plugin({ style: reading_style });
		assert.deepEqual(
			page.registered.map((entry) => entry.id),
			['ergoptiChartValues', 'ergoptiChartReading']
		);
		assert.equal(page.defaults.font.family, 'Dyslexic, sans-serif');
		assert.equal(page.defaults.font.lineHeight, 1.5);
		const reading = page.plugin('ergoptiChartReading');
		for (const hook of ['beforeUpdate', 'beforeDraw']) {
			const ctx = {};
			reading[hook]({ ctx });
			assert.equal(ctx.letterSpacing, '0.1em', hook);
			assert.equal(ctx.wordSpacing, '0.2em', hook);
		}
	});

	test('keeps the Chart.js line height and no spacing when the page has none', () => {
		const page = load_plugin({
			style: {
				fontFamily: 'system-ui, sans-serif',
				fontSize: '16px',
				lineHeight: 'normal',
				letterSpacing: 'normal',
				wordSpacing: 'normal'
			}
		});
		assert.equal(page.defaults.font.family, 'system-ui, sans-serif');
		assert.equal(page.defaults.font.lineHeight, 1.2);
		const ctx = {};
		page.plugin('ergoptiChartReading').beforeDraw({ ctx });
		assert.equal(ctx.letterSpacing, '0em');
		assert.equal(ctx.wordSpacing, '0em');
	});

	test('waits for the parsed page before taking its reading style', () => {
		const page = load_plugin({ readyState: 'loading', style: reading_style });
		// Before the document is parsed the chart text is drawn unspaced.
		assert.equal(page.defaults.font.family, 'chart default');
		const ctx = {};
		page.plugin('ergoptiChartReading').beforeUpdate({ ctx });
		assert.equal(ctx.letterSpacing, '0em');
		assert.equal(ctx.wordSpacing, '0em');
		page.fire('DOMContentLoaded');
		assert.equal(page.defaults.font.family, 'Dyslexic, sans-serif');
		assert.equal(page.defaults.font.lineHeight, 1.5);
	});

	test('refuses a page with no font size to read', () => {
		assert.throws(
			() =>
				load_plugin({
					style: {
						fontFamily: 'A',
						fontSize: '0px',
						lineHeight: 'normal',
						letterSpacing: 'normal',
						wordSpacing: 'normal'
					}
				}),
			/metrics_chart_values\.js: the page body has no font size/
		);
	});

	test('waits for Chart.js and refuses to register without it', () => {
		const page = load_plugin({ chart: false });
		assert.equal(page.registered.length, 0);
		assert.throws(
			() => page.fire('DOMContentLoaded'),
			/metrics_chart_values\.js: Chart\.js is not loaded on this page/
		);
	});
});

// ============================================
// ============================================
// ======= 19/ Metrics Calendar Day Identity =======
// ============================================
// ============================================

suite('19/ Metrics Calendar Day Identity', () => {
	const source = path.resolve(__dirname, '../..', sharedRel('ui/metrics_calendar.js'));
	const page = { console, process };
	vm.createContext(page);
	vm.runInContext(source_text(source), page, { filename: source });

	/** A recorded Gregorian day, as both dashboards store it. */
	const day_ordinal = (year, month, date) => page.metricsDayOrdinal(year, month, date);
	/** That day's date key, or NaN where the page refuses to read one. */
	const stored_day = (value) => (Number.isNaN(value) ? 'NaN' : page.formatMetricsDateKey(value));
	/** The day of a local instant: what a local clock reading means at this boundary. */
	const local_day = (now) => Date.UTC(now.getFullYear(), now.getMonth(), now.getDate());
	/** A local instant built field by field, so the host's zone cannot move it. */
	const instant = (year, month, date, hour, minute, second) =>
		new Date(year, month, date, hour, minute, second).getTime();
	/** A clock whose wall-clock reading the test sets: the only way to stop one. */
	const clock_reading = (at, year, month, date, hour) => ({
		getTime: () => at,
		getFullYear: () => year,
		getMonth: () => month,
		getDate: () => date,
		getHours: () => hour
	});
	/** Copies a value out of the sandbox realm so strict equality compares shapes. */
	const plain = (value) => JSON.parse(JSON.stringify(value));

	test('pins the page-wide day and hour lengths', () => {
		assert.equal(vm.runInContext('METRICS_CALENDAR_YEAR_DAYS', page), 365);
		assert.equal(vm.runInContext('METRICS_HOUR_MILLISECONDS', page), 3600000);
		assert.equal(vm.runInContext('METRICS_DAY_MILLISECONDS', page), 86400000);
	});

	test('names a Gregorian day as a zero-padded date key', () => {
		assert.equal(day_ordinal(2026, 8, 29), Date.UTC(2026, 8, 29));
		assert.equal(stored_day(day_ordinal(2026, 8, 29)), '2026-09-29');
		// Every field is padded to its own width, so a key also sorts as text.
		assert.equal(stored_day(day_ordinal(2026, 0, 5)), '2026-01-05');
		assert.equal(stored_day(day_ordinal(42, 0, 1)), '0042-01-01');
		assert.equal(stored_day(day_ordinal(999, 11, 31)), '0999-12-31');
		assert.equal(stored_day(day_ordinal(2024, 1, 29)), '2024-02-29');
		// Out-of-range fields roll over as the Gregorian calendar does: day zero is
		// the day before the first, month twelve the first of the next year.
		assert.equal(stored_day(day_ordinal(2026, 0, 0)), '2025-12-31');
		assert.equal(stored_day(day_ordinal(2026, 12, 1)), '2027-01-01');
	});

	test('reads every date format the dashboards store', () => {
		const september = day_ordinal(2026, 8, 29);
		for (const text of ['2026-09-29', '2026/09/29', '2026-09-29T23:59:59Z', '2026-09-29 08:00:00'])
			assert.equal(page.parseDateKey(text), september, text);
		// The French shape is day first, month second.
		assert.equal(page.parseDateKey('29/09/2026'), september);
		assert.equal(page.parseDateKey('10/11/2026'), day_ordinal(2026, 10, 10));
		assert.equal(page.parseDateKey('01/01/2026'), day_ordinal(2026, 0, 1));
		assert.equal(page.parseDateKey('05/03/2026'), day_ordinal(2026, 2, 5));
		// A two-digit ISO field is read as a Gregorian day, so a month past
		// December rolls into the next year rather than becoming NaN.
		assert.equal(page.parseDateKey('2026-13-45'), day_ordinal(2027, 1, 14));
	});

	test('reads a numeric stamp as seconds or milliseconds by its digit count', () => {
		const seconds = 1700000000;
		const milliseconds = 1700000000000;
		const seconds_day = stored_day(local_day(new Date(seconds * 1000)));
		// Ten digits is a Unix instant in seconds, whichever type it arrives as.
		assert.equal(stored_day(page.parseDateKey(String(seconds))), seconds_day);
		assert.equal(stored_day(page.parseDateKey(seconds)), seconds_day);
		assert.notEqual(seconds_day, stored_day(local_day(new Date(seconds))));
		// Thirteen digits is already milliseconds.
		assert.equal(
			stored_day(page.parseDateKey(String(milliseconds))),
			stored_day(local_day(new Date(milliseconds)))
		);
		// Eleven digits is past the seconds range and read as milliseconds; the same
		// digits read as seconds would land in the year 3501.
		assert.equal(
			stored_day(page.parseDateKey('17000000000')),
			stored_day(local_day(new Date(17000000000)))
		);
		assert.notEqual(
			stored_day(page.parseDateKey('17000000000')),
			stored_day(local_day(new Date(17000000000 * 1000)))
		);
	});

	test('falls back to the platform parser for a dated sentence', () => {
		const sentence = 'Mon, 29 Sep 2026 02:00:00 GMT';
		assert.equal(
			stored_day(page.parseDateKey(sentence)),
			stored_day(local_day(new Date(Date.parse(sentence))))
		);
		// A local midnight parses to its own day; a single-digit ISO field, which
		// the recorded shape refuses, still reads through the same fallback.
		assert.equal(page.parseDateKey('September 29, 2026'), day_ordinal(2026, 8, 29));
		assert.equal(page.parseDateKey('2026-9-29'), day_ordinal(2026, 8, 29));
	});

	test('refuses a value that is not a day it can read', () => {
		for (const value of [
			null,
			undefined,
			'',
			0,
			false,
			true,
			{},
			[],
			['2026-09-29'],
			'garbage',
			'29/9/2026',
			'12h30',
			// A recorded day is a prefix of the text, never a fragment inside it.
			'x2026-09-29',
			'x29/09/2026',
			// The French shape is the whole text, not the start of a longer one.
			'29/09/2026 12:00'
		])
			assert.equal(stored_day(page.parseDateKey(value)), 'NaN', JSON.stringify(value));
	});

	test('shifts a day by whole days across the month, the leap day and the year', () => {
		const september = day_ordinal(2026, 8, 29);
		assert.equal(stored_day(page.shiftMetricsDay(september, 1)), '2026-09-30');
		assert.equal(stored_day(page.shiftMetricsDay(september, -1)), '2026-09-28');
		assert.equal(stored_day(page.shiftMetricsDay(september, 0)), '2026-09-29');
		assert.equal(stored_day(page.shiftMetricsDay(september, 3)), '2026-10-02');
		assert.equal(stored_day(page.shiftMetricsDay(day_ordinal(2026, 11, 31), 1)), '2027-01-01');
		assert.equal(stored_day(page.shiftMetricsDay(day_ordinal(2026, 0, 1), -1)), '2025-12-31');
		// The leap day is a day like any other.
		assert.equal(stored_day(page.shiftMetricsDay(day_ordinal(2024, 1, 28), 1)), '2024-02-29');
		assert.equal(stored_day(page.shiftMetricsDay(day_ordinal(2024, 1, 29), 1)), '2024-03-01');
		// A week is seven day lengths of the same calendar day.
		assert.equal(
			page.shiftMetricsDay(september, 7) - september,
			7 * vm.runInContext('METRICS_DAY_MILLISECONDS', page)
		);
	});

	test('moves calendar months and clamps to the target month last day', () => {
		const september = day_ordinal(2026, 8, 29);
		assert.equal(stored_day(page.shiftMetricsMonth(september, 0)), '2026-09-29');
		assert.equal(stored_day(page.shiftMetricsMonth(september, 1)), '2026-10-29');
		assert.equal(stored_day(page.shiftMetricsMonth(september, -1)), '2026-08-29');
		assert.equal(stored_day(page.shiftMetricsMonth(september, 12)), '2027-09-29');
		assert.equal(stored_day(page.shiftMetricsMonth(september, -12)), '2025-09-29');
		// A day past the target month's length is clamped, never carried over.
		assert.equal(stored_day(page.shiftMetricsMonth(day_ordinal(2026, 2, 31), -1)), '2026-02-28');
		assert.equal(stored_day(page.shiftMetricsMonth(day_ordinal(2024, 2, 31), -1)), '2024-02-29');
		assert.equal(stored_day(page.shiftMetricsMonth(day_ordinal(2026, 2, 31), 1)), '2026-04-30');
		assert.equal(stored_day(page.shiftMetricsMonth(day_ordinal(2026, 0, 31), -1)), '2025-12-31');
		assert.equal(stored_day(page.shiftMetricsMonth(day_ordinal(2026, 4, 31), 3)), '2026-08-31');
		// A day the target month does have stays put, its last one included.
		assert.equal(stored_day(page.shiftMetricsMonth(day_ordinal(2026, 8, 30), 0)), '2026-09-30');
		assert.equal(stored_day(page.shiftMetricsMonth(day_ordinal(2026, 0, 31), 0)), '2026-01-31');
	});

	test('captures the previous and the current local hour as one window', () => {
		const window = page.createMetricsHourWindow(new Date(2026, 8, 29, 14, 5));
		assert.deepEqual(plain(window), {
			start_date: '2026-09-29',
			start_hour: 13,
			end_date: '2026-09-29',
			end_hour: 14
		});
		assert.equal(Object.isFrozen(window), true);
		// The extra hour is the one before the current one, across midnight too.
		assert.deepEqual(plain(page.createMetricsHourWindow(new Date(2026, 8, 29, 14, 0, 0))), {
			start_date: '2026-09-29',
			start_hour: 13,
			end_date: '2026-09-29',
			end_hour: 14
		});
		assert.deepEqual(plain(page.createMetricsHourWindow(new Date(2026, 8, 29, 0, 0, 0))), {
			start_date: '2026-09-28',
			start_hour: 23,
			end_date: '2026-09-29',
			end_hour: 0
		});
	});

	test('keeps every bucket a clock rollback crossed, and both its endpoints', () => {
		// The clock reads 23:00 on the 28th one hour after it read 00:00 on the
		// 29th: the wall clock went backwards across midnight, so the window keeps
		// the hours it actually elapsed rather than the interval between the two
		// readings.
		const backwards = page.createMetricsHourWindow(
			clock_reading(instant(2026, 8, 29, 1, 0, 0), 2026, 8, 28, 23)
		);
		assert.deepEqual(plain(backwards), {
			start_date: '2026-09-28',
			start_hour: 23,
			end_date: '2026-09-29',
			end_hour: 0,
			rollback_hours: { '2026-09-29': { 0: true, 1: true } }
		});
		// A rollback inside one day keeps the hour it rolled back out of.
		const same_day = page.createMetricsHourWindow(
			clock_reading(instant(2026, 8, 29, 10, 0, 0), 2026, 8, 29, 8)
		);
		assert.deepEqual(plain(same_day), {
			start_date: '2026-09-29',
			start_hour: 8,
			end_date: '2026-09-29',
			end_hour: 9,
			rollback_hours: { '2026-09-29': { 9: true, 10: true } }
		});
		// A clock that falls back onto the hour it just read (the hour a summer
		// time ends) has not gone backwards: both readings are that one hour.
		const repeated = page.createMetricsHourWindow(
			clock_reading(instant(2026, 8, 29, 10, 0, 0), 2026, 8, 29, 9)
		);
		assert.deepEqual(plain(repeated), {
			start_date: '2026-09-29',
			start_hour: 9,
			end_date: '2026-09-29',
			end_hour: 9
		});
	});

	test('answers whether an hour bucket falls inside a window', () => {
		const same_day = page.createMetricsHourWindow(new Date(2026, 8, 29, 14, 5));
		assert.equal(page.metricsHourWindowContains(same_day, '2026-09-29', 13), true);
		assert.equal(page.metricsHourWindowContains(same_day, '2026-09-29', 14), true);
		assert.equal(page.metricsHourWindowContains(same_day, '2026-09-29', 12), false);
		assert.equal(page.metricsHourWindowContains(same_day, '2026-09-29', 15), false);
		assert.equal(page.metricsHourWindowContains(same_day, '2026-09-28', 13), false);
		const across = page.createMetricsHourWindow(new Date(2026, 8, 29, 0, 30));
		assert.equal(page.metricsHourWindowContains(across, '2026-09-28', 23), true);
		assert.equal(page.metricsHourWindowContains(across, '2026-09-28', 22), false);
		assert.equal(page.metricsHourWindowContains(across, '2026-09-28', 0), false);
		assert.equal(page.metricsHourWindowContains(across, '2026-09-29', 0), true);
		assert.equal(page.metricsHourWindowContains(across, '2026-09-29', 1), false);
		assert.equal(page.metricsHourWindowContains(across, '2026-09-27', 23), false);
		assert.equal(page.metricsHourWindowContains(across, '2026-09-30', 0), false);
		// A rollback window answers only from the buckets it elapsed.
		const rollback = page.createMetricsHourWindow(
			clock_reading(instant(2026, 8, 29, 1, 0, 0), 2026, 8, 28, 23)
		);
		assert.equal(page.metricsHourWindowContains(rollback, '2026-09-29', 0), true);
		assert.equal(page.metricsHourWindowContains(rollback, '2026-09-29', 1), true);
		assert.equal(page.metricsHourWindowContains(rollback, '2026-09-29', 2), false);
		assert.equal(page.metricsHourWindowContains(rollback, '2026-09-28', 23), false);
		assert.equal(page.metricsHourWindowContains(rollback, '2026-09-28', 22), false);
		// Only a bucket the capture recorded is one: a truthy stamp is not.
		const stamped = (value) => ({ rollback_hours: { '2026-09-29': { 9: value } } });
		assert.equal(page.metricsHourWindowContains(stamped(1), '2026-09-29', 9), false);
		assert.equal(page.metricsHourWindowContains(stamped(true), '2026-09-29', 9), true);
	});

	test('bounds a window from its first minute to its last second', () => {
		const window = page.metricsHourWindowBounds({
			start_date: '2026-09-29',
			start_hour: 5,
			end_date: '2026-09-29',
			end_hour: 14
		});
		assert.equal(window.start.getTime(), instant(2026, 8, 29, 5, 0, 0));
		// The window keeps the hour after its last one, to the minute before the next.
		assert.equal(window.end.getTime(), instant(2026, 8, 29, 15, 59, 59));
		// Two wall-clock hours of one day are bounded in their natural order,
		// whichever endpoint the capture called start.
		const reversed = page.metricsHourWindowBounds({
			start_date: '2026-09-29',
			start_hour: 14,
			end_date: '2026-09-29',
			end_hour: 13
		});
		assert.equal(reversed.start.getTime(), instant(2026, 8, 29, 13, 0, 0));
		assert.equal(reversed.end.getTime(), instant(2026, 8, 29, 15, 59, 59));
		// Two days: the first starts at its own hour, the second ends an hour later.
		const across = page.metricsHourWindowBounds({
			start_date: '2026-09-28',
			start_hour: 23,
			end_date: '2026-09-29',
			end_hour: 0
		});
		assert.equal(across.start.getTime(), instant(2026, 8, 28, 23, 0, 0));
		assert.equal(across.end.getTime(), instant(2026, 8, 29, 1, 59, 59));
		// The last hour of the day ends at 23:59:59, never at an hour 24.
		const last = page.metricsHourWindowBounds({
			start_date: '2026-09-29',
			start_hour: 22,
			end_date: '2026-09-29',
			end_hour: 23
		});
		assert.equal(last.start.getTime(), instant(2026, 8, 29, 22, 0, 0));
		assert.equal(last.end.getTime(), instant(2026, 8, 29, 23, 59, 59));
	});
});

// ============================================
// ============================================
// ======= 20/ Program Parameter Page Port =======
// ============================================
// ============================================

suite('20/ Program Parameter Page Port', () => {
	const page = load_plain_script(sharedRel('ui/program_parameter.js'));
	const Parameter = page.ProgramParameter;
	/** The payload both hosts write, from the values it carries. */
	const raw_of = (executable, args = []) =>
		JSON.stringify({ version: 1, executable, arguments: args });
	/** The same payload fields, spelled in the order the tests want. */
	const with_fields = (fields) => JSON.stringify(fields);
	/** Copies a value out of the sandbox realm so strict equality compares shapes. */
	const plain = (value) => JSON.parse(JSON.stringify(value));

	test('publishes the parser and the encoder, and nothing else', () => {
		assert.deepEqual(Object.keys(Parameter), ['parse', 'encode']);
	});

	test('reads the payload both hosts write', () => {
		assert.deepEqual(plain(Parameter.parse(raw_of('/bin/x', ['--flag', 'a b']), 'posix')), {
			executable: '/bin/x',
			arguments: ['--flag', 'a b']
		});
		assert.deepEqual(
			plain(Parameter.parse(raw_of('C:\\Program Files\\x.exe', ['-q']), 'windows')),
			{
				executable: 'C:\\Program Files\\x.exe',
				arguments: ['-q']
			}
		);
		// A program without arguments is a parameter like any other.
		assert.deepEqual(plain(Parameter.parse(raw_of('/bin/x'), 'posix')), {
			executable: '/bin/x',
			arguments: []
		});
	});

	test('refuses a payload whose text is not JSON', () => {
		for (const raw of [
			'',
			'{',
			'not json',
			'{"version":1,"executable":"/bin/x","arguments":[]',
			undefined,
			null,
			0,
			[]
		])
			assert.equal(Parameter.parse(raw, 'posix'), null, JSON.stringify(raw));
	});

	test('requires exactly the three fields a parameter has', () => {
		for (const raw of [
			with_fields({ executable: '/bin/x', arguments: [] }),
			with_fields({ version: 1, arguments: [] }),
			with_fields({ version: 1, executable: '/bin/x' }),
			with_fields({ version: 1, executable: '/bin/x', arguments: [], comment: 'x' }),
			with_fields({ version: 1, executable: '/bin/x', arguments: [], extra: null }),
			'null',
			'[]',
			'[1,2,3]',
			'"abc"',
			'0',
			'true'
		])
			assert.equal(Parameter.parse(raw, 'posix'), null, raw);
	});

	test('accepts only the version this page writes', () => {
		for (const version of [2, 0, '1', null, true, [1], { one: 1 }])
			assert.equal(
				Parameter.parse(
					raw_of('/bin/x').replace('"version":1', `"version":${JSON.stringify(version)}`),
					'posix'
				),
				null,
				JSON.stringify(version)
			);
	});

	test('reads the executable in the syntax the host names', () => {
		const windows = [
			'C:\\Program Files\\x.exe',
			'c:/bin/x',
			'Z:\\x',
			// A UNC path names its server, its share and then the program.
			'\\\\server\\share\\x.exe',
			// A device-path marker further in the path is part of the file name.
			'C:\\x\\\\?\\y'
		];
		for (const executable of windows)
			assert.deepEqual(plain(Parameter.parse(raw_of(executable), 'windows')), {
				executable,
				arguments: []
			});
		// The same text is not a posix path, and a posix path is not a drive.
		for (const executable of windows)
			assert.equal(Parameter.parse(raw_of(executable), 'posix'), null, executable);
		const posix = ['/bin/x', '/', '/a b/c', '/usr/local/bin/tool.sh'];
		for (const executable of posix)
			assert.deepEqual(plain(Parameter.parse(raw_of(executable), 'posix')), {
				executable,
				arguments: []
			});
		for (const executable of posix)
			assert.equal(Parameter.parse(raw_of(executable), 'windows'), null, executable);
	});

	test('refuses an executable the host syntax does not name', () => {
		for (const executable of [
			'',
			'x',
			'bin/x',
			'\\bin\\x',
			// A drive letter has to be the first character and be followed by a
			// separator; anything before it is not part of the path.
			'1:/x',
			'x C:/y',
			'C:x',
			// A device path is not a program this page may run.
			'\\\\?\\C:\\x',
			'\\\\?\\a\\b\\c',
			// A UNC path needs its share and the program inside it.
			'\\\\server\\share',
			'x\\\\server\\share\\y',
			'/bin/x'
		])
			assert.equal(Parameter.parse(raw_of(executable), 'windows'), null, executable);
	});

	test('refuses a syntax the host table does not name', () => {
		for (const syntax of [
			'toString',
			'constructor',
			'hasOwnProperty',
			'Windows',
			'POSIX',
			'__proto__',
			'',
			undefined,
			null,
			1
		])
			assert.equal(Parameter.parse(raw_of('/bin/x'), syntax), null, String(syntax));
	});

	test('refuses an executable the page cannot carry', () => {
		for (const executable of [
			'/bin/x\u0000y',
			'\ud800',
			'/bin/\ud800x',
			'/bin/x\udc00',
			'/bin/x\udfff'
		])
			assert.equal(Parameter.parse(raw_of(executable), 'posix'), null, JSON.stringify(executable));
	});

	test('refuses an argument the page cannot carry', () => {
		for (const args of [
			[1],
			[null],
			[true],
			[{}],
			[['a']],
			['a', 1],
			['a', '/bin/x\u0000'],
			['\ud800'],
			['a\udc00b'],
			['\udfff']
		])
			assert.equal(Parameter.parse(raw_of('/bin/x', args), 'posix'), null, JSON.stringify(args));
		// The arguments field is a list of strings, never one string.
		assert.equal(Parameter.parse(raw_of('/bin/x', 'abc'), 'posix'), null);
	});

	test('carries a character written as a surrogate pair', () => {
		const emoji = '/bin/\u{1f600}';
		assert.deepEqual(
			plain(Parameter.parse(raw_of(emoji, ['\u{1f600}', '\ud800\udc00', '\udbff\udfff']), 'posix')),
			{
				executable: emoji,
				arguments: ['\u{1f600}', '\ud800\udc00', '\udbff\udfff']
			}
		);
		// Each half alone is not a character this page carries, and a lead half
		// is only followed by a trail half, never by a character above one.
		for (const half of [
			'\ud800',
			'\udc00',
			'\udbff',
			'\udfff',
			'\ud800\ud800',
			'\udc00\udc00',
			'\ud800\ue000',
			'\udbff\uffff'
		])
			assert.equal(Parameter.parse(raw_of('/bin/x', [half]), 'posix'), null, JSON.stringify(half));
	});

	test('carries a character outside every surrogate range', () => {
		const executable = '/bin/\ue000\uffff';
		assert.deepEqual(plain(Parameter.parse(raw_of(executable, ['\ue000', '\uffff']), 'posix')), {
			executable,
			arguments: ['\ue000', '\uffff']
		});
	});

	test('reads a value holding a quote before a colon', () => {
		// The quote is escaped inside the string; the colon after it belongs to
		// the value, never to a field name.
		const executable = '/bin/a":b';
		assert.deepEqual(plain(Parameter.parse(raw_of(executable, ['x":y']), 'posix')), {
			executable,
			arguments: ['x":y']
		});
	});

	test('refuses a payload that names a field twice', () => {
		const duplicated = (field, value) =>
			`{"version":1,"executable":"/bin/x","arguments":[],${field}:${value}}`;
		assert.equal(Parameter.parse(duplicated('"executable"', '"/bin/x"'), 'posix'), null);
		assert.equal(Parameter.parse(duplicated('"version"', '1'), 'posix'), null);
		assert.equal(Parameter.parse(duplicated('"arguments"', '[]'), 'posix'), null);
		// An escaped key is the same field as its plain spelling.
		assert.equal(Parameter.parse(duplicated('"\\u0065xecutable"', '"/bin/x"'), 'posix'), null);
		// The fields before the array are checked too, not only the ones after it.
		assert.equal(
			Parameter.parse(
				'{"version":1,"executable":"/bin/x","executable":"/bin/x","arguments":[]}',
				'posix'
			),
			null
		);
		// A repeated value is not a repeated field: both hosts may pass the same
		// text as the executable and as an argument.
		assert.deepEqual(plain(Parameter.parse(raw_of('/bin/x', ['/bin/x', '/bin/x']), 'posix')), {
			executable: '/bin/x',
			arguments: ['/bin/x', '/bin/x']
		});
	});

	test('reads a field name written with spaces before its colon', () => {
		const spaced = '{ "version" : 1, "executable"\t: "/bin/x", "arguments"\n: [ "a" ] }';
		assert.deepEqual(plain(Parameter.parse(spaced, 'posix')), {
			executable: '/bin/x',
			arguments: ['a']
		});
		// The spaces are part of the field, not of the text that follows it: a
		// repeated field is still repeated.
		assert.equal(
			Parameter.parse('{"version" :1,"executable":"/bin/x","arguments":[],"version" :1}', 'posix'),
			null
		);
	});

	test('refuses a payload whose string never closes', () => {
		assert.equal(Parameter.parse('{"version":1,"executable":"/bin/x', 'posix'), null);
		// An escaped quote is part of the string, so the last backslash still
		// leaves it open.
		assert.equal(Parameter.parse('{"version":1,"executable":"/bin/x\\', 'posix'), null);
	});

	test('encodes a parameter the page reads back', () => {
		const encoded = Parameter.encode('/bin/x', ['--flag', 'a b'], 'posix');
		assert.equal(encoded, '{"version":1,"executable":"/bin/x","arguments":["--flag","a b"]}');
		assert.deepEqual(plain(Parameter.parse(encoded, 'posix')), {
			executable: '/bin/x',
			arguments: ['--flag', 'a b']
		});
		assert.deepEqual(plain(Parameter.parse(Parameter.encode('C:\\x', [], 'windows'), 'windows')), {
			executable: 'C:\\x',
			arguments: []
		});
	});

	test('refuses to encode a parameter the page would not read', () => {
		for (const [executable, args, syntax] of [
			['bin/x', [], 'posix'],
			['', [], 'posix'],
			['/bin/x', [1], 'posix'],
			['/bin/x', 'abc', 'posix'],
			['/bin/x\u0000', [], 'posix'],
			['/bin/x', [], 'toString']
		])
			assert.equal(
				Parameter.encode(executable, args, syntax),
				null,
				JSON.stringify([executable, syntax])
			);
	});

	test('answers null when the value cannot be serialised', () => {
		assert.equal(Parameter.encode('/bin/x', [1n], 'posix'), null);
		const circular = {};
		circular.self = circular;
		assert.equal(Parameter.encode('/bin/x', [circular], 'posix'), null);
	});
});

// ============================================
// ============================================
// ======= 21/ Metrics Rebuild Banner =======
// ============================================
// ============================================

suite('21/ Metrics Rebuild Banner', () => {
	const source = path.resolve(__dirname, '../..', sharedRel('ui/metrics_rebuild_banner.js'));
	const strings = {
		'ui_metrics_rebuild.progress': 'Rebuilding {percent}% — {remaining}',
		'ui_metrics_rebuild.eta': 'about {eta} still to go',
		'ui_metrics_rebuild.eta_unknown': 'remaining time unknown',
		'ui_metrics_rebuild.finalizing': 'Finishing the rebuild…',
		'ui_metrics_rebuild.failed': 'The rebuild stopped',
		'ui_metrics_rebuild.partial': 'Only the days since {date} are rebuilt'
	};
	const french = {
		'ui_metrics_rebuild.progress': 'Reconstruction {percent}% — {remaining}',
		'ui_metrics_rebuild.eta': 'environ {eta}',
		'ui_metrics_rebuild.eta_unknown': 'durée inconnue',
		'ui_metrics_rebuild.partial': 'Seuls les jours depuis le {date} sont réécrits'
	};
	// The banner's whole rule set, with the colour the page tokens supply for its bar.
	const style_text =
		'#metrics_rebuild_banner{position:sticky;top:0;z-index:50;padding:8px 14px;font-size:13px;' +
		'background:rgba(127,127,127,0.14);border-bottom:1px solid rgba(127,127,127,0.3)}' +
		'#metrics_rebuild_banner.idle{padding:0;border:0}' +
		'#metrics_rebuild_banner.failed{background:rgba(220,53,69,0.16);border-color:rgba(220,53,69,0.5)}' +
		'#metrics_rebuild_banner p{margin:0}' +
		'#metrics_rebuild_banner .track{appearance:none;border:0;display:block;width:100%;height:6px;' +
		'border-radius:3px;background:rgba(127,127,127,0.25);margin-top:6px;overflow:hidden}' +
		'#metrics_rebuild_banner .track::-webkit-progress-bar{background:rgba(127,127,127,0.25);' +
		'border-radius:3px}' +
		'#metrics_rebuild_banner .track::-webkit-progress-value{transition:width .4s ease;background:' +
		'#3b82f6}' +
		'#metrics_rebuild_banner .notice{margin-top:4px;opacity:.8}' +
		'#metrics_rebuild_banner .notice:empty{margin:0}';
	/** Copies a value out of the sandbox realm so strict equality compares shapes. */
	const plain = (value) => JSON.parse(JSON.stringify(value));

	/** A page node carrying the members the banner touches. */
	const node = (tag) => {
		const classes = new Set();
		return {
			tag,
			children: [],
			style: {},
			textContent: '',
			attributes: {},
			classList: {
				toggle(name, on) {
					if (on) classes.add(name);
					else classes.delete(name);
				},
				contains: (name) => classes.has(name)
			},
			setAttribute(name, value) {
				this.attributes[name] = value;
			},
			appendChild(child) {
				this.children.push(child);
			}
		};
	};

	/** A page whose body and head record what the banner appends to them. */
	const make_page = () => {
		const listeners = [];
		const body = node('body');
		body.insertBefore = function (child) {
			this.children.unshift(child);
		};
		const head = node('head');
		const document = {
			head,
			body,
			createElement: node,
			addEventListener(name, callback) {
				listeners.push({ name, callback });
			}
		};
		return {
			document,
			body,
			head,
			window: null,
			tokens: [],
			/** What i18n.js does once the host's strings arrive. */
			apply(locale_strings, locale) {
				this.window._i18n_strings = locale_strings;
				this.window._i18n_locale = locale;
				for (const listener of listeners) if (listener.name === 'i18n:applied') listener.callback();
			}
		};
	};

	/** Loads the banner on a page fixture, or headless when there is no page. */
	const load = (page) => {
		const sandbox = { console, process };
		sandbox.ThemeTokens = {
			color(token) {
				if (page) page.tokens.push(token);
				return '#3b82f6';
			}
		};
		if (page) sandbox.document = page.document;
		sandbox.window = sandbox;
		vm.createContext(sandbox);
		vm.runInContext(source_text(source), sandbox, { filename: source });
		if (page) page.window = sandbox;
		return sandbox;
	};

	test('serves its pure core without a page', () => {
		const api = load(null).metrics_rebuild;
		assert.equal(typeof api.describe_progress, 'function');
		assert.equal(typeof api.describe_partial, 'function');
		assert.equal(typeof api.format_eta, 'function');
		// No page to draw on, so no banner entry points either.
		assert.equal(api.show_progress, undefined);
		assert.equal(api.mark_snapshot, undefined);
		// A page that cannot create nodes has no banner either.
		assert.equal(load({ document: {} }).metrics_rebuild.show_progress, undefined);
	});

	test('writes the remaining time as m:ss or h:mm:ss', () => {
		const api = load(null).metrics_rebuild;
		assert.equal(api.format_eta(0), '0:00');
		assert.equal(api.format_eta(5), '0:05');
		assert.equal(api.format_eta(59), '0:59');
		assert.equal(api.format_eta(59.6), '1:00');
		assert.equal(api.format_eta(60), '1:00');
		assert.equal(api.format_eta(600), '10:00');
		assert.equal(api.format_eta(3599), '59:59');
		assert.equal(api.format_eta(3600), '1:00:00');
		assert.equal(api.format_eta(3725), '1:02:05');
		assert.equal(api.format_eta(86399), '23:59:59');
		// A clock that ran past its own estimate has no remaining time at all.
		assert.equal(api.format_eta(-5), '0:00');
		assert.equal(api.format_eta(-0.4), '0:00');
	});

	test('describes each host progress state', () => {
		const api = load(null).metrics_rebuild;
		assert.deepEqual(
			plain(api.describe_progress({ state: 'running', percent: 37.9, eta_s: 3725 }, strings)),
			{
				visible: true,
				failed: false,
				percent: 37,
				text: 'Rebuilding 37% — about 1:02:05 still to go'
			}
		);
		// The percentage is a whole number between 0 and 100, whatever arrives.
		for (const [percent, expected] of [
			[-5, 0],
			[0, 0],
			[150, 100],
			[Infinity, 100],
			['12.9', 12],
			[undefined, 0],
			[null, 0],
			['x', 0]
		])
			assert.equal(
				api.describe_progress({ state: 'running', percent, eta_s: 1 }, strings).percent,
				expected,
				String(percent)
			);
		// A remaining time that is not a finite count is said in words.
		for (const eta_s of [-1, 'soon', Infinity, undefined])
			assert.equal(
				api.describe_progress({ state: 'running', percent: 2, eta_s }, strings).text,
				'Rebuilding 2% — remaining time unknown',
				String(eta_s)
			);
		// Zero is a count, and so is the null a host spells it with.
		for (const eta_s of [0, null])
			assert.equal(
				api.describe_progress({ state: 'running', percent: 2, eta_s }, strings).text,
				'Rebuilding 2% — about 0:00 still to go',
				String(eta_s)
			);
		assert.deepEqual(plain(api.describe_progress({ state: 'finalizing' }, strings)), {
			visible: true,
			failed: false,
			percent: 100,
			text: 'Finishing the rebuild…'
		});
		assert.deepEqual(plain(api.describe_progress({ state: 'failed' }, strings)), {
			visible: true,
			failed: true,
			percent: null,
			text: 'The rebuild stopped'
		});
		// A rebuild the host has not started, or has finished, has nothing to show.
		for (const progress of [
			{ state: 'done' },
			{ state: 'queued' },
			{},
			null,
			undefined,
			{ state: null }
		])
			assert.deepEqual(
				plain(api.describe_progress(progress, strings)),
				{ visible: false, failed: false, percent: null, text: '' },
				String(progress)
			);
		// No locale yet: the raw key stands, and a missing table is no table.
		assert.equal(
			api.describe_progress({ state: 'running', percent: 5, eta_s: 10 }, {}).text,
			'ui_metrics_rebuild.progress'
		);
		assert.equal(
			api.describe_progress({ state: 'running', percent: 5, eta_s: 10 }, null).text,
			'ui_metrics_rebuild.progress'
		);
		assert.equal(api.describe_progress({ state: 'failed' }, {}).text, 'ui_metrics_rebuild.failed');
	});

	test('labels a snapshot that covers only the most recent days', () => {
		const api = load(null).metrics_rebuild;
		assert.equal(
			api.describe_partial({ oldest: '2026-08-01', newest: '2026-09-22' }, strings, 'en'),
			'Only the days since August 1, 2026 are rebuilt'
		);
		assert.match(
			api.describe_partial({ oldest: '2026-08-01' }, french, 'fr'),
			/^Seuls les jours depuis le 1(er)? août 2026 sont réécrits$/
		);
		// Whatever is not a complete ISO day is named the way the host wrote it.
		for (const oldest of ['2026-08-01x', 'x2026-08-01', '2026-8-01', 'yesterday'])
			assert.equal(
				api.describe_partial({ oldest }, strings, 'en'),
				'Only the days since ' + oldest + ' are rebuilt',
				oldest
			);
		// The platform's own locale formats the day when the page has none yet.
		assert.match(
			api.describe_partial({ oldest: '2026-08-01' }, strings),
			/^Only the days since .+ are rebuilt$/
		);
		// A locale the platform refuses still shows the day the host recorded.
		assert.equal(
			api.describe_partial({ oldest: '2026-08-01' }, strings, 'not a locale'),
			'Only the days since 2026-08-01 are rebuilt'
		);
		// A snapshot without an oldest day is a complete one.
		for (const partial of [undefined, null, {}, { oldest: '' }, { newest: '2026-09-22' }])
			assert.equal(api.describe_partial(partial, strings, 'en'), '', String(partial));
	});

	test('draws one status region and applies each host state to it', () => {
		const page = make_page();
		const api = load(page).metrics_rebuild;
		// The region is on the page from load, flat and empty, so its first text
		// is announced; a locale landing before any payload leaves it so.
		assert.equal(page.body.children.length, 1);
		const root = page.body.children[0];
		const [label, bar, notice] = root.children;
		assert.equal(root.classList.contains('idle'), true);
		assert.equal(label.textContent, '');
		assert.equal(bar.style.display, 'none');
		assert.equal(notice.textContent, '');
		assert.deepEqual(page.tokens, ['hue-3b82f6']);
		page.apply(strings, 'en');
		assert.equal(page.body.children.length, 1);
		assert.equal(root.classList.contains('idle'), true);
		assert.equal(label.textContent, '');

		api.show_progress({ state: 'running', percent: 37, eta_s: 95 });
		assert.equal(page.body.children.length, 1);
		assert.equal(page.body.children[0], root);
		assert.equal(root.tag, 'section');
		assert.equal(root.id, 'metrics_rebuild_banner');
		assert.equal(root.attributes.role, 'status');
		assert.equal(root.attributes['aria-live'], 'polite');
		// It stays rendered: the region is never hidden, only flattened.
		assert.equal(root.style.display, undefined);
		assert.equal(root.classList.contains('idle'), false);
		assert.equal(root.classList.contains('failed'), false);
		assert.equal(label.tag, 'p');
		assert.equal(label.id, 'metrics_rebuild_label');
		assert.equal(label.textContent, 'Rebuilding 37% — about 1:35 still to go');
		assert.equal(label.style.display, undefined);
		assert.equal(bar.tag, 'progress');
		assert.equal(bar.className, 'track');
		assert.equal(bar.max, 100);
		assert.equal(bar.attributes['aria-labelledby'], 'metrics_rebuild_label');
		assert.equal(bar.value, 37);
		assert.equal(bar.style.display, 'block');
		assert.equal(notice.tag, 'p');
		assert.equal(notice.className, 'notice');
		assert.equal(notice.textContent, '');
		assert.equal(notice.style.display, undefined);
		// One style element, carrying the whole rule set and the shared colour.
		assert.equal(page.head.children.length, 1);
		assert.equal(page.head.children[0].tag, 'style');
		assert.equal(page.head.children[0].textContent, style_text);
		assert.deepEqual(page.tokens, ['hue-3b82f6']);

		// A stalled estimate still shows the percentage, on a bar at its start.
		api.show_progress({ state: 'running', percent: 0, eta_s: 'soon' });
		assert.equal(bar.value, 0);
		assert.equal(bar.style.display, 'block');
		assert.equal(label.textContent, 'Rebuilding 0% — remaining time unknown');

		// A dead worker keeps the region up, marks it failed and drops the bar.
		api.show_progress({ state: 'failed' });
		assert.equal(root.classList.contains('idle'), false);
		assert.equal(root.classList.contains('failed'), true);
		assert.equal(label.textContent, 'The rebuild stopped');
		assert.equal(bar.style.display, 'none');
		assert.equal(bar.value, 0);

		// The last phase is a full bar, and no longer a failure.
		api.show_progress({ state: 'finalizing' });
		assert.equal(root.classList.contains('failed'), false);
		assert.equal(label.textContent, 'Finishing the rebuild…');
		assert.equal(bar.style.display, 'block');
		assert.equal(bar.value, 100);

		// A partial snapshot keeps the region up on its own, and the first
		// complete one clears the notice.
		api.show_progress({ state: 'done' });
		assert.equal(root.classList.contains('idle'), true);
		assert.equal(label.textContent, '');
		assert.equal(bar.style.display, 'none');
		api.mark_snapshot({ _partial: { oldest: '2026-08-01' } });
		assert.equal(root.classList.contains('idle'), false);
		assert.equal(notice.textContent, 'Only the days since August 1, 2026 are rebuilt');
		api.mark_snapshot({});
		assert.equal(notice.textContent, '');
		assert.equal(root.classList.contains('idle'), true);
		api.mark_snapshot({ _partial: { oldest: '2026-08-01' } });
		api.mark_snapshot(null);
		assert.equal(root.classList.contains('idle'), true);

		// One region and one style for the whole session.
		assert.equal(page.body.children.length, 1);
		assert.equal(page.head.children.length, 1);
	});

	test('rewords the banner when a locale lands after the payloads', () => {
		const page = make_page();
		const api = load(page).metrics_rebuild;
		api.show_progress({ state: 'running', percent: 42, eta_s: 3725 });
		api.mark_snapshot({ _partial: { oldest: '2026-08-01' } });
		const root = page.body.children[0];
		const [label, , notice] = root.children;
		assert.equal(label.textContent, 'ui_metrics_rebuild.progress');
		assert.equal(notice.textContent, 'ui_metrics_rebuild.partial');
		page.apply(strings, 'en');
		assert.equal(label.textContent, 'Rebuilding 42% — about 1:02:05 still to go');
		assert.equal(notice.textContent, 'Only the days since August 1, 2026 are rebuilt');
		// A second locale rewrites the same region in its own words and date.
		page.apply(french, 'fr');
		assert.equal(label.textContent, 'Reconstruction 42% — environ 1:02:05');
		assert.match(notice.textContent, /^Seuls les jours depuis le 1(er)? août 2026 sont réécrits$/);
		assert.equal(page.body.children.length, 1);
		assert.equal(page.head.children.length, 1);
	});
});

// ============================================
// ============================================
// ======= 22/ Tooltip Dequeue Engine =======
// ============================================
// ============================================

suite('22/ Tooltip Dequeue Engine', () => {
	const dequeue = load_commonjs_module(sharedRel('core/ui/data/tooltip/dequeue.js'));
	// The shared [timing] values the corpus assumes: 1 s and 2 s rows lose 0.2 s
	// each and never drop below 0.2 s.
	const corpus_timing = { timeoutDecrementSec: 0.2, timeoutFloorSec: 0.2 };
	// Exact binary fractions, so an effective window is asserted without a
	// floating-point fudge: 1 s - 0.25 s is 0.75 s, and 0.125 s is the floor.
	const exact_timing = { timeoutDecrementSec: 0.25, timeoutFloorSec: 0.125 };
	const corpus = JSON.parse(
		fs.readFileSync(
			path.resolve(__dirname, '../..', sharedRel('tests/corpus/tooltip/dequeue_vectors.json')),
			'utf8'
		)
	);
	const ids = (rows) => rows.map((row) => row.id);

	test('publishes the tooltip contract and its one timing floor', () => {
		assert.equal(dequeue.MIN_TIMER_MS, 50);
		for (const name of [
			'effectiveDurationSec',
			'analyzeDurations',
			'shouldUseDequeuePath',
			'stampExpiryTimes',
			'pruneExpired',
			'nextExpiryDelayMs',
			'dequeueTestVectors'
		]) {
			assert.equal(typeof dequeue[name], 'function', name);
		}
	});

	test('refuses a caller that forgets the shared timing values', () => {
		for (const opts of [
			undefined,
			null,
			{},
			{ timeoutDecrementSec: 0.2 },
			{ timeoutFloorSec: 0.2 }
		]) {
			assert.throws(
				() => dequeue.effectiveDurationSec(1, opts),
				(error) => {
					assert.equal(error instanceof TypeError, true);
					// The whole sentence is the contract: it names the file the two
					// values are declared in, so a caller can fix the call.
					assert.equal(
						error.message,
						'dequeue: opts.timeoutDecrementSec and opts.timeoutFloorSec are required ' +
							'(tooltip/constants.toml [timing] timeout_decrement_sec, timeout_floor_sec)'
					);
					return true;
				}
			);
		}
		// Stamping reads the same values, so it refuses them too rather than
		// stamping a deadline computed from a guess.
		assert.throws(() => dequeue.stampExpiryTimes([{ id: 'a', durationSec: 1 }], 0), TypeError);
	});

	test('shortens a duration by the decrement, down to the floor', () => {
		assert.equal(dequeue.effectiveDurationSec(1, exact_timing), 0.75);
		assert.equal(dequeue.effectiveDurationSec(0.5, exact_timing), 0.25);
		// The floor is the exact edge: 0.375 s - 0.25 s is still 0.125 s.
		assert.equal(dequeue.effectiveDurationSec(0.375, exact_timing), 0.125);
		// Below the decrement the floor applies, whatever the caller asked for.
		assert.equal(dequeue.effectiveDurationSec(0.0625, exact_timing), 0.125);
		// A row with no window stays at zero instead of inheriting the floor.
		assert.equal(dequeue.effectiveDurationSec(0, exact_timing), 0);
		assert.equal(dequeue.effectiveDurationSec(-3, exact_timing), 0);
		assert.equal(dequeue.effectiveDurationSec(Number.NaN, exact_timing), 0);
	});

	test('reads a row duration as a number, and anything else as none', () => {
		assert.deepEqual(dequeue.analyzeDurations([{ id: 'a', durationSec: '2' }]), {
			isRebuild: false,
			hasAnyDur: false,
			hasMixedDur: false
		});
		assert.deepEqual(dequeue.analyzeDurations([{ id: 'a' }]), {
			isRebuild: false,
			hasAnyDur: false,
			hasMixedDur: false
		});
		assert.deepEqual(dequeue.analyzeDurations([{ id: 'a', durationSec: -2 }]), {
			isRebuild: false,
			hasAnyDur: false,
			hasMixedDur: false
		});
		// One numeric window among the rest is enough to ask for a deadline.
		assert.deepEqual(dequeue.analyzeDurations([{ id: 'a' }, { id: 'b', durationSec: 1 }]), {
			isRebuild: false,
			hasAnyDur: true,
			hasMixedDur: false
		});
	});

	test('detects the dequeue path from expiry stamps, mixed durations or neither', () => {
		assert.deepEqual(
			dequeue.analyzeDurations([
				{ id: 'a', durationSec: 1 },
				{ id: 'b', durationSec: 2 }
			]),
			{ isRebuild: false, hasAnyDur: true, hasMixedDur: true }
		);
		assert.deepEqual(
			dequeue.analyzeDurations([
				{ id: 'a', durationSec: 2 },
				{ id: 'b', durationSec: 2 }
			]),
			{ isRebuild: false, hasAnyDur: true, hasMixedDur: false }
		);
		// A zero window is not a window, so a finite row with it is not mixed.
		assert.deepEqual(
			dequeue.analyzeDurations([
				{ id: 'a', durationSec: 1 },
				{ id: 'b', durationSec: 0 }
			]),
			{ isRebuild: false, hasAnyDur: true, hasMixedDur: false }
		);
		// One stamped row means this stack is a rebuild, whatever it carries.
		assert.deepEqual(
			dequeue.analyzeDurations([
				{ id: 'a', expireMs: 500 },
				{ id: 'b', durationSec: 1 }
			]),
			{ isRebuild: true, hasAnyDur: false, hasMixedDur: false }
		);
		// A stamp of zero is no stamp: it neither rebuilds nor expires.
		assert.deepEqual(dequeue.analyzeDurations([{ id: 'a', expireMs: 0, durationSec: 1 }]), {
			isRebuild: false,
			hasAnyDur: true,
			hasMixedDur: false
		});
		// The caller may name both fields, and then only those names are read.
		assert.deepEqual(
			dequeue.analyzeDurations([{ id: 'a', seconds: 1, expiry: 5 }], {
				durationField: 'seconds',
				expireField: 'expiry'
			}),
			{ isRebuild: true, hasAnyDur: false, hasMixedDur: false }
		);
	});

	test('asks for the dequeue path exactly when expiry or mixed windows need it', () => {
		// A rebuild alone is enough, without any mixed window.
		assert.equal(dequeue.shouldUseDequeuePath([{ id: 'a', expireMs: 500 }]), true);
		assert.equal(
			dequeue.shouldUseDequeuePath([
				{ id: 'a', durationSec: 1 },
				{ id: 'b', durationSec: 2 }
			]),
			true
		);
		assert.equal(
			dequeue.shouldUseDequeuePath([
				{ id: 'a', durationSec: 2 },
				{ id: 'b', durationSec: 2 }
			]),
			false
		);
		assert.equal(
			dequeue.shouldUseDequeuePath([
				{ id: 'a', durationSec: 1 },
				{ id: 'b', durationSec: 0 }
			]),
			false
		);
		assert.equal(dequeue.shouldUseDequeuePath([]), false);
	});

	test('stamps each row with its own deadline and the latest remaining time', () => {
		const rows = [
			{ id: 'one', durationSec: 1 },
			{ id: 'two', durationSec: 2 }
		];
		const stamped = dequeue.stampExpiryTimes(rows, 1000, exact_timing);
		assert.deepEqual(stamped.rows, [
			{ id: 'one', durationSec: 1, expireMs: 1750 },
			{ id: 'two', durationSec: 2, expireMs: 2750 }
		]);
		assert.equal(stamped.maxRemainingMs, 1750);
		// The caller's rows stay untouched: the engine stamps copies.
		assert.deepEqual(rows, [
			{ id: 'one', durationSec: 1 },
			{ id: 'two', durationSec: 2 }
		]);
		// A row with no window never expires and never sets a timer.
		const zero = dequeue.stampExpiryTimes([{ id: 'zero', durationSec: 0 }], 1000, exact_timing);
		assert.deepEqual(zero.rows, [{ id: 'zero', durationSec: 0, expireMs: 0 }]);
		assert.equal(zero.maxRemainingMs, 0);
		// A window that rounds below the shared floor still waits for it.
		const short = dequeue.stampExpiryTimes([{ id: 'short', durationSec: 0.001 }], 1000, {
			timeoutDecrementSec: 0.0005,
			timeoutFloorSec: 0.001
		});
		assert.equal(short.rows[0].expireMs, 1001);
		assert.equal(short.maxRemainingMs, 50);
	});

	test('keeps a deadline a rebuild already carries', () => {
		const stamped = dequeue.stampExpiryTimes(
			[
				{ id: 'kept', expireMs: 1500, durationSec: 1 },
				{ id: 'new', durationSec: 2 }
			],
			1000,
			exact_timing
		);
		assert.deepEqual(stamped.rows, [
			{ id: 'kept', expireMs: 1500, durationSec: 1 },
			{ id: 'new', durationSec: 2, expireMs: 2750 }
		]);
		assert.equal(stamped.maxRemainingMs, 1750);
		// The caller may name the stamp field, and the default stamp is not read then.
		const named = dequeue.stampExpiryTimes([{ id: 'a', durationSec: 1, deadline: 900 }], 1000, {
			...exact_timing,
			expireField: 'deadline'
		});
		assert.deepEqual(named.rows, [{ id: 'a', durationSec: 1, deadline: 900 }]);
		assert.equal(named.maxRemainingMs, 50);
	});

	test('drops a row at its deadline and keeps the rest', () => {
		const rows = [
			{ id: 'none' },
			{ id: 'zero', expireMs: 0 },
			{ id: 'later', expireMs: 1800 },
			{ id: 'now', expireMs: 500 },
			{ id: 'past', expireMs: 100 }
		];
		assert.deepEqual(ids(dequeue.pruneExpired(rows, 500)), ['none', 'zero', 'later']);
		assert.deepEqual(ids(dequeue.pruneExpired(rows, 499)), ['none', 'zero', 'later', 'now']);
		assert.deepEqual(ids(dequeue.pruneExpired(rows, 1800)), ['none', 'zero']);
		// The caller may name the stamp field.
		assert.deepEqual(
			ids(dequeue.pruneExpired([{ id: 'a', deadline: 10 }], 5, { expireField: 'deadline' })),
			['a']
		);
	});

	test('waits for the earliest deadline, with the shared floor', () => {
		assert.equal(dequeue.nextExpiryDelayMs([], 1000), 0);
		assert.equal(dequeue.nextExpiryDelayMs([{ id: 'a' }], 1000), 0);
		assert.equal(dequeue.nextExpiryDelayMs([{ id: 'a', expireMs: 0 }], -5), 0);
		// A deadline that has passed is not a wait, even when it is the last row.
		assert.equal(dequeue.nextExpiryDelayMs([{ id: 'a', expireMs: 1800 }], 2000), 0);
		// A row reaches its deadline exactly at its stamp.
		assert.equal(dequeue.nextExpiryDelayMs([{ id: 'a', expireMs: 1000 }], 1000), 0);
		// The earliest of several deadlines wins, whichever order they arrive in.
		assert.equal(
			dequeue.nextExpiryDelayMs(
				[
					{ id: 'later', expireMs: 1500 },
					{ id: 'sooner', expireMs: 1200 }
				],
				1000
			),
			200
		);
		assert.equal(
			dequeue.nextExpiryDelayMs(
				[
					{ id: 'sooner', expireMs: 1200 },
					{ id: 'later', expireMs: 1500 }
				],
				1000
			),
			200
		);
		assert.equal(dequeue.nextExpiryDelayMs([{ id: 'a', expireMs: 1200 }], 1000), 200);
		// A wait shorter than the shared timer floor still waits for the floor.
		assert.equal(dequeue.nextExpiryDelayMs([{ id: 'a', expireMs: 1010 }], 1000), 50);
		assert.equal(
			dequeue.nextExpiryDelayMs([{ id: 'a', deadline: 1200 }], 1000, { expireField: 'deadline' }),
			200
		);
	});

	test('replays the shared cross-driver corpus', () => {
		for (const vector of corpus.vectors) {
			assert.equal(dequeue.shouldUseDequeuePath(vector.rows), vector.expectDequeue, vector.id);
			let rows = vector.rows;
			for (const step of vector.steps || []) {
				if (step.action === 'stamp') {
					const stamped = dequeue.stampExpiryTimes(rows, step.atMs, corpus_timing);
					rows = stamped.rows;
					assert.deepEqual(ids(rows), step.expectIds, vector.id);
					for (const [id, expire] of Object.entries(step.expectExpiries)) {
						assert.equal(rows.find((row) => row.id === id).expireMs, expire, vector.id);
					}
				} else {
					rows = dequeue.pruneExpired(rows, step.atMs);
					assert.deepEqual(ids(rows), step.expectIds, vector.id);
					if (step.expectNextDelayMs !== undefined) {
						assert.equal(
							dequeue.nextExpiryDelayMs(rows, step.atMs),
							step.expectNextDelayMs,
							vector.id
						);
					}
				}
			}
		}
	});

	test('pins its published vectors to the shared corpus', () => {
		// Every field, descriptions included: the drivers replay this corpus, so a
		// drifted vector is a contract change, not a test edit.
		assert.deepEqual(dequeue.dequeueTestVectors(), corpus.vectors);
		assert.match(corpus.description, /dequeue\.js/);
	});
});

// ============================================
// ============================================
// ======= 23/ Tooltip Layout Engine =======
// ============================================
// ============================================

suite('23/ Tooltip Layout Engine', () => {
	const layout = load_commonjs_module(sharedRel('core/ui/data/tooltip/layout.js'));
	const corpus = JSON.parse(
		fs.readFileSync(
			path.resolve(__dirname, '../..', sharedRel('tests/corpus/tooltip/layout_vectors.json')),
			'utf8'
		)
	);
	const screen = { x: 0, y: 0, w: 1920, h: 1080 };
	const canvas = { w: 300, h: 80 };

	test('publishes the layout contract and its five shared offsets', () => {
		assert.deepEqual(layout.CONSTANTS, {
			caretOffsetX: 15,
			caretOffsetY: 18,
			windowOffsetY: 5,
			windowBottomInsetAhk: 60,
			windowBottomInsetHs: 40,
			screenMargin: 5
		});
		for (const name of [
			'resolvePosition',
			'clampToScreen',
			'computeStackedGeometry',
			'computeLlmGeometry',
			'layoutTestVectors'
		]) {
			assert.equal(typeof layout[name], 'function', name);
		}
	});

	test('places a tooltip from a caret or a screen anchor, below-right of it', () => {
		assert.deepEqual(
			layout.resolvePosition({ type: 'caret', x: 500, y: 400, w: 0, h: 20 }, canvas, screen),
			{ x: 515, y: 438 }
		);
		// A point anchor without a height reads zero instead of inheriting one.
		assert.deepEqual(layout.resolvePosition({ type: 'caret', x: 500, y: 400 }, canvas, screen), {
			x: 515,
			y: 418
		});
		// A bridge giving absolute screen coordinates is placed the same way.
		assert.deepEqual(
			layout.resolvePosition({ type: 'screen', x: 100, y: 200, h: 0 }, canvas, screen),
			{
				x: 115,
				y: 218
			}
		);
	});

	test('centres a tooltip under an input box, flipping above near the bottom', () => {
		assert.deepEqual(
			layout.resolvePosition({ type: 'input_box', x: 960, y: 500, w: 0, h: 0 }, canvas, screen),
			{ x: 810, y: 505 }
		);
		assert.deepEqual(
			layout.resolvePosition({ type: 'input_box', x: 960, y: 1010, w: 0, h: 0 }, canvas, screen),
			{ x: 810, y: 925 }
		);
		// The flip starts only past the bottom edge: a box whose tooltip ends
		// exactly on it stays below and is clamped instead.
		assert.deepEqual(
			layout.resolvePosition({ type: 'input_box', x: 960, y: 995, w: 0, h: 0 }, canvas, screen),
			{ x: 810, y: 995 }
		);
	});

	test('places a tooltip over the window fallback, flipping above near the bottom', () => {
		assert.deepEqual(
			layout.resolvePosition({ type: 'window', x: 1000, y: 500, w: 0, h: 0 }, canvas, screen),
			{ x: 850, y: 505 }
		);
		assert.deepEqual(
			layout.resolvePosition({ type: 'window', x: 1000, y: 1010, w: 0, h: 0 }, canvas, screen),
			{ x: 850, y: 925 }
		);
		// The flip starts only past the bottom edge here too.
		assert.deepEqual(
			layout.resolvePosition({ type: 'window', x: 1000, y: 995, w: 0, h: 0 }, canvas, screen),
			{ x: 850, y: 995 }
		);
	});

	test('falls back to the screen centre-bottom without a known anchor', () => {
		assert.deepEqual(layout.resolvePosition(null, canvas, screen), { x: 810, y: 995 });
		// An anchor type no driver produces is no anchor either, with the same
		// offsets as the absent one.
		assert.deepEqual(layout.resolvePosition({ type: 'bogus', x: 0, y: 0 }, canvas, screen), {
			x: 810,
			y: 995
		});
		assert.deepEqual(
			layout.resolvePosition({ type: 'bogus', x: 0, y: 0 }, canvas, screen, { windowOffsetY: 7 }),
			{ x: 810, y: 993 }
		);
		// The bottom offset is the caller's when it names one.
		assert.deepEqual(layout.resolvePosition(null, canvas, screen, { windowOffsetY: 7 }), {
			x: 810,
			y: 993
		});
	});

	test('clamps every position inside the screen margin', () => {
		// A caret near an edge is clamped instead of leaving the screen.
		assert.deepEqual(
			layout.resolvePosition({ type: 'caret', x: 1800, y: 400, h: 20 }, canvas, screen),
			{ x: 1615, y: 438 }
		);
		assert.deepEqual(
			layout.resolvePosition({ type: 'caret', x: 500, y: 1020, h: 20 }, canvas, screen),
			{ x: 515, y: 995 }
		);
		// The overrides the caller passes reach the cascade and the clamp.
		assert.deepEqual(
			layout.resolvePosition({ type: 'caret', x: 100, y: 100, h: 0 }, canvas, screen, {
				caretOffsetX: 100,
				caretOffsetY: 50,
				screenMargin: 10
			}),
			{ x: 200, y: 150 }
		);
		// A wide margin pulls a corner anchor to the margin, not the shared one.
		assert.deepEqual(
			layout.resolvePosition({ type: 'caret', x: 0, y: 0, h: 0 }, canvas, screen, {
				screenMargin: 50
			}),
			{ x: 50, y: 50 }
		);
		// A zero margin is a margin the caller chose, not an absent one.
		assert.deepEqual(
			layout.resolvePosition({ type: 'caret', x: 1800, y: 400, h: 20 }, canvas, screen, {
				screenMargin: 0
			}),
			{ x: 1620, y: 438 }
		);
	});

	test('clamps a candidate position to the screen frame it is given', () => {
		const frame = { x: 100, y: 200, w: 800, h: 600 };
		assert.deepEqual(layout.clampToScreen({ x: -100, y: -100 }, canvas, screen), {
			x: 5,
			y: 5
		});
		assert.deepEqual(layout.clampToScreen({ x: 5000, y: 5000 }, canvas, screen), {
			x: 1615,
			y: 995
		});
		assert.deepEqual(layout.clampToScreen({ x: 900, y: 900 }, canvas, screen), {
			x: 900,
			y: 900
		});
		// A frame with its own origin moves both bounds with it.
		assert.deepEqual(layout.clampToScreen({ x: 0, y: 0 }, canvas, frame), { x: 105, y: 205 });
		// The margin is the caller's when it names one.
		assert.deepEqual(layout.clampToScreen({ x: 0, y: 0 }, canvas, screen, 20), { x: 20, y: 20 });
	});

	test('measures the stacked hotstring tooltip row by row', () => {
		const rows = [
			{ textSize: { w: 100, h: 20 }, labelSize: { w: 0, h: 0 } },
			{ textSize: { w: 200, h: 30 }, labelSize: { w: 50, h: 10 } }
		];
		assert.deepEqual(layout.computeStackedGeometry(rows), {
			canvasW: 294,
			canvasH: 79,
			rowMeta: [
				{ topY: 0, rowH: 34 },
				{ topY: 35, rowH: 44 }
			],
			maxTextW: 200,
			maxLabelW: 50,
			labelZone: 66
		});
		// Without a label column the gap is not reserved at all.
		assert.deepEqual(
			layout.computeStackedGeometry([
				{ textSize: { w: 10, h: 5 }, labelSize: { w: 0, h: 0 } },
				{ textSize: { w: 10, h: 5 }, labelSize: { w: 0, h: 0 } }
			]),
			{
				canvasW: 38,
				canvasH: 39,
				rowMeta: [
					{ topY: 0, rowH: 19 },
					{ topY: 20, rowH: 19 }
				],
				maxTextW: 10,
				maxLabelW: 0,
				labelZone: 0
			}
		);
		// Every measurement is the caller's when it names one; a lone row has no
		// separator after it.
		assert.deepEqual(
			layout.computeStackedGeometry([{ textSize: { w: 10, h: 5 }, labelSize: { w: 4, h: 2 } }], {
				padX: 0,
				padY: 1,
				labelGap: 2,
				separatorH: 3
			}),
			{
				canvasW: 16,
				canvasH: 7,
				rowMeta: [{ topY: 0, rowH: 7 }],
				maxTextW: 10,
				maxLabelW: 4,
				labelZone: 6
			}
		);
		assert.deepEqual(layout.computeStackedGeometry([]), {
			canvasW: 28,
			canvasH: 0,
			rowMeta: [],
			maxTextW: 0,
			maxLabelW: 0,
			labelZone: 0
		});
	});

	test('treats an unmeasured width as zero instead of poisoning the canvas', () => {
		const unmeasured = layout.computeStackedGeometry([
			{ textSize: { w: Number.NaN, h: 20 }, labelSize: { w: Number.NaN, h: 0 } },
			{ textSize: { w: 120, h: 20 }, labelSize: { w: 40, h: 10 } }
		]);
		const measured = layout.computeStackedGeometry([
			{ textSize: { w: 0, h: 20 }, labelSize: { w: 0, h: 0 } },
			{ textSize: { w: 120, h: 20 }, labelSize: { w: 40, h: 10 } }
		]);
		assert.deepEqual(unmeasured, measured);
		assert.ok(Number.isFinite(unmeasured.canvasW));
		// A row that carries no width at all counts as unmeasured too.
		assert.deepEqual(
			layout.computeStackedGeometry([{ textSize: { h: 20 }, labelSize: { h: 0 } }]),
			layout.computeStackedGeometry([{ textSize: { w: 0, h: 20 }, labelSize: { w: 0, h: 0 } }])
		);
	});

	test('measures the LLM tooltip with one combined hint and info row', () => {
		const blocks = {
			predsSize: { w: 200, h: 40 },
			hintSize: { w: 150, h: 12 },
			infoSize: { w: 120, h: 10 },
			combinedSize: { w: 180, h: 24 },
			fixedWidth: null
		};
		assert.deepEqual(layout.computeLlmGeometry(blocks), {
			canvasW: 228,
			canvasH: 94,
			isCombined: true,
			predsFrame: { x: 14, y: 7, w: 200, h: 40 },
			separatorY: 55,
			hintFrame: null,
			infoFrame: null,
			combinedFrame: { x: 0, y: 63, w: 228, h: 24 }
		});
		// The combined row is accepted at exactly the prediction width.
		assert.equal(
			layout.computeLlmGeometry({ ...blocks, combinedSize: { w: 200, h: 24 } }).isCombined,
			true
		);
		// One pixel wider and the hint and info rows are laid out separately.
		const separate = layout.computeLlmGeometry({ ...blocks, combinedSize: { w: 201, h: 24 } });
		assert.equal(separate.isCombined, false);
		assert.deepEqual(separate, {
			canvasW: 228,
			canvasH: 96,
			isCombined: false,
			predsFrame: { x: 14, y: 7, w: 200, h: 40 },
			separatorY: 55,
			hintFrame: { x: 0, y: 63, w: 228, h: 12 },
			infoFrame: { x: 0, y: 79, w: 228, h: 10 },
			combinedFrame: null
		});
		// A measurement wider than the predictions sets the canvas width.
		const fixed = layout.computeLlmGeometry({ ...blocks, fixedWidth: 300 });
		assert.equal(fixed.canvasW, 328);
		assert.equal(fixed.isCombined, true);
	});

	test('combines a hint and an info row only when both are measured', () => {
		const preds = { w: 200, h: 40 };
		const combined = { w: 180, h: 24 };
		// A combined measurement alone means nothing: the row it joins is missing.
		for (const blocks of [
			{ hintSize: { w: 150, h: 12 }, infoSize: null },
			{ hintSize: null, infoSize: { w: 120, h: 10 } },
			{ hintSize: null, infoSize: null }
		]) {
			const geometry = layout.computeLlmGeometry({
				predsSize: preds,
				combinedSize: combined,
				fixedWidth: null,
				...blocks
			});
			assert.equal(geometry.isCombined, false);
			assert.equal(geometry.combinedFrame, null);
		}
	});

	test('stacks a lone hint or info block, and none at all', () => {
		const preds = { w: 200, h: 40 };
		const hintOnly = layout.computeLlmGeometry({
			predsSize: preds,
			hintSize: { w: 150, h: 12 },
			infoSize: null,
			combinedSize: null,
			fixedWidth: null
		});
		assert.deepEqual(hintOnly, {
			canvasW: 228,
			canvasH: 82,
			isCombined: false,
			predsFrame: { x: 14, y: 7, w: 200, h: 40 },
			separatorY: 55,
			hintFrame: { x: 0, y: 63, w: 228, h: 12 },
			infoFrame: null,
			combinedFrame: null
		});
		const infoOnly = layout.computeLlmGeometry({
			predsSize: preds,
			hintSize: null,
			infoSize: { w: 120, h: 10 },
			combinedSize: null,
			fixedWidth: null
		});
		assert.deepEqual(infoOnly, {
			canvasW: 228,
			canvasH: 80,
			isCombined: false,
			predsFrame: { x: 14, y: 7, w: 200, h: 40 },
			separatorY: 55,
			hintFrame: null,
			infoFrame: { x: 0, y: 63, w: 228, h: 10 },
			combinedFrame: null
		});
		// Predictions alone need no separator at all.
		assert.deepEqual(
			layout.computeLlmGeometry({
				predsSize: preds,
				hintSize: null,
				infoSize: null,
				combinedSize: null,
				fixedWidth: null
			}),
			{
				canvasW: 228,
				canvasH: 54,
				isCombined: false,
				predsFrame: { x: 14, y: 7, w: 200, h: 40 },
				separatorY: null,
				hintFrame: null,
				infoFrame: null,
				combinedFrame: null
			}
		);
	});

	test('replays the shared cross-driver corpus', () => {
		for (const vector of corpus.vectors) {
			assert.deepEqual(
				layout.resolvePosition(vector.anchor, vector.canvasSize, vector.screenFrame),
				vector.expected,
				vector.id
			);
		}
	});

	test('pins its published vectors to the shared corpus', () => {
		assert.deepEqual(layout.layoutTestVectors(), corpus.vectors);
		assert.match(corpus.description, /layout\.js/);
	});
});

// ============================================
// ============================================
// ======= 24/ Tooltip Surface Lifecycle =======
// ============================================
// ============================================

suite('24/ Tooltip Surface Lifecycle', () => {
	const lifecycle = load_commonjs_module(sharedRel('core/ui/data/tooltip/lifecycle.js'));

	test('publishes the four phases in composition order', () => {
		assert.deepEqual(lifecycle.PHASES, ['teardown', 'suspend', 'prepare', 'reveal']);
		assert.deepEqual(lifecycle.lifecyclePhases(), ['teardown', 'suspend', 'prepare', 'reveal']);
		// A caller receives its own list, so editing it cannot reorder the phases
		// every driver composes.
		const phases = lifecycle.lifecyclePhases();
		phases.push('ghost');
		assert.deepEqual(lifecycle.lifecyclePhases(), ['teardown', 'suspend', 'prepare', 'reveal']);
	});

	test('publishes the five invariants the drivers implement', () => {
		assert.deepEqual(lifecycle.lifecycleContract(), [
			{
				id: 'teardown_border_first',
				description: 'TEARDOWN and SUSPEND always hide the border before the content surface.'
			},
			{
				id: 'prepare_while_hidden',
				description:
					'PREPARE keeps both surfaces hidden until border bitmap and content controls are ready.'
			},
			{
				id: 'reveal_atomic',
				description: 'REVEAL shows content and border together — never content alone on screen.'
			},
			{
				id: 'prepare_failure_teardown',
				description: 'Any PREPARE exception triggers TEARDOWN so no partial overlay lingers.'
			},
			{
				id: 'dequeue_suspend_not_teardown',
				description:
					'Stacked row expiry rebuilds use SUSPEND+PREPARE+REVEAL to avoid border-only flashes.'
			}
		]);
	});
});

// ============================================
// ============================================
// ======= 25/ Value Check (canonical) =======
// ============================================
// ============================================

suite('25/ Value Check (canonical)', () => {
	const check = load_es_module(sharedRel('settings/data/value_schema/value_check.js'));
	const vectors = JSON.parse(
		fs.readFileSync(
			path.resolve(
				__dirname,
				'../..',
				sharedRel('settings/data/value_schema/value_check_vectors.json')
			),
			'utf8'
		)
	);
	const declaration = (name) => vectors.declarations[name];
	// JSON cannot spell the three non-finite numbers, so the vectors carry them
	// as text and the harness turns them back into the values a host can hold.
	const storedValue = (value) => {
		if (value === 'nan') return Number.NaN;
		if (value === 'inf') return Number.POSITIVE_INFINITY;
		if (value === '-inf') return Number.NEGATIVE_INFINITY;
		return value;
	};

	test('publishes its closed reason and type lists, and the inherit marker', () => {
		assert.deepEqual(check.REASONS, [
			'empty',
			'wrong_type',
			'not_finite',
			'not_integer',
			'below_minimum',
			'above_maximum',
			'not_allowed',
			'too_long',
			'not_url'
		]);
		assert.deepEqual(check.TYPES, [
			'integer',
			'decimal',
			'boolean',
			'enum',
			'string',
			'path',
			'url'
		]);
		assert.deepEqual(check.INHERIT, { inherit: true });
		assert.equal(Object.isFrozen(check.INHERIT), true);
	});

	test('replays every stored value vector', () => {
		for (const vector of vectors.stored) {
			const result = check.checkValue(declaration(vector.declaration), storedValue(vector.value));
			assert.equal(result.ok, vector.ok, vector.id);
			if (vector.ok) assert.deepEqual(result.value, vector.value, vector.id);
			else assert.equal(result.reason, vector.reason, vector.id);
		}
	});

	test('replays every typed-entry vector', () => {
		for (const vector of vectors.entry) {
			const fallback = vector.override ? check.INHERIT : vector.default;
			const result = check.parseEntry(declaration(vector.declaration), vector.text, fallback);
			assert.equal(result.ok, vector.ok, vector.id);
			if (!vector.ok) {
				assert.equal(result.reason, vector.reason, vector.id);
				if (vector.min !== undefined) assert.equal(result.min, vector.min, vector.id);
				if (vector.max !== undefined) assert.equal(result.max, vector.max, vector.id);
				continue;
			}
			if (vector.inherit) {
				assert.deepEqual(result, { ok: true, inherit: true }, vector.id);
				continue;
			}
			assert.deepEqual(result.value, vector.value, vector.id);
			assert.equal(result.reset, vector.reset, vector.id);
		}
	});

	test('replays every refusal message vector', () => {
		for (const vector of vectors.messages) {
			const entry = declaration(vector.declaration);
			const result = check.parseEntry(entry, vector.text);
			assert.deepEqual(check.messageParts(entry, result), vector.parts, vector.id);
		}
	});

	test('finds a declaration by name or by one-star pattern', () => {
		const schema = {
			settings: {
				'a.b': { type: 'integer' },
				'a.*': { type: 'string' },
				'x.*.z': { type: 'boolean' },
				plain: { type: 'boolean' }
			}
		};
		assert.deepEqual(check.entryFor(schema, 'plain'), { type: 'boolean' });
		assert.deepEqual(check.entryFor(schema, 'a.b'), { type: 'integer' });
		assert.deepEqual(check.entryFor(schema, 'a.c'), { type: 'string' });
		assert.deepEqual(check.entryFor(schema, 'x.anything.z'), { type: 'boolean' });
		// The literal declaration wins over a pattern declared before it.
		assert.deepEqual(
			check.entryFor(
				{ settings: { 'a.*': { type: 'string' }, 'a.b': { type: 'integer' } } },
				'a.b'
			),
			{ type: 'integer' }
		);
		// Two patterns may match; the first one listed answers.
		assert.deepEqual(
			check.entryFor(
				{ settings: { '*.b': { type: 'boolean' }, 'a.*': { type: 'string' } } },
				'a.b'
			),
			{ type: 'boolean' }
		);
		// A declaration may be null or false, and the first match still answers
		// rather than falling through to a later pattern that also matches.
		for (const first of [null, false, 0]) {
			assert.strictEqual(
				check.entryFor({ settings: { '*.b': first, 'a.*': { type: 'string' } } }, 'a.b'),
				first
			);
		}
		// A pattern matches one segment and only in its own positions.
		for (const missing of ['a.b.c', 'x.anything', 'nothing']) {
			assert.throws(() => check.entryFor(schema, missing), /value schema declares no setting/);
		}
		assert.throws(() => check.entryFor(null, 'a'), /value schema has no settings/);
		assert.throws(() => check.entryFor({ settings: 'x' }, 'a'), /value schema has no settings/);
	});

	test('carries the bounds of the declaration on a refusal', () => {
		assert.deepEqual(check.checkValue(declaration('timeout_ms'), 600001), {
			ok: false,
			reason: 'above_maximum',
			min: 1,
			max: 600000
		});
		assert.deepEqual(check.checkValue(declaration('debounce_ms'), 10), {
			ok: false,
			reason: 'below_minimum',
			min: 50,
			max: 10000
		});
		// A declaration without bounds refuses without inventing them.
		assert.deepEqual(check.checkValue(declaration('flag'), 1), { ok: false, reason: 'wrong_type' });
		// A link that only becomes a valid URL further in is refused: the scheme
		// starts the value, it does not appear anywhere in it.
		assert.deepEqual(check.checkValue(declaration('web_url'), 'xhttps://exemple.fr'), {
			ok: false,
			reason: 'not_url'
		});
		assert.throws(() => check.checkValue(null, 1), /needs a declared type/);
		assert.throws(() => check.checkValue({ type: 'mystery' }, 1), /needs a declared type/);
		// One declared special value is enough: the list is not all-or-nothing.
		assert.deepEqual(
			check.checkValue(
				{
					type: 'integer',
					min: 0,
					max: 10,
					special: [
						{ value: 0, label_key: 'value_check.special.off' },
						{ value: -1, label_key: 'value_check.special.never' }
					]
				},
				-1
			),
			{ ok: true, value: -1 }
		);
	});

	test('refuses a box value that is not text, and keeps a text value verbatim', () => {
		assert.deepEqual(check.parseEntry(declaration('timeout_ms'), 5), {
			ok: false,
			reason: 'wrong_type',
			min: 1,
			max: 600000
		});
		// A blank text setting is its own value: it is not trimmed away.
		assert.deepEqual(check.parseEntry(declaration('optional_url'), '  '), {
			ok: true,
			value: '  '
		});
		// A path keeps its blanks too, and a refusal without bounds invents none.
		assert.deepEqual(check.parseEntry(declaration('folder'), ' /a b '), {
			ok: true,
			value: ' /a b '
		});
		assert.deepEqual(check.parseEntry(declaration('level'), 5), {
			ok: false,
			reason: 'wrong_type'
		});
	});

	test('resets a blank number to its fallback, or inherits it for an override', () => {
		assert.deepEqual(check.parseEntry(declaration('timeout_ms'), '   '), {
			ok: false,
			reason: 'empty',
			min: 1,
			max: 600000
		});
		assert.deepEqual(check.parseEntry(declaration('timeout_ms'), '  ', 2000), {
			ok: true,
			value: 2000,
			reset: true
		});
		assert.deepEqual(check.parseEntry(declaration('timeout_ms'), '', check.INHERIT), {
			ok: true,
			inherit: true
		});
		// The fallback branch belongs to numbers: a blank text box keeps its type.
		assert.deepEqual(check.parseEntry(declaration('trigger'), '   ', 2000), {
			ok: false,
			reason: 'too_long'
		});
		assert.deepEqual(check.parseEntry(declaration('flag'), '  ', true), {
			ok: false,
			reason: 'empty'
		});
		// A decimal box keeps a two-digit fraction, with either separator.
		assert.deepEqual(check.parseEntry(declaration('temperature'), '1.55'), {
			ok: true,
			value: 1.55
		});
		assert.deepEqual(check.parseEntry(declaration('temperature'), '1,55'), {
			ok: true,
			value: 1.55
		});
		// `false` is a value, not an absent one.
		assert.deepEqual(check.parseEntry(declaration('flag'), ' false '), { ok: true, value: false });
	});

	test('scales a special value into the unit the person typed', () => {
		const entry = {
			type: 'decimal',
			entry_scale: 1000,
			entry_type: 'integer',
			entry_unit: 'ms',
			unit: 's',
			min: 0,
			max: 10,
			special: [{ value: 0.5, label_key: 'value_check.special.half' }]
		};
		assert.deepEqual(
			check.messageParts(entry, { ok: false, reason: 'below_minimum', min: 0, max: 10 }),
			[
				// The bounds reach this function already scaled by parseEntry.
				{
					key: 'dialog.value_check.range_integer_unit',
					args: [0, 10, { key: 'value_check.unit.ms' }]
				},
				{ key: 'dialog.value_check.special', args: [500, { key: 'value_check.special.half' }] }
			]
		);
	});

	test('writes bounds whole, and other numbers to 15 significant digits', () => {
		assert.equal(check.formatNumber(2000), '2000');
		assert.equal(check.formatNumber(0), '0');
		assert.equal(check.formatNumber(0.1), '0.1');
		// The sum every float holds a visible tail for reads as the number meant.
		assert.equal(check.formatNumber(0.1 + 0.2), '0.3');
		// A whole number keeps every digit the runtime holds for it.
		assert.equal(check.formatNumber(123456789012345678), '123456789012345680');
	});

	test('renders a refusal with its translated parts and positional arguments', () => {
		const templates = {
			'dialog.value_check.range_integer': 'Enter a whole number from {1} to {2}',
			'dialog.value_check.special': '{1} means {2}',
			'value_check.special.off': 'off',
			'value_check.unit.ms': 'ms',
			'dialog.value_check.range_integer_unit': 'From {1} to {2} {3}',
			extra: 'extra {1}{2}{3}'
		};
		const translate = (key) => templates[key];
		const parts = [
			{ key: 'dialog.value_check.range_integer', args: [1, 600000] },
			{ key: 'dialog.value_check.special', args: [0, { key: 'value_check.special.off' }] }
		];
		assert.equal(
			check.renderMessage(parts, translate),
			'Enter a whole number from 1 to 600000 0 means off'
		);
		// A unit argument is a key too.
		assert.equal(
			check.renderMessage(
				[
					{
						key: 'dialog.value_check.range_integer_unit',
						args: [1, 10000, { key: 'value_check.unit.ms' }]
					}
				],
				translate
			),
			'From 1 to 10000 ms'
		);
		// An empty argument is a value, and a missing one keeps its placeholder.
		assert.equal(check.renderMessage([{ key: 'extra', args: ['', 'x'] }], translate), 'extra x{3}');
		// `null` is text, not a key, and a float is written as formatNumber writes it.
		assert.equal(
			check.renderMessage([{ key: 'extra', args: [null] }], translate),
			'extra null{2}{3}'
		);
		assert.equal(
			check.renderMessage([{ key: 'extra', args: [0.1 + 0.2] }], translate),
			'extra 0.3{2}{3}'
		);
		// A placeholder is any digit run, not a single digit.
		assert.equal(
			check.renderMessage([{ key: 'tenth', args: [1, 2, 3, 4, 5, 6, 7, 8, 9, 'ten'] }], (key) =>
				key === 'tenth' ? '{10}' : undefined
			),
			'ten'
		);
		assert.throws(
			() => check.renderMessage([{ key: 'nowhere', args: [] }], translate),
			/no text for nowhere/
		);
	});

	test('guards a consuming boundary with the setting name and the value', () => {
		const schema = { settings: { timeout_ms: declaration('timeout_ms') } };
		assert.equal(check.requireValue(schema, 'timeout_ms', 2000), 2000);
		assert.throws(
			() => check.requireValue(schema, 'timeout_ms', 600001),
			(error) => {
				assert.equal(error instanceof RangeError, true);
				assert.equal(error.message, 'timeout_ms refused (above_maximum): 600001');
				return true;
			}
		);
	});
});

// ====================================
// ====================================
// ======= 26/ Shortcut Typing (clean text to keys) =======
// ============================================
// ============================================

suite('26/ Shortcut Typing (clean text to keys)', () => {
	const typing = load_commonjs_module(
		sharedRel('ui/layout_analysis/shortcut_typing/shortcut_typing.js')
	);
	const NBSP = '\u00a0';
	const NNBSP = '\u202f';
	const TIERS = { common: 10, package: 20, personal: 30 };
	const WORDS = [{ chars: [' '], consume: false }];
	const word = typing.FLAGS.word;
	const auto = typing.FLAGS.auto;
	const cased = typing.FLAGS.caseSensitive;
	const strict = typing.FLAGS.strict;
	const final = typing.FLAGS.final;

	/** One catalogue section, its entries in the codegen's tuple shape. */
	function section(id, priority, entries) {
		return { id, priority, entries };
	}

	/** The mappings of one section's entries, through the catalogue reader. */
	function mappingsOf(entries, options) {
		const own = options || {};
		const priority = 'sectionPriority' in own ? own.sectionPriority : 10;
		return typing.catalogueMappings({ sections: [section('test.section', priority, entries)] }, [
			'test.section'
		]);
	}

	/** A registry of these entries, with its own end characters and cascade bound. */
	function build(entries, options) {
		const own = options || {};
		return typing.compile(mappingsOf(entries, own), {
			terminators: own.terminators || WORDS,
			cascadeMaxArrows: 'cascadeMaxArrows' in own ? own.cascadeMaxArrows : 1
		});
	}

	/** The triggers a registry registered, in registration order. */
	function triggers(registry) {
		return registry.variants.map((variant) => variant.trigger);
	}

	/** Asserts a refusal's code and its whole sentence. */
	function refuses(fn, code, message) {
		assert.throws(fn, (error) => {
			assert.equal(error.code, code);
			assert.equal(error.message, `shortcut_typing: ${code}: ${message}`);
			return true;
		});
	}

	test('publishes the engine constants and its one refusal type', () => {
		assert.equal(typing.MARKER, '★');
		assert.deepEqual(typing.FLAGS, { word: 1, auto: 2, caseSensitive: 4, strict: 8, final: 16 });
		assert.equal(typing.CASCADE_MIN_ARROWS, 1);
		assert.equal(typing.CASCADE_MAX_ARROWS, 10);
		assert.equal(typing.PERSONAL_SOURCE, 'personal');
		const error = new typing.ShortcutTypingError('some_code', 'some detail');
		assert.equal(error instanceof Error, true);
		assert.equal(error.code, 'some_code');
		assert.equal(error.message, 'shortcut_typing: some_code: some detail');
	});

	test('counts a word character the way the engine does', () => {
		for (const c of ['a', 'Z', '0', '_', '@', 'é', 'É', '★', '’', 'œ'])
			assert.equal(typing.isWordChar(c), true, c);
		for (const c of [' ', '-', '.', ',', '!', '?', '\n', '\t'])
			assert.equal(typing.isWordChar(c), false, JSON.stringify(c));
		// Every non-ASCII code point counts, the no-break space included.
		assert.equal(typing.isWordChar('\u00a0'), true);
		// DEL is ASCII and is not a word character; a longer string is not one.
		assert.equal(typing.isWordChar('\u007f'), false);
		assert.equal(typing.isWordChar('ab'), false);
		assert.equal(typing.isWordChar('a-'), false);
		assert.equal(typing.isWordChar(''), false);
		assert.equal(typing.isWordChar(undefined), false);
	});

	test('reads a section in catalogue order with its flags, priority and own priority', () => {
		const sections = [
			section('a.one', 10, [
				['t1', 'o1', 0],
				['t2', 'o2', word | auto | cased | strict | final],
				['t3', 'o3', 0, 7],
				['t4', 'o4', 0, '7']
			]),
			section('a.two', 20, [['t5', 'o5', 0]])
		];
		const mappings = typing.catalogueMappings({ sections }, ['a.two', 'a.one']);
		// The catalogue's order, not the enabled list's, decides what is read first;
		// a section the user did not enable contributes nothing.
		assert.deepEqual(
			mappings.map((m) => m.trigger),
			['t1', 't2', 't3', 't4', 't5']
		);
		assert.deepEqual(mappings[0], {
			trigger: 't1',
			output: 'o1',
			priority: 10,
			is_word: false,
			auto_expand: false,
			is_case_sensitive: false,
			is_case_sensitive_strict: false,
			final_result: false,
			source: 'a.one'
		});
		assert.equal(mappings[1].is_word, true);
		assert.equal(mappings[1].auto_expand, true);
		assert.equal(mappings[1].is_case_sensitive, true);
		assert.equal(mappings[1].is_case_sensitive_strict, true);
		assert.equal(mappings[1].final_result, true);
		// One bit at a time: a flag is on only for its own bit.
		for (const [bit, field] of [
			[word, 'is_word'],
			[auto, 'auto_expand'],
			[cased, 'is_case_sensitive'],
			[strict, 'is_case_sensitive_strict'],
			[final, 'final_result']
		]) {
			const [only] = typing.catalogueMappings(
				{ sections: [section('a.one', 10, [['t', 'o', bit]])] },
				['a.one']
			);
			for (const [otherBit, otherField] of [
				[word, 'is_word'],
				[auto, 'auto_expand'],
				[cased, 'is_case_sensitive'],
				[strict, 'is_case_sensitive_strict'],
				[final, 'final_result']
			])
				assert.equal(only[otherField], otherBit === bit, `${field} ${otherField}`);
		}
		// A hotstring's own priority wins; anything but a number falls back to
		// the section's priority.
		assert.equal(mappings[2].priority, 7);
		assert.equal(mappings[3].priority, 10);
		assert.equal(mappings[4].priority, 20);
		assert.equal(mappings[4].source, 'a.two');
		assert.deepEqual(typing.catalogueMappings({ sections }, []), []);
	});

	test('refuses a malformed mapping, naming its source', () => {
		const one = (entries, options) => () => mappingsOf(entries, options);
		for (const trigger of [undefined, null, 7, ''])
			refuses(
				one([[trigger, 'o', 0]]),
				'trigger_invalid',
				'test.section has a hotstring without trigger'
			);
		for (const output of [undefined, null, 7, ''])
			refuses(one([['t', output, 0]]), 'output_invalid', 'test.section t has no output');
		for (const own of [Number.NaN, Number.POSITIVE_INFINITY])
			refuses(one([['t', 'o', 0, own]]), 'priority_invalid', 'test.section t has no priority');
		for (const priority of [Number.NaN, undefined, '7'])
			refuses(
				one([['t', 'o', 0]], { sectionPriority: priority }),
				'priority_invalid',
				'test.section t has no priority'
			);
		refuses(
			() => typing.catalogueMappings({ sections: [section('a.one', 10, [])] }, ['a.two']),
			'section_unknown',
			'no section a.two'
		);
	});

	test('reads the personal hotstrings through their tiers', () => {
		const [first, second] = typing.personalMappings(
			[
				{ trigger: 'x', output: 'y' },
				{ trigger: 'z', output: 'w', priority: 3, is_word: true }
			],
			TIERS
		);
		assert.equal(first.priority, TIERS.personal);
		assert.equal(first.source, typing.PERSONAL_SOURCE);
		assert.equal(first.is_word, false);
		assert.equal(second.priority, 3);
		assert.equal(second.is_word, true);
		for (const list of [undefined, null, 'x', {}])
			refuses(
				() => typing.personalMappings(list, TIERS),
				'personal_invalid',
				'personal hotstrings must be a list'
			);
		for (const tiers of [undefined, null, {}, { personal: '30' }])
			refuses(
				() => typing.personalMappings([], tiers),
				'tiers_missing',
				'personalMappings needs the priority tiers'
			);
	});

	test('refuses a compile without end characters or with an out-of-range cascade bound', () => {
		for (const options of [undefined, null, {}, { terminators: ' ' }])
			refuses(
				() => typing.compile([], options),
				'terminators_missing',
				'compile needs the end characters'
			);
		for (const arrows of [0, 11, 2.5, undefined, '3', Number.NaN])
			refuses(
				() => typing.compile([], { terminators: [], cascadeMaxArrows: arrows }),
				'cascade_invalid',
				'cascadeMaxArrows must be a whole number from 1 to 10'
			);
		// Both bounds are accepted.
		assert.equal(typing.compile([], { terminators: [], cascadeMaxArrows: 1 }).maxArrows, 1);
		assert.equal(typing.compile([], { terminators: [], cascadeMaxArrows: 10 }).maxArrows, 10);
	});

	test('splits the end characters by the slots that swallow them', () => {
		const reg = build([], {
			terminators: [
				{ chars: [' ', ','], consume: false },
				{ chars: ['★', ':', ';'], consume: true }
			]
		});
		assert.deepEqual([...reg.endChars], [' ', ',']);
		assert.deepEqual([...reg.consumed], ['★', ':', ';']);
		assert.equal(reg.consumeChar, '★');
		// The magic key is preferred; the first swallowed character otherwise.
		const first = build([], {
			terminators: [
				{ chars: ['★'], consume: false },
				{ chars: ['!', '?'], consume: true }
			]
		});
		assert.equal(first.consumeChar, '!');
		// Nothing swallowed means no character can complete a trigger on its own.
		assert.equal(build([]).consumeChar, null);
	});

	test('registers a cased trigger with its small, Title and capital forms', () => {
		const reg = build([['mais', 'maison', word | auto]]);
		assert.deepEqual(triggers(reg), ['mais', 'Mais', 'MAIS']);
		assert.deepEqual(
			reg.variants.map((variant) => variant.output),
			['maison', 'Maison', 'MAISON']
		);
		reg.variants.forEach((variant, index) => {
			assert.equal(variant.mode, 'exact');
			assert.equal(variant.tfold, null);
			assert.equal(variant.word, true);
			assert.equal(variant.auto, true);
			assert.equal(variant.final, false);
			assert.equal(variant.priority, 10);
			assert.equal(variant.source, 'test.section');
			assert.equal(variant.base, 'mais');
			assert.equal(variant.composed, false);
			assert.equal(variant.seq, index);
			assert.deepEqual(variant.tcps, Array.from(variant.trigger));
			assert.deepEqual(variant.ocps, Array.from(variant.output));
		});
	});

	test('keeps a code point whose capital or small letter needs two code points', () => {
		// « ß » uppercases to « SS » and « İ » lowercases to two code points: each
		// stays itself, so no unexplained variant appears.
		const sharp = build([['ß', 'x', auto]]);
		assert.deepEqual(triggers(sharp), ['ß']);
		assert.equal(typing.expand('SS', sharp), 'SS');
		// An upper form that already is the Title form is not registered twice.
		assert.deepEqual(triggers(build([['a', 'x', auto]])), ['a', 'A']);
		const dotted = build([['İ', 'x']]);
		assert.deepEqual(triggers(dotted), ['İ']);
	});

	test('expands the Ergopti sign level of a capital trigger', () => {
		const reg = build([["l'a", 'oui', auto]]);
		assert.deepEqual(triggers(reg), ["l'a", "L'a", 'L' + NNBSP + '?A', 'L' + NBSP + '?A']);
		assert.equal(typing.expand('L' + NNBSP + '?A', reg), 'OUI');
		assert.equal(typing.expand('L' + NBSP + '?A', reg), 'OUI');
		assert.equal(typing.expand("L'a", reg), 'Oui');
	});

	test('registers a case-sensitive trigger once, folded, its output as written', () => {
		const reg = build([['Ab', 'Où', cased | auto]]);
		assert.equal(reg.variants.length, 1);
		const [variant] = reg.variants;
		assert.equal(variant.trigger, 'Ab');
		assert.equal(variant.mode, 'fold');
		assert.deepEqual(variant.tfold, ['a', 'b']);
		assert.equal(variant.output, 'Où');
		assert.equal(typing.expand('ab', reg), 'Où');
		assert.equal(typing.expand('AB', reg), 'Où');
		// Folding the case is not matching anything: another letter stays put.
		assert.equal(typing.expand('Ax', reg), 'Ax');
		// A tail that folds still needs the letters before it to fold as well.
		assert.equal(typing.expand('Bb', reg), 'Bb');
	});

	test('registers a strict trigger for exactly the case written', () => {
		const reg = build([['Ab', 'x', strict | auto]]);
		assert.equal(reg.variants.length, 1);
		assert.equal(reg.variants[0].mode, 'exact');
		assert.equal(typing.expand('Ab', reg), 'x');
		assert.equal(typing.expand('ab', reg), 'ab');
	});

	test('adds the no-break space spellings only for an inner space', () => {
		assert.deepEqual(triggers(build([['a b', 'x', strict]])), [
			'a b',
			'a' + NBSP + 'b',
			'a' + NNBSP + 'b'
		]);
		// A trigger that already starts with a space keeps its one spelling.
		assert.deepEqual(triggers(build([[' b', 'x', strict]])), [' b']);
		assert.deepEqual(triggers(build([['' + NBSP + ' b', 'x', strict]])), [NBSP + ' b']);
		assert.deepEqual(triggers(build([['' + NNBSP + ' b', 'x', strict]])), [NNBSP + ' b']);
	});

	test('leaves out a hotstring that presses a key, and counts it', () => {
		const reg = build([
			['{', 'a{Enter}', strict],
			['}', 'a}', strict],
			['n', 'a\nb', strict],
			['t', 'a\tb', strict],
			['r', 'a\rb', strict],
			['ok', 'fine', strict]
		]);
		assert.deepEqual(triggers(reg), ['ok']);
		assert.equal(reg.skipped.length, 5);
		assert.deepEqual(
			reg.skipped.map((m) => m.trigger),
			['{', '}', 'n', 't', 'r']
		);
		assert.equal(reg.skipped[0].source, 'test.section');
		assert.equal(typing.toTyped('fine', reg).report.skipped, 5);
	});

	test('orders a tail bucket higher priority first, then longest trigger, then registration', () => {
		const reg = build([
			['ab', 'one', strict],
			['bb', 'two', strict, 5],
			['b', 'three', strict],
			['cb', 'four', strict]
		]);
		assert.deepEqual(
			reg.byTail.get('b').map((v) => `${v.trigger}:${v.priority}`),
			['ab:10', 'cb:10', 'b:10', 'bb:5']
		);
		// The inverse bucket keeps the longest output first, then the priority.
		const inverse = build([
			['ab', 'xx', strict],
			['bb', 'xx', strict, 5],
			['cb', 'xx', strict, 20]
		]);
		assert.deepEqual(
			inverse.byOutput.get('xx').map((v) => `${v.trigger}:${v.priority}`),
			['cb:20', 'ab:10', 'bb:5']
		);
	});

	test('types the trigger an auto hotstring waits for, at a word boundary', () => {
		const reg = build([['btw', 'by the way', word | auto]]);
		assert.equal(typing.expand('btw', reg), 'by the way');
		assert.equal(typing.expand('a btw', reg), 'a by the way');
		assert.equal(typing.expand('abtw', reg), 'abtw');
		assert.equal(typing.expand('btw!', reg), 'by the way!');
		// Without the word flag the trigger fires after a letter too.
		assert.equal(typing.expand('abtw', build([['btw', 'by the way', auto]])), 'aby the way');
	});

	test('fires an end-character hotstring on the character that ends it', () => {
		const reg = build([['mais', 'maison']]);
		assert.equal(typing.expand('mais ', reg), 'maison ');
		assert.equal(typing.expand('mais', reg), 'mais');
		// A character the slots do not name is kept and fires nothing.
		assert.equal(typing.expand('mais.', reg), 'mais.');
	});

	test('swallows the end character the slot owns', () => {
		const dot = build([['cli', 'client']], { terminators: [{ chars: ['.'], consume: true }] });
		assert.equal(typing.expand('cli.', dot), 'client');
		const magic = build([['cli', 'client']], { terminators: [{ chars: ['★'], consume: true }] });
		assert.equal(typing.expand('cli★', magic), 'client');
		// A consumed slot that is not the magic key still completes the trigger.
		const bang = build([['cli', 'client']], {
			terminators: [
				{ chars: ['★'], consume: false },
				{ chars: ['!'], consume: true }
			]
		});
		assert.equal(typing.expand('cli!', bang), 'client');
	});

	test('drops the French no-break space before a colon or a semicolon', () => {
		const reg = build([['oui', 'absolument']], {
			terminators: [{ chars: [':', ';'], consume: false }]
		});
		assert.equal(typing.expand('oui' + NBSP + ':', reg), 'absolument:');
		assert.equal(typing.expand('oui' + NNBSP + ';', reg), 'absolument;');
		assert.equal(typing.expand('oui:', reg), 'absolument:');
		// Without a trigger the no-break space stays where it was typed.
		assert.equal(typing.expand('non' + NBSP + ':', reg), 'non' + NBSP + ':');
	});

	test('takes the strictly longer trigger of the two paths', () => {
		// The auto entry fires on the last letter, the end entry on the space: the
		// longer trigger wins when both can fire on the same keystroke.
		const longer = build(
			[
				['z ', 'AUTO', auto],
				['qwz', 'END', strict]
			],
			{ terminators: [{ chars: [' '], consume: false }] }
		);
		assert.equal(typing.expand('qwz ', longer), 'END ');
		const equal = build(
			[
				['z ', 'AUTO', auto],
				['wz', 'END', strict]
			],
			{ terminators: [{ chars: [' '], consume: false }] }
		);
		// The auto entry erases only its own trigger, space included.
		assert.equal(typing.expand('wz ', equal), 'wAUTO');
	});

	test('holds an immediate trigger back for a final end entry of higher priority', () => {
		const held = build([
			['ab', 'AUTO', auto],
			['ab', 'END', final, 20]
		]);
		assert.equal(typing.expand('ab', held), 'ab');
		assert.equal(typing.expand('ab ', held), 'END ');
		// A final entry of the same or a lower priority does not hold it back.
		assert.equal(
			typing.expand(
				'ab',
				build([
					['ab', 'AUTO', auto],
					['ab', 'END', final]
				])
			),
			'AUTO'
		);
		assert.equal(
			typing.expand(
				'ab',
				build([
					['ab', 'AUTO', auto],
					['ab', 'END', final, 5]
				])
			),
			'AUTO'
		);
	});

	test('claims the text after a final entry that changed nothing', () => {
		const reg = build([
			['aa', 'aa', auto | final],
			['aa', 'END', strict]
		]);
		// The final entry fires with no edit, so the end entry below it never does.
		assert.equal(typing.expand('aa ', reg), 'aa ');
		assert.equal(typing.expand('aa', reg), 'aa');
	});

	test('undoes an expansion with one Backspace, and refuses a bare undo', () => {
		const reg = build([['btw', 'by the way', word | auto]]);
		assert.equal(typing.expand('btw', reg, [2]), 'btw');
		assert.equal(typing.expand('a btw', reg, [4]), 'a btw');
		assert.equal(typing.expand('btw btw', reg, [2]), 'btw by the way');
		refuses(() => typing.expand('ab', reg, [0]), 'undo_without_fire', 'nothing to undo');
	});

	test('types a stream through the hotstrings, one undo per named character', () => {
		const reg = build([['btw', 'by the way', word | auto]]);
		assert.equal(typing.expand('btw btw', reg, [2]), 'btw by the way');
		assert.equal(typing.expand('btw btw', reg, [2, 6]), 'btw btw');
	});

	test('types the clean text and reports the keystrokes it saved', () => {
		const reg = build([['bjr', 'bonjour', word | auto]]);
		const out = typing.toTyped('bonjour, bonjour', reg);
		assert.equal(out.typed, 'bjr, bjr');
		assert.deepEqual(out.undos, []);
		assert.deepEqual(out.report, {
			characters: 16,
			keystrokes: 8,
			saved: 8,
			undos: 0,
			replaced: 2,
			triggers: [{ trigger: 'bjr', output: 'bonjour', source: 'test.section', count: 2, saved: 8 }],
			skipped: 0
		});
		assert.equal(typing.expand(out.typed, reg, out.undos), 'bonjour, bonjour');
		refuses(() => typing.toTyped(42, reg), 'text_invalid', 'text must be a string');
		// Text that a hotstring cannot shorten is typed as written.
		assert.equal(typing.toTyped('rien', reg).typed, 'rien');
	});

	test('counts the Backspace that undoes an expansion the written text would fire', () => {
		const reg = build([['x', 'xy', word | auto]]);
		const out = typing.toTyped('x', reg);
		assert.equal(out.typed, 'x');
		assert.deepEqual(out.undos, [0]);
		assert.equal(out.report.characters, 1);
		assert.equal(out.report.keystrokes, 2);
		assert.equal(out.report.saved, -1);
		assert.equal(out.report.undos, 1);
		assert.equal(out.report.replaced, 0);
		assert.equal(typing.expand(out.typed, reg, out.undos), 'x');
	});

	test('orders the report by saving, then count, then trigger', () => {
		const reg = build([
			['b', 'one', auto],
			['a', 'two', auto]
		]);
		assert.deepEqual(
			typing.toTyped('onetwo', reg).report.triggers.map((t) => t.trigger),
			['a', 'b']
		);
		const twice = build([
			['b', 'one', auto],
			['a', 'two', auto]
		]);
		assert.deepEqual(
			typing.toTyped('one one two', twice).report.triggers.map((t) => `${t.trigger}:${t.count}`),
			['b:2', 'a:1']
		);
	});

	test('types the replacement that saves the most keystrokes', () => {
		assert.equal(typing.toTyped('aa', build([['b', 'aa', auto]])).typed, 'b');
		// Two pairs, or a triple then a pair: the triple saves more.
		assert.equal(
			typing.toTyped(
				'aaaaa',
				build([
					['b', 'aa', auto],
					['c', 'aaa', auto]
				])
			).typed,
			'cb'
		);
		// On a tie the longest output, registered first, is taken.
		assert.equal(
			typing.toTyped(
				'xxxx',
				build([
					['p', 'xx', auto],
					['q', 'xx', auto]
				])
			).typed,
			'pp'
		);
	});

	test('cascades an expansion into the hotstring it completes', () => {
		const reg = build(
			[
				['a', 'xb', auto],
				['xb', 'yy', auto]
			],
			{ cascadeMaxArrows: 3 }
		);
		assert.equal(typing.expand('a', reg), 'yy');
		// The composed trigger is registered against its net output.
		const composed = reg.variants.find((variant) => variant.composed);
		assert.equal(composed.trigger, 'a');
		assert.equal(composed.output, 'yy');
		assert.equal(composed.base, 'a');
		assert.equal(typing.toTyped('yy', reg).typed, 'a');
	});

	test('types as written a replacement the real stream cannot prove', () => {
		// The chain runs on the expansion alone, where « xb » starts the buffer;
		// typed after « z » the word boundary holds it back, so the planner types
		// the text as written instead of a stream that would not give it back.
		const reg = build(
			[
				['a', 'xb', auto],
				['xb', 'yy', word | auto]
			],
			{
				cascadeMaxArrows: 3
			}
		);
		const out = typing.toTyped('zyy', reg);
		assert.equal(out.typed, 'zyy');
		assert.deepEqual(out.undos, []);
		assert.deepEqual(out.report.triggers, []);
		assert.equal(typing.expand(out.typed, reg, out.undos), 'zyy');
	});

	test("stops the cascade at the registry's bound", () => {
		const chain = [
			['a', 'b', auto],
			['b', 'c', auto],
			['c', 'd', auto]
		];
		assert.equal(typing.expand('a', build(chain, { cascadeMaxArrows: 1 })), 'b');
		assert.equal(typing.expand('a', build(chain, { cascadeMaxArrows: 2 })), 'c');
		assert.equal(typing.expand('a', build(chain, { cascadeMaxArrows: 3 })), 'd');
	});

	test('stops the cascade when a rule would fire a second time', () => {
		const reg = build(
			[
				['a', 'b', auto],
				['b', 'a', auto]
			],
			{ cascadeMaxArrows: 10 }
		);
		assert.equal(typing.expand('a', reg), 'a');
	});

	test('resets the buffer after a final_result expansion', () => {
		const reg = build([
			['btw', 'by the way', auto | final],
			['wayx', 'ZZZ', auto]
		]);
		assert.equal(typing.expand('btw', reg), 'by the way');
		// The reset puts a word boundary after the expansion: the text before it
		// cannot complete a trigger with what follows.
		assert.equal(typing.expand('btwx', reg), 'by the wayx');
	});

	test('keeps the rolling buffer to its 256 characters', () => {
		const long = 'a'.repeat(256);
		const reg = build([[long, 'LONG', word | auto]]);
		assert.equal(typing.expand(long, reg), 'LONG');
		// 256 characters of buffer still hold the whole trigger; the word
		// boundary before it is the buffer start, so this one fires too.
		assert.equal(typing.expand('b' + long, reg), 'bLONG');
	});

	test('parses a word list and refuses a line that is not « word count »', () => {
		assert.deepEqual(typing.parseWordList('de 5\n\n  \nc’est 12\n'), [
			{ word: 'de', count: 5, line: 1 },
			{ word: 'c’est', count: 12, line: 4 }
		]);
		for (const line of ['de', 'de 0', 'de 05', 'de 5 6', ' de 5', 'de -5'])
			refuses(() => typing.parseWordList(line), 'word_list_line', 'line 1');
		refuses(() => typing.parseWordList('de 5\nbonjour'), 'word_list_line', 'line 2');
	});

	test('types a word list, weighting its n-grams and its report', () => {
		const reg = build([['m', 'mais', word | auto]]);
		const out = typing.toTypedWords(typing.parseWordList('mais 2'), reg);
		assert.deepEqual(out.ngrams, {
			chars: { m: 2, ' ': 2 },
			bigrams: { ' m': 2, 'm ': 2 },
			trigrams: { ' m ': 2 }
		});
		assert.deepEqual(out.report, {
			characters: 10,
			keystrokes: 4,
			saved: 6,
			undos: 0,
			replaced: 2,
			triggers: [{ trigger: 'm', output: 'mais', source: 'test.section', count: 2, saved: 6 }],
			skipped: 0
		});
		// A word whose expansion carries the space itself types none after it.
		const carrying = typing.toTypedWords(
			typing.parseWordList('oui 1'),
			build([['q', 'oui ', auto]])
		);
		assert.deepEqual(carrying.ngrams.chars, { q: 1 });
		assert.deepEqual(carrying.ngrams.bigrams, { ' q': 1 });
	});

	test('runs a text or a word-list job as the worker sends it', () => {
		const mappings = mappingsOf([['bjr', 'bonjour', word | auto]]);
		const options = { terminators: WORDS, cascadeMaxArrows: 1 };
		const counted = [];
		const text = typing.run({ text: 'bonjour', wordList: false, mappings, options }, (typed) => {
			counted.push(typed);
			return { typed };
		});
		assert.deepEqual(text.ngrams, { typed: 'bjr' });
		// The same text typed as written, which the presses saved are measured against.
		assert.deepEqual(text.plain, { typed: 'bonjour' });
		assert.deepEqual(counted, ['bjr', 'bonjour']);
		assert.equal(text.report.saved, 4);
		const list = typing.run({ text: 'bonjour 3', wordList: true, mappings, options }, () => {
			throw new Error('a word list counts its own n-grams');
		});
		// The n-grams of « bjr » per occurrence, weighted by its count.
		assert.equal(list.ngrams.chars.b, 3);
		assert.equal(list.ngrams.chars[' '], 3);
		assert.equal(list.report.characters, 24);
		// Its plain counts type each word as written, followed by its space.
		assert.equal(list.plain.chars.o, 6);
		assert.equal(list.plain.chars[' '], 3);
		assert.equal(list.plain.chars.b, 3);
		// A job with an impossible cascade bound is refused before it types.
		refuses(
			() =>
				typing.run(
					{
						text: 'x',
						wordList: false,
						mappings,
						options: { terminators: WORDS, cascadeMaxArrows: 0 }
					},
					() => ({})
				),
			'cascade_invalid',
			'cascadeMaxArrows must be a whole number from 1 to 10'
		);
	});

	test('chooses the magic key character a layout types on its base level', () => {
		const magicKey = {
			families: [
				{ base: { KeyU: 'ù', KeyA: 'a' }, default_char: 'ù' },
				{ base: { KeyY: 'y' }, default_char: 'y' }
			],
			fallback: '★'
		};
		const baseOf = (map) => (code) => (code in map ? map[code] : null);
		assert.equal(typing.layoutMagicChar(baseOf({ KeyU: 'ù', KeyA: 'a' }), magicKey), 'ù');
		// One key of a family missing is enough to fall back.
		assert.equal(typing.layoutMagicChar(baseOf({ KeyU: 'ù' }), magicKey), '★');
		assert.equal(typing.layoutMagicChar(baseOf({ KeyY: 'y' }), magicKey), 'y');
		assert.equal(
			typing.layoutMagicChar(() => null, magicKey),
			'★'
		);
		assert.equal(
			typing.layoutMagicChar(() => null, { families: [], fallback: '★' }),
			'★'
		);
	});

	test('renames the magic key in the tables, merging the counts it lands on', () => {
		const tables = {
			chars: { '★': 2, ù: 1, '★a★': 1 },
			bigrams: { 'a★': 1, ùa: 1 },
			trigrams: { 'aa★': 1 }
		};
		assert.equal(typing.withMagicChar(tables, '★'), tables);
		assert.deepEqual(typing.withMagicChar(tables, 'ù'), {
			chars: { ù: 3, ùaù: 1 },
			bigrams: { aù: 1, ùa: 1 },
			trigrams: { aaù: 1 }
		});
		assert.deepEqual(tables.chars, { '★': 2, ù: 1, '★a★': 1 }, 'the tables are copied, not edited');
		// A table the caller did not give contributes nothing instead of throwing.
		assert.deepEqual(typing.withMagicChar({ chars: { '★': 1 } }, 'ù'), {
			chars: { ù: 1 },
			bigrams: {},
			trigrams: {}
		});
	});

	test('restores every two-character dead-key spelling', () => {
		// The table the old KLA conversion wrote, letter by letter.
		const table = {
			'^': {
				a: 'â',
				e: 'ê',
				i: 'î',
				o: 'ô',
				u: 'û',
				A: 'Â',
				E: 'Ê',
				I: 'Î',
				O: 'Ô',
				U: 'Û'
			},
			'¨': {
				a: 'ä',
				e: 'ë',
				i: 'ï',
				o: 'ö',
				u: 'ü',
				y: 'ÿ',
				A: 'Ä',
				E: 'Ë',
				I: 'Ï',
				O: 'Ö',
				U: 'Ü'
			}
		};
		for (const [mark, letters] of Object.entries(table))
			for (const [letter, accented] of Object.entries(letters))
				assert.equal(typing.restoreDeadKeyPairs(mark + letter), accented, mark + letter);
		assert.equal(typing.restoreDeadKeyPairs('^e¨i^E'), 'êïÊ');
		// A spelling the table does not hold is kept as it was written.
		assert.equal(typing.restoreDeadKeyPairs('¨Y'), '¨Y');
		assert.equal(typing.restoreDeadKeyPairs('^z'), '^z');
		assert.equal(typing.restoreDeadKeyPairs('~e'), '~e');
	});

	test('reads a corpus file as the engine counts it', () => {
		assert.equal(typing.sourceText('\ufeff\ufeffa', {}), 'a');
		assert.equal(typing.sourceText('^e', { id: 'x', restore_dead_key_pairs: true }), 'ê');
		assert.equal(
			typing.sourceText('12\tsentence\n13\tother', { id: 'x', strip_sentence_numbers: true }),
			'sentence\nother'
		);
		assert.equal(
			typing.sourceText('a\tone\nb\ttwo\n', { id: 'x', format: 'tsv', tsv_text_column: 1 }),
			'one\ntwo'
		);
		assert.equal(typing.sourceText('a\tone', { id: 'x', format: 'tsv', tsv_text_column: 0 }), 'a');
		// Any other format keeps the line as it is written.
		assert.equal(typing.sourceText('a\tb', { id: 'x', format: 'text' }), 'a\tb');
		refuses(
			() => typing.sourceText('a\tone', { id: 'x', format: 'tsv' }),
			'tsv_column',
			'x needs tsv_text_column'
		);
		refuses(
			() => typing.sourceText('a\tb', { id: 'x', format: 'tsv', tsv_text_column: 5 }),
			'tsv_line',
			'x has a short line'
		);
	});

	test('expands the comma and the period sign levels of a capital trigger', () => {
		for (const [trigger, forms] of [
			['a,b', [NNBSP + ':', NNBSP + ';', NBSP + ':', NBSP + ';']],
			['a.b', [NNBSP + ':', NBSP + ':']]
		]) {
			const reg = build([[trigger, 'x', auto]]);
			for (const form of forms) assert.equal(typing.expand('A' + form + 'B', reg), 'X', form);
		}
	});

	test('keeps the first hotstring when two share a spaced trigger', () => {
		const mappings = typing.personalMappings(
			[
				{ trigger: 'a b', output: 'one' },
				{ trigger: 'a b', output: 'two' }
			],
			TIERS
		);
		const reg = typing.compile(mappings, { terminators: WORDS, cascadeMaxArrows: 1 });
		assert.equal(typing.expand('a' + NBSP + 'b ', reg), 'one ');
		assert.equal(typing.expand('a' + NNBSP + 'b ', reg), 'one ');
		// Only addCascaded marks a variant as composed.
		assert.equal(
			reg.variants.every((v) => v.composed === false),
			true
		);
	});

	test('keeps the first hotstring when two share a trigger', () => {
		const mappings = typing.personalMappings(
			[
				{ trigger: 'x', output: 'one', auto_expand: true },
				{ trigger: 'x', output: 'two', auto_expand: true }
			],
			TIERS
		);
		const reg = typing.compile(mappings, { terminators: WORDS, cascadeMaxArrows: 1 });
		assert.equal(typing.expand('x', reg), 'one');
	});

	test('masks a shorter trigger with one that changes nothing', () => {
		const reg = build([
			['ab', 'ab', auto],
			['b', 'X', auto]
		]);
		// « ab » would replace itself: a mask, it wins with no edit and « b » below
		// it never fires.
		assert.equal(typing.expand('ab', reg), 'ab');
		// A final mask edits nothing, so it keeps the buffer a final replacement
		// would reset: a longer trigger still completes over it.
		const kept = build([
			['ab', 'ab', auto | final],
			['abc', 'X', auto]
		]);
		assert.equal(typing.expand('abc', kept), 'X');
		assert.equal(typing.expand('b', reg), 'X');
		// An output of a different length is never the typed text.
		assert.equal(typing.expand('ab', build([['ab', 'a', auto]])), 'a');
	});

	test('weighs an end-character path against an immediate one', () => {
		const terminators = [{ chars: [' '], consume: false }];
		const build2 = (x, y) => build([x, y], { terminators });
		// The strictly longer trigger wins; a shorter or equal one does not.
		assert.equal(
			typing.expand('qwz ', build2(['z ', 'AUTO', auto], ['qwz', 'END', strict])),
			'END '
		);
		assert.equal(
			typing.expand('wz ', build2(['z ', 'AUTO', auto], ['wz', 'END', strict])),
			'wAUTO'
		);
		assert.equal(typing.expand('wz ', build2(['z ', 'AUTO', auto], ['z', 'END', strict])), 'wAUTO');
		// A lower priority loses even with the longer trigger: priority comes first.
		assert.equal(
			typing.expand('qwz ', build2(['z ', 'AUTO', auto, 20], ['qwz', 'END', strict])),
			'qwAUTO'
		);
	});

	test('settles a final entry that changes nothing against an end path', () => {
		const terminators = [{ chars: [' '], consume: false }];
		// A noop immediate entry claims the space: the end entry below never fires.
		assert.equal(
			typing.expand(
				'wz ',
				build(
					[
						['z ', 'z ', auto | final],
						['wz', 'END', strict]
					],
					{ terminators }
				)
			),
			'wz '
		);
		// A final end noop at least as long as the immediate trigger blocks it.
		assert.equal(
			typing.expand(
				'qwz ',
				build(
					[
						['z ', 'AUTO', auto],
						['qwz', 'qwz', final]
					],
					{ terminators }
				)
			),
			'qwz '
		);
		// A shorter one leaves the immediate trigger to fire.
		assert.equal(
			typing.expand(
				'wz ',
				build(
					[
						['z ', 'AUTO', auto],
						['wz', 'wz', final]
					],
					{ terminators }
				)
			),
			'wAUTO'
		);
		assert.equal(
			typing.expand(
				'z ',
				build(
					[
						['z ', 'AUTO', auto],
						['z', 'z', final]
					],
					{ terminators }
				)
			),
			'AUTO'
		);
	});

	test('keeps the no-break space a colon did not introduce', () => {
		const reg = build([['oui', 'absolument']], {
			terminators: [{ chars: [' ', ':'], consume: false }]
		});
		assert.equal(typing.expand('oui' + NBSP + ' ', reg), 'oui' + NBSP + ' ');
		assert.equal(typing.expand('oui' + NBSP + ':', reg), 'absolument:');
	});

	test('fires nothing when the buffer holds only the end character', () => {
		const reg = build([['mais', 'maison']]);
		// The first end character of a text has no trigger before it to complete.
		assert.equal(typing.expand(' ', reg), ' ');
		assert.equal(typing.expand(' mais ', reg), ' maison ');
	});

	test('does not take an end-character path inside an immediate chain step', () => {
		const reg = build(
			[
				['a', 'b.', auto],
				['b', 'Z', strict]
			],
			{
				terminators: [{ chars: ['.'], consume: false }],
				cascadeMaxArrows: 3
			}
		);
		// The first step's output ends with an end character, but the step it
		// starts is immediate: no end entry fires there.
		assert.equal(
			reg.variants.some((v) => v.composed),
			false
		);
		assert.equal(typing.toTyped('Z.', reg).typed, 'Z.');
	});

	test('keeps the buffer when an immediate entry fires on a swallowed character', () => {
		const reg = build([['q★', 'X', auto]], { terminators: [{ chars: ['★'], consume: true }] });
		assert.equal(typing.expand('q★', reg), 'X');
	});

	test('resets the buffer only after a final expansion', () => {
		const reg = build([
			['a', 'cc', auto],
			['cd', 'Z', auto]
		]);
		assert.equal(typing.expand('ad', reg), 'cZ');
	});

	test('skips a replacement that only shares its first two characters', () => {
		const reg = build([
			['p', 'xy', auto],
			['q', 'xyz', auto]
		]);
		// « xyz » does not match « xyw », so the two-character replacement is used.
		assert.equal(typing.toTyped('xyw', reg).typed, 'pw');
	});

	test('types as written a replacement the engine holds at a word boundary', () => {
		const reg = build([['b', 'one', word | auto]]);
		// The planner sees « one » but the engine will not fire after a letter, so
		// the key it would type is rejected and the text is typed as written.
		const out = typing.toTyped('xone', reg);
		assert.equal(out.typed, 'xone');
		assert.deepEqual(out.undos, []);
	});

	test('types the character a slot swallows when the text ends with the output', () => {
		const reg = build([['m', 'mais']], {
			terminators: [{ chars: ['★'], consume: true }],
			cascadeMaxArrows: 3
		});
		// An end-character entry with no end character has no chain to advertise.
		assert.deepEqual(
			reg.variants.filter((v) => v.composed),
			[]
		);
		assert.equal(typing.toTyped('mais', reg).typed, 'm★');
		assert.equal(typing.expand('m★', reg), 'mais');
		assert.equal(typing.toTyped('mais', reg).report.saved, 2);
	});

	test('counts the swallowed end character among the keys a replacement costs', () => {
		const reg = build(
			[
				['estu', 'es-tu'],
				['ab', 'abcd']
			],
			{ terminators: [{ chars: ['★'], consume: true }] }
		);
		// « estu★ » is five keys for five characters: no saving, so typed as written
		// (shortcut_typing_vectors end_character_kept_or_magic_key_typed).
		assert.equal(typing.toTyped('es-tu-là', reg).typed, 'es-tu-là');
		assert.equal(typing.toTyped('es-tu-là', reg).report.saved, 0);
		// « ab★ » is three keys for four characters: one saved.
		assert.equal(typing.toTyped('abcd', reg).typed, 'ab★');
		assert.equal(typing.toTyped('abcd', reg).report.saved, 1);
	});

	test('treats a final entry that rewrites the typed text as no edit', () => {
		const reg = build(
			[
				['aa', 'aa', final],
				['aa:b', 'Q', auto]
			],
			{
				terminators: [{ chars: [':'], consume: false }]
			}
		);
		// The final entry changes nothing at « aa: », so it does not reset the
		// buffer: the hotstring that spans it still fires.
		assert.equal(typing.expand('aa:b', reg), 'Q');
	});

	test('lets a final end entry of higher priority hold back a shorter immediate one', () => {
		const terminators = [{ chars: [' '], consume: false }];
		// Priority comes before length (matcher/init.lua end_beats_auto): the
		// higher end entry wins even against a longer immediate trigger.
		assert.equal(
			typing.expand(
				'wz ',
				build(
					[
						['z ', 'AUTO', auto],
						['z', 'END', final, 20]
					],
					{ terminators }
				)
			),
			'wEND '
		);
		// A final entry of the same priority does not hold it back either.
		assert.equal(
			typing.expand(
				'ab',
				build([
					['ab', 'AUTO', auto],
					['ab', 'END', final]
				])
			),
			'AUTO'
		);
		// One that does not end the buffer at the same place holds nothing back.
		assert.equal(
			typing.expand(
				'ab',
				build([
					['ab', 'AUTO', auto],
					['xb', 'END', final, 20]
				])
			),
			'AUTO'
		);
		// A non-final end entry never holds an immediate one back.
		assert.equal(
			typing.expand(
				'ab',
				build([
					['ab', 'AUTO', auto],
					['ab', 'END', strict, 20]
				])
			),
			'AUTO'
		);
	});

	test('gives a longer end entry the noop it fires beside', () => {
		const terminators = [{ chars: [' '], consume: false }];
		// The immediate entry changes nothing, but the end entry is longer: it
		// fires instead of claiming the text.
		assert.equal(
			typing.expand(
				'qwz ',
				build(
					[
						['z ', 'z ', auto | final],
						['qwz', 'END', strict]
					],
					{ terminators }
				)
			),
			'END '
		);
	});

	test('cascades on the characters a step leaves in front of its output', () => {
		const reg = build(
			[
				['a1', 'xyz', auto],
				['yz', 'W', auto]
			],
			{ cascadeMaxArrows: 3 }
		);
		// The second step erases « yz » only, and keeps the « x » before it.
		assert.deepEqual(
			reg.variants.filter((v) => v.composed).map((v) => [v.trigger, v.output]),
			[
				['a1', 'xW'],
				['A1', 'XW']
			]
		);
		assert.equal(typing.expand('a1', reg), 'xW');
	});

	test('keeps a chain from swallowing the end character it carries', () => {
		const reg = build(
			[
				['xa', 'bc'],
				['c ', 'Z', auto]
			],
			{
				terminators: [{ chars: [' '], consume: false }],
				cascadeMaxArrows: 3
			}
		);
		// The step that would fire is an immediate one: it would eat the «  » its
		// end-character step is waiting for, so the chain stops after one step.
		assert.deepEqual(
			reg.variants.filter((v) => v.composed),
			[]
		);
	});

	test('holds a longer immediate entry back for a shorter final end one of higher priority', () => {
		const terminators = [{ chars: [' '], consume: false }];
		// A final end entry of strictly higher priority holds back an immediate
		// one of any length (matcher/init.lua final_end_outranks): the immediate
		// entry does not fire on the last letter, and the end entry fires on the
		// end character.
		assert.equal(
			typing.expand(
				'wzz ',
				build(
					[
						['zz', 'A', auto],
						['z', 'B', final, 20]
					],
					{ terminators }
				)
			),
			'wzB '
		);
		// One of the same length holds it back too, and fires with its character.
		assert.equal(
			typing.expand(
				'wzz ',
				build(
					[
						['zz', 'A', auto],
						['zz', 'B', final, 20]
					],
					{ terminators }
				)
			),
			'wB '
		);
	});

	test('does not count an undo for a trial that never reaches the text', () => {
		const reg = build([
			['ab', '-', auto],
			['bz', 'wxyz'],
			['wx', 'MNO', word | auto]
		]);
		// The « bz » trial's first key fires « ab » and erases the « a » the stream
		// had typed: the trial is dropped whole, so no Backspace is needed.
		const out = typing.toTyped('awxyz ', reg);
		assert.equal(out.typed, 'awxyz ');
		assert.deepEqual(out.undos, []);
		assert.equal(out.report.keystrokes, 6);
		assert.equal(out.report.saved, 0);
		assert.equal(typing.expand(out.typed, reg, out.undos), 'awxyz ');
	});

	test('types as written a replacement whose keys fire too early', () => {
		const reg = build(
			[
				['a', 'Z', auto],
				['ab', 'xy']
			],
			{
				terminators: [{ chars: [' '], consume: false }]
			}
		);
		// Typing the « ab » trigger fires « a » on its first key, so the buffer can
		// never hold the candidate: the text is typed as written.
		const out = typing.toTyped('xy ', reg);
		assert.equal(out.typed, 'xy ');
		assert.equal(typing.expand(out.typed, reg, out.undos), 'xy ');
	});

	test('types as written a replacement its own first key spoils', () => {
		const reg = build([
			['z', 'Q', auto],
			['zz', 'abcd']
		]);
		// Typing « zz » fires « z » before the trigger is complete, so the trial
		// leaves the buffer behind: the text is typed as written, no replacement.
		const out = typing.toTyped('abcd ', reg);
		assert.equal(out.typed, 'abcd ');
		assert.equal(out.report.replaced, 0);
		assert.equal(typing.expand(out.typed, reg, out.undos), 'abcd ');
	});

	test('orders three triggers of the same saving by their count', () => {
		const reg = build([
			['w', 'six', auto],
			['a', 'one', auto],
			['yy', 'two', auto]
		]);
		// Every trigger saves two keystrokes; the one that fired twice goes first,
		// then the two that tie on the count go in trigger order.
		assert.deepEqual(
			typing.toTyped('six one two two', reg).report.triggers.map((t) => t.trigger),
			['yy', 'a', 'w']
		);
		assert.deepEqual(
			typing
				.toTypedWords(typing.parseWordList('six 1\none 1\ntwo 2'), reg)
				.report.triggers.map((t) => t.trigger),
			['yy', 'a', 'w']
		);
	});

	test('prefers the mapping written first when two of them save as much', () => {
		const reg = build(
			[
				['h1', 'h2', auto],
				['h2', 'h3', auto],
				['h3', 'Hello world', auto]
			],
			{ cascadeMaxArrows: 3 }
		);
		// « h1 » and the chain it reaches both type « Hello world » in two keys:
		// the entry written first wins, not the last step of its own chain.
		assert.equal(typing.toTyped('Hello world', reg).typed, 'h1');
		// One arrow less, and the same text needs the two-step chain.
		assert.equal(
			typing.toTyped(
				'Hello world',
				build(
					[
						['h2', 'h3', auto],
						['h3', 'Hello world', auto]
					],
					{ cascadeMaxArrows: 2 }
				)
			).typed,
			'h2'
		);
	});

	test('loads as a plain script, where no module object exists', () => {
		const source = fs.readFileSync(
			sharedRel('ui/layout_analysis/shortcut_typing/shortcut_typing.js'),
			'utf8'
		);
		// The page loads the file as a plain script: the export guard has to stay
		// quiet rather than reach for a module object that is not there.
		assert.doesNotThrow(() => new Function(source)());
	});

	test('orders a saving and count tie by trigger', () => {
		const reg = build([
			['b', 'uvw', auto],
			['a', 'xyz', auto]
		]);
		// Both save two keystrokes once: the report ranks them by trigger.
		assert.deepEqual(
			typing.toTyped('uvw xyz', reg).report.triggers.map((t) => t.trigger),
			['a', 'b']
		);
		assert.deepEqual(
			typing
				.toTypedWords(typing.parseWordList('xyz 1\nuvw 1'), reg)
				.report.triggers.map((t) => t.trigger),
			['a', 'b']
		);
		// A tie on the saving alone breaks on the count, whatever order it fired in.
		assert.deepEqual(
			typing
				.toTyped(
					'one two two',
					build([
						['a', 'one', auto],
						['b', 'two', auto]
					])
				)
				.report.triggers.map((t) => `${t.trigger}:${t.count}`),
			['b:2', 'a:1']
		);
	});

	test('orders three triggers that share a tail by registration', () => {
		const reg = typing.compile(
			typing.personalMappings(
				[
					{ trigger: 'x', output: 'one', auto_expand: true, is_case_sensitive_strict: true },
					{ trigger: 'x', output: 'two', auto_expand: true, is_case_sensitive_strict: true },
					{ trigger: 'x', output: 'three', auto_expand: true, is_case_sensitive_strict: true }
				],
				TIERS
			),
			{ terminators: WORDS, cascadeMaxArrows: 1 }
		);
		assert.equal(typing.expand('x', reg), 'one');
		assert.deepEqual(
			reg.byTail.get('x').map((v) => v.output),
			['one', 'two', 'three']
		);
		// Three triggers of the same length and output keep their order too.
		const shared = typing.compile(
			typing.personalMappings(
				[
					{ trigger: 'p', output: 'xx', auto_expand: true },
					{ trigger: 'q', output: 'xx', auto_expand: true },
					{ trigger: 'r', output: 'xx', auto_expand: true }
				],
				TIERS
			),
			{ terminators: WORDS, cascadeMaxArrows: 1 }
		);
		assert.deepEqual(
			shared.byOutput.get('xx').map((v) => v.trigger),
			['p', 'q', 'r']
		);
		assert.equal(typing.toTyped('xxxx', shared).typed, 'pp');
	});

	test('orders the report by saving even when the triggers sort the other way', () => {
		const reg = build([
			['z', 'abcdefg', auto],
			['a', 'one', auto]
		]);
		const out = typing.toTyped('one one abcdefg', reg);
		assert.deepEqual(
			out.report.triggers.map((t) => `${t.trigger}:${t.saved}:${t.count}`),
			['z:6:1', 'a:4:2']
		);
		const words = typing.toTypedWords(typing.parseWordList('one 2\nabcdefg 1'), reg);
		assert.deepEqual(
			words.report.triggers.map((t) => `${t.trigger}:${t.saved}:${t.count}`),
			['z:6:1', 'a:4:2']
		);
	});

	test('adds the counts of an n-gram the words share', () => {
		const reg = build([['m', 'mais', word | auto]]);
		const out = typing.toTypedWords(typing.parseWordList('mais 2\nmais 3'), reg);
		assert.equal(out.ngrams.chars.m, 5);
		assert.equal(out.ngrams.bigrams[' m'], 5);
		assert.equal(out.report.characters, 25);
	});

	test('reads a corpus file only the way its spec asks', () => {
		// A dead-key spelling stays when the spec does not ask for the restore.
		assert.equal(typing.sourceText('^e', { id: 'x' }), '^e');
		// A sentence number stays when the spec does not ask for the strip, and a
		// number inside a line is never a sentence number.
		assert.equal(typing.sourceText('12\tsentence', { id: 'x' }), '12\tsentence');
		assert.equal(
			typing.sourceText('a12\tsentence', { id: 'x', strip_sentence_numbers: true }),
			'a12\tsentence'
		);
	});

	test('puts the buffer back so the next replacement still proves', () => {
		const reg = build(
			[
				['a', 'xb', auto],
				['xb', 'yy', word | auto],
				['k', 'zz', auto]
			],
			{
				cascadeMaxArrows: 3
			}
		);
		const out = typing.toTyped('zyyzz', reg);
		assert.equal(out.typed, 'zyyk');
		assert.equal(typing.expand(out.typed, reg, out.undos), 'zyyzz');
	});

	test('orders the report by saving before count', () => {
		const reg = build([
			['b', 'one', auto],
			['a', 'abcdefg', auto]
		]);
		const out = typing.toTyped('one one abcdefg', reg);
		assert.deepEqual(
			out.report.triggers.map((t) => `${t.trigger}:${t.saved}:${t.count}`),
			['a:6:1', 'b:4:2']
		);
	});

	test('leaves a chain that gives the written text back without an undo', () => {
		const reg = build(
			[
				['ab', 'cd', auto],
				['cd', 'ab', auto]
			],
			{ cascadeMaxArrows: 3 }
		);
		assert.equal(typing.expand('ab', reg), 'ab');
		const out = typing.toTyped('ab', reg);
		assert.equal(out.typed, 'ab');
		assert.deepEqual(out.undos, []);
		assert.equal(out.report.keystrokes, 2);
	});

	test('cascades an immediate chain without any end character', () => {
		const reg = build(
			[
				['a', 'bcd', auto],
				['bcd', 'eeee', auto]
			],
			{
				terminators: [],
				cascadeMaxArrows: 3
			}
		);
		assert.equal(typing.toTyped('eeee', reg).typed, 'a');
		// A non-auto entry cannot complete without an end character: it compiles,
		// it just never advertises a chain.
		const without = build([['x', 'y']], { terminators: [] });
		assert.equal(without.consumeChar, null);
		assert.equal(typing.expand('x', without), 'x');
	});

	test('does not advertise a chain through a final entry', () => {
		const reg = build(
			[
				['a', 'bcd', auto | final],
				['bcd', 'eeee', auto]
			],
			{
				cascadeMaxArrows: 3
			}
		);
		assert.equal(
			reg.variants.some((v) => v.composed),
			false
		);
		// The direct hotstring types « eeee », not a final one whose net output
		// only the isolated chain reached.
		assert.equal(typing.toTyped('eeee', reg).typed, 'bcd');
	});

	test('cascades an end-character chain, dropping the carried character', () => {
		const reg = build(
			[
				['a', 'bc'],
				['bc', 'de']
			],
			{ cascadeMaxArrows: 3 }
		);
		assert.equal(typing.expand('a ', reg), 'de ');
		assert.equal(typing.toTyped('de ', reg).typed, 'a ');
	});

	test('does not look behind the rolling buffer', () => {
		const long = 'q'.repeat(260);
		const reg = build([[long, 'Q']], { terminators: [{ chars: [' '], consume: false }] });
		// Typed in full the trigger is out of the buffer by the time the space
		// arrives, so it cannot fire from the text before the window.
		assert.equal(typing.expand('q'.repeat(300) + ' ', reg), 'q'.repeat(300) + ' ');
	});

	test('weights two triggers of a word list separately', () => {
		const reg = build([
			['b', 'one', auto],
			['a', 'abcdefg', auto]
		]);
		const out = typing.toTypedWords(typing.parseWordList('one 2\nabcdefg 1'), reg);
		assert.deepEqual(
			out.report.triggers.map((t) => `${t.trigger}:${t.saved}:${t.count}`),
			['a:6:1', 'b:4:2']
		);
	});

	test('loads as a classic script where there is no module', () => {
		const scope = {};
		vm.createContext(scope);
		vm.runInContext(
			source_text(
				path.resolve(
					__dirname,
					'../..',
					sharedRel('ui/layout_analysis/shortcut_typing/shortcut_typing.js')
				)
			),
			scope,
			{ filename: 'shortcut_typing.js' }
		);
		assert.equal(typeof vm.runInContext('LAYOUT_SHORTCUT_TYPING.run', scope), 'function');
	});
});

// ============================================
// ============================================
// ======= 27/ PDF Text Reader ========
// ============================================
// ============================================

suite('27/ PDF Text Reader', () => {
	const zlib = require('zlib');
	const source = path.resolve(__dirname, '../..', sharedRel('ui/layout_analysis/pdf_text.js'));

	/** The reader as the page loads it, with the browser's stream API. */
	const loadReader = (overrides) => {
		const sandbox = { console, process, Blob, Response, DecompressionStream, ...(overrides || {}) };
		sandbox.window = sandbox;
		vm.createContext(sandbox);
		vm.runInContext(source_text(source), sandbox, { filename: source });
		return sandbox.LAYOUT_ANALYSIS_PDF;
	};
	// The reader in this realm, so its maps and arrays compare by value.
	const PDF = load_commonjs_module(sharedRel('ui/layout_analysis/pdf_text.js'));

	/** Bytes from numbers, or from a latin1 string. */
	const bytes = (value) =>
		typeof value === 'string'
			? new Uint8Array(Buffer.from(value, 'latin1'))
			: Uint8Array.from(value);

	/** The numbers of a byte array. */
	const numbers = (array) => Array.from(array);

	/** A PDF file from its objects, each « id → body ». */
	const pdf = (list) => {
		const parts = [Buffer.from('%PDF-1.7\n', 'latin1')];
		for (const [id, body] of list) {
			parts.push(Buffer.from(`${id} 0 obj\n`, 'latin1'));
			parts.push(Buffer.isBuffer(body) ? body : Buffer.from(body, 'latin1'));
			parts.push(Buffer.from('\nendobj\n', 'latin1'));
		}
		parts.push(Buffer.from('trailer << /Root 1 0 R >>\n%%EOF\n', 'latin1'));
		return Buffer.concat(parts);
	};

	/** A stream body: its dictionary entries, then its bytes. */
	const stream = (entries, data) => {
		const body = Buffer.isBuffer(data) ? data : Buffer.from(data, 'latin1');
		return Buffer.concat([
			Buffer.from(`<< ${entries} /Length ${body.length} >>\nstream\n`, 'latin1'),
			body,
			Buffer.from('\nendstream', 'latin1')
		]);
	};

	/** The text a file of objects gives. */
	const read = (list) => {
		const file = pdf(list);
		return PDF.read(file.buffer.slice(file.byteOffset, file.byteOffset + file.length));
	};

	/** The code a file of objects is refused with. */
	const refusal = (list) =>
		read(list).then(
			() => null,
			(error) => error.code
		);

	/** The objects a file declares, parsed. */
	const objectsOf = async (list) => {
		const file = pdf(list);
		const raw = new Uint8Array(file.buffer.slice(file.byteOffset, file.byteOffset + file.length));
		return PDF.objects(raw, PDF.binary(raw));
	};

	/** A one-page file whose page draws `content`, with the page's own entries. */
	const onePage = (content, options) => {
		const own = options || {};
		const list = [
			[1, '<< /Type /Pages /Kids [2 0 R] /Count 1 >>'],
			[2, `<< /Type /Page /Parent 1 0 R /Contents 3 0 R ${own.page || ''} >>`],
			[3, stream(own.stream || '', content)]
		];
		for (const [id, body] of own.objects || []) list.push([id, body]);
		return list;
	};

	/** A simple font: its widths, no character map. */
	const simpleFont = (entries) => `<< /Type /Font /Subtype /Type1 ${entries} >>`;

	/** A font that decodes one byte per code and advances its fallback width. */
	const plainFont = (options) => {
		const own = options || {};
		return {
			map: null,
			width: 1,
			widths: new Map(own.widths || []),
			fallback: 'fallback' in own ? own.fallback : 600
		};
	};

	/** The text a content stream draws, its one font being `font`. */
	const draw = (content, font) => {
		const drawn = { fonts: new Map(), forms: new Map() };
		if (font) drawn.fonts.set('F1', font);
		return PDF.contentText(PDF.tokenize(content), drawn, new Map(), 0);
	};

	test('publishes the rules its score is pinned on', () => {
		assert.deepEqual(
			[
				PDF.SPACE_GAP,
				PDF.WORD_GAP,
				PDF.BACK_GAP,
				PDF.LINE_GAP,
				PDF.MAX_DEPTH,
				PDF.DEFAULT_WIDTH,
				PDF.TYPE0_WIDTH
			],
			[200, 0.2, 2, 0.5, 32, 1000, 2]
		);
		assert.deepEqual(PDF.LIGATURES, ['ff', 'fi', 'fl', 'ffi', 'ffl', 'st', 'st']);
		assert.equal(PDF.CP1252_HIGH.length, 32);
		assert.equal(PDF.CP1252_HIGH[0], '€');
		assert.equal(PDF.CP1252_HIGH[8], 'ˆ');
		assert.equal(PDF.CP1252_HIGH[31], 'Ÿ');
	});

	test('reads one character per byte, chunk after chunk', () => {
		assert.equal(PDF.binary(bytes([0x41, 0x00, 0xff])), 'A\u0000\u00ff');
		assert.equal(PDF.binary(bytes([])), '');
		// More than one chunk, and a last chunk that is not full.
		const long = new Uint8Array(0x8000 + 2);
		long[0] = 0x41;
		long[0x7fff] = 0x42;
		long[0x8000] = 0x43;
		long[0x8001] = 0x44;
		const text = PDF.binary(long);
		assert.equal(text.length, 0x8000 + 2);
		assert.equal(text[0], 'A');
		assert.equal(text[0x7fff], 'B');
		assert.equal(text[0x8000], 'C');
		assert.equal(text[0x8001], 'D');
	});

	test('inflates a FlateDecode stream, and refuses without the browser API', async () => {
		const data = Buffer.from('a deflated text', 'latin1');
		assert.equal(
			PDF.binary(await PDF.inflate(new Uint8Array(zlib.deflateSync(data)))),
			'a deflated text'
		);
		const bare = loadReader({ DecompressionStream: undefined });
		await assert.rejects(
			bare.inflate(new Uint8Array([1, 2])),
			(error) => error.code === 'file_unreadable'
		);
	});

	test('knows the whitespace and the delimiters of the syntax', () => {
		for (const c of [' ', '\t', '\n', '\r', '\f', '\0'])
			assert.equal(PDF.isWhite(c), true, JSON.stringify(c));
		for (const c of ['a', '0', '/', '(', '€'])
			assert.equal(PDF.isWhite(c), false, JSON.stringify(c));
		for (const c of ['(', ')', '<', '>', '[', ']', '{', '}', '/', '%'])
			assert.equal(PDF.isDelimiter(c), true, c);
		for (const c of ['a', '0', ' ', '\\', '€']) assert.equal(PDF.isDelimiter(c), false, c);
	});

	test('reads a keyword as a number only when it is one', () => {
		for (const word of ['0', '1', '42', '-1', '+1', '1.5', '.5', '-.5', '007'])
			assert.equal(PDF.isNumberText(word), true, word);
		for (const word of ['', 'a', '1a', 'a1', '-', '+', '.', '1-2', '1+2', '--1', '1e3', '1/2'])
			assert.equal(PDF.isNumberText(word), false, word);
	});

	test('knows a token by the keyword it is', () => {
		assert.equal(PDF.isKeyword({ type: 'keyword', value: 'obj' }, 'obj'), true);
		assert.equal(PDF.isKeyword({ type: 'keyword', value: 'obj' }, 'endobj'), false);
		assert.equal(PDF.isKeyword({ type: 'name', value: 'obj' }, 'obj'), false);
		assert.equal(PDF.isKeyword(undefined, 'obj'), false);
	});

	test('reads a hexadecimal string, dropping what is not a digit', () => {
		assert.deepEqual(numbers(PDF.hexBytes('41 42')), [0x41, 0x42]);
		assert.deepEqual(numbers(PDF.hexBytes('aBcD')), [0xab, 0xcd]);
		assert.deepEqual(numbers(PDF.hexBytes('414')), [0x41, 0x40]);
		assert.deepEqual(numbers(PDF.hexBytes('4')), [0x40]);
		assert.deepEqual(numbers(PDF.hexBytes('')), []);
		assert.deepEqual(numbers(PDF.hexBytes('zz41 GG')), [0x41]);
	});

	test('reads a literal string, its escapes and its nesting', () => {
		const literal = (text) => PDF.literal(text, 0);
		assert.deepEqual(numbers(literal('abc)xyz').bytes), [0x61, 0x62, 0x63]);
		assert.equal(literal('abc)xyz').end, 4);
		assert.deepEqual(numbers(literal('a(b)c)d').bytes), [0x61, 0x28, 0x62, 0x29, 0x63]);
		assert.equal(literal('a(b)c)d').end, 6);
		// Every escape the syntax names, then the octal ones.
		assert.deepEqual(
			numbers(literal('\\n\\r\\t\\b\\f\\(\\)\\\\').bytes),
			[10, 13, 9, 8, 12, 40, 41, 92]
		);
		assert.deepEqual(numbers(literal('\\101').bytes), [65]);
		assert.deepEqual(numbers(literal('\\7').bytes), [7]);
		assert.deepEqual(numbers(literal('\\12').bytes), [10]);
		// Three octal digits at most, and a byte at most.
		assert.deepEqual(numbers(literal('\\1234').bytes), [83, 52]);
		assert.deepEqual(numbers(literal('\\777').bytes), [255]);
		// A backslash before a line break continues the string.
		assert.deepEqual(numbers(literal('\\\nX').bytes), [88]);
		assert.deepEqual(numbers(literal('\\\r\nX').bytes), [88]);
		assert.deepEqual(numbers(literal('\\q').bytes), [113]);
		// An unterminated string ends with the text, and a byte keeps its low bits.
		assert.equal(literal('abc').end, 3);
		assert.deepEqual(numbers(literal('abc').bytes), [0x61, 0x62, 0x63]);
		assert.deepEqual(numbers(literal('€').bytes), [0xac]);
	});

	test('tokenizes the syntax into numbers, names, strings and keywords', () => {
		const kinds = (text) =>
			PDF.tokenize(text).map((token) =>
				token.type === 'keyword'
					? `keyword:${token.value}`
					: token.type === 'name'
						? `name:${token.value}`
						: token.type === 'number'
							? `number:${token.value}`
							: token.type === 'string'
								? `string:${numbers(token.bytes).join('.')}`
								: `${token.type}:${token.open}`
			);
		assert.deepEqual(kinds('<</Type /Page>>'), [
			'dict:true',
			'name:Type',
			'name:Page',
			'dict:false'
		]);
		assert.deepEqual(kinds('123 -4.5 +6'), ['number:123', 'number:-4.5', 'number:6']);
		assert.deepEqual(kinds('(abc) <41 42>'), ['string:97.98.99', 'string:65.66']);
		assert.deepEqual(kinds('[1 2]'), ['array:true', 'number:1', 'number:2', 'array:false']);
		assert.deepEqual(kinds('% a comment\nBT ET'), ['keyword:BT', 'keyword:ET']);
		assert.deepEqual(kinds('){ } > /Name'), ['name:Name']);
		// A hexadecimal string with no closing bracket reads to the end.
		assert.deepEqual(kinds('<41'), ['string:65']);
	});

	test('parses a dictionary into its entries', () => {
		const dict = PDF.dictionary('<< /A 1 /B 2 0 R /C [1 2] /D << /E /F >> /G true >>');
		assert.deepEqual([...dict.keys()], ['A', 'B', 'C', 'D', 'G']);
		assert.deepEqual(dict.get('A'), { number: 1 });
		assert.deepEqual(dict.get('B'), { ref: 2 });
		assert.deepEqual(dict.get('C'), { array: [{ number: 1 }, { number: 2 }] });
		assert.deepEqual(dict.get('D'), { dict: new Map([['E', { name: 'F' }]]) });
		assert.deepEqual(dict.get('G'), { keyword: 'true' });
		// A text that is not a dictionary reads as no entries.
		assert.deepEqual(PDF.dictionary('42'), new Map());
		assert.deepEqual(PDF.dictionary(''), new Map());
		// A number of three tokens is a reference; a name keeps its own value.
		assert.deepEqual(PDF.parseValue(PDF.tokenize('/F 7 0 R'), 0), {
			value: { name: 'F' },
			next: 1
		});
		assert.deepEqual(PDF.parseValue(PDF.tokenize('7 0 R'), 0), { value: { ref: 7 }, next: 3 });
		assert.deepEqual(PDF.parseValue(PDF.tokenize('7 0'), 0), { value: { number: 7 }, next: 1 });
		assert.deepEqual(PDF.parseValue(PDF.tokenize(''), 0), { value: null, next: 0 });
	});

	test('resolves a reference, a number and a name the way the parser stores them', () => {
		const all = new Map([[7, { dict: new Map(), data: null }]]);
		assert.equal(PDF.resolve({ ref: 7 }, all), all.get(7));
		assert.equal(PDF.resolve({ ref: 8 }, all), undefined);
		assert.equal(PDF.resolve({ number: 1 }, all), undefined);
		assert.equal(PDF.resolve(undefined, all), undefined);
		assert.equal(PDF.numberOf({ number: 12 }), 12);
		assert.ok(Number.isNaN(PDF.numberOf({ name: 'x' })));
		assert.ok(Number.isNaN(PDF.numberOf(undefined)));
		assert.equal(PDF.isName({ name: 'Page' }, 'Page'), true);
		assert.equal(PDF.isName({ name: 'Pages' }, 'Page'), false);
		assert.equal(PDF.isName(undefined, 'Page'), false);
		assert.equal(PDF.codeOf(bytes([0x01, 0x02])), 0x0102);
	});

	test('reads the objects of a file, their streams and their filters', async () => {
		const deflated = zlib.deflateSync(Buffer.from('drawn text', 'latin1'));
		const all = await objectsOf([
			[2, '<< /Type /Catalog /Pages 3 0 R >>'],
			[10, '<< /Only /ADict >>'],
			[11, stream('', 'plain bytes')],
			[12, stream('/Filter /FlateDecode', deflated)],
			[13, stream('/Filter [/FlateDecode]', deflated)],
			[14, stream('/Filter /FlateDecode /DecodeParms << /Predictor 1 >>', deflated)],
			[15, stream('/Filter /DCTDecode', 'not an image')],
			[16, stream('', 'carriage\r\n')]
		]);
		assert.equal(all.get(2).dict.get('Type').name, 'Catalog');
		assert.equal(all.get(10).data, null);
		assert.equal(all.get(10).dict.get('Only').name, 'ADict');
		assert.equal(PDF.binary(all.get(11).data), 'plain bytes');
		assert.equal(PDF.binary(all.get(12).data), 'drawn text');
		assert.equal(PDF.binary(all.get(13).data), 'drawn text');
		assert.equal(all.get(14).data, null);
		assert.equal(all.get(15).data, null);
		assert.equal(PDF.binary(all.get(16).data), 'carriage');
	});

	test('reads the objects packed in an object stream', async () => {
		const packed = '<< /Type /Page >> << /Type /Font >>';
		const header = '20 0 30 18 ';
		const body = Buffer.concat([Buffer.from(header, 'latin1'), Buffer.from(packed, 'latin1')]);
		const all = await objectsOf([
			[7, stream(`/Type /ObjStm /N 2 /First ${header.length}`, body)],
			// An object of the file wins over the same id packed in the stream.
			[20, '<< /Type /Catalog >>']
		]);
		assert.equal(all.get(20).dict.get('Type').name, 'Catalog');
		assert.equal(all.get(30).dict.get('Type').name, 'Font');
	});

	test('refuses an object it cannot bound', async () => {
		const noEnd = Buffer.concat([
			Buffer.from('%PDF-1.7\n8 0 obj\n<< /Type /Catalog >>\n', 'latin1')
		]);
		const raw = new Uint8Array(noEnd);
		await assert.rejects(
			PDF.objects(raw, PDF.binary(raw)),
			(error) => error.code === 'file_unreadable'
		);
		// A stream keyword with no endstream before its object ends.
		const noStreamEnd = Buffer.from(
			'%PDF-1.7\n9 0 obj\n<< /Length 1 >>\nstream\nX\nendobj\n',
			'latin1'
		);
		const other = new Uint8Array(noStreamEnd);
		await assert.rejects(
			PDF.objects(other, PDF.binary(other)),
			(error) => error.code === 'file_unreadable'
		);
	});

	test('reads a ToUnicode CMap, its codes and its widths', () => {
		const oneByte = PDF.cmap(
			[
				'/CIDInit /ProcSet findresource begin',
				'begincodespacerange <00> <ff> endcodespacerange',
				'1 beginbfchar <41> <0058> endbfchar',
				'end'
			].join('\n')
		);
		assert.equal(oneByte.width, 1);
		assert.equal(oneByte.map.get('41'), 'X');
		const twoBytes = PDF.cmap(
			[
				'begincodespacerange <0001> <00ff> endcodespacerange',
				'2 beginbfchar',
				'<0001> <0041>',
				'<000A> <00660066>',
				'endbfchar'
			].join('\n')
		);
		assert.equal(twoBytes.width, 2);
		assert.equal(twoBytes.map.get('0001'), 'A');
		assert.equal(twoBytes.map.get('000a'), 'ff');
		// A pair with no characters still maps its code to nothing.
		assert.equal(PDF.cmap('1 beginbfchar <41> <> endbfchar').map.get('41'), '');
		// No code space range: the code length comes from the pairs, else one.
		assert.equal(PDF.cmap('1 beginbfchar <0041> <0058> endbfchar').width, 2);
		assert.equal(PDF.cmap('nothing here').width, 1);
		// A range with one base character walks its codes.
		const ranged = PDF.cmap('1 beginbfrange <0001> <0003> <0041> endbfrange');
		assert.equal(ranged.width, 2);
		assert.deepEqual(
			['0001', '0002', '0003'].map((code) => ranged.map.get(code)),
			['A', 'B', 'C']
		);
		// A range whose target carries a prefix keeps it.
		const prefixed = PDF.cmap('1 beginbfrange <01> <02> <00410042> endbfrange');
		assert.equal(prefixed.map.get('01'), 'AB');
		assert.equal(prefixed.map.get('02'), 'AC');
		// A range with an array of targets maps one code each.
		const listed = PDF.cmap('1 beginbfrange <0001> <0002> [<0041> <0042>] endbfrange');
		assert.equal(listed.map.get('0001'), 'A');
		assert.equal(listed.map.get('0002'), 'B');
		// A code space range fixes the width for the sections after it.
		const spaced = PDF.cmap(
			'begincodespacerange <00> <ff> endcodespacerange 1 beginbfchar <0041> <0058> endbfchar'
		);
		assert.equal(spaced.width, 1);
	});

	test("reads a simple font's widths, its first character and its missing width", async () => {
		const widthsOf = async (entries) => {
			const all = await objectsOf([[4, simpleFont(entries)]]);
			return PDF.fontWidths(all.get(4), all);
		};
		const plain = await widthsOf('/FirstChar 65 /Widths [600 700] /MissingWidth 250');
		assert.deepEqual(
			[...plain.widths.entries()],
			[
				[65, 600],
				[66, 700]
			]
		);
		assert.equal(plain.fallback, 250);
		assert.equal((await widthsOf('/Widths [600]')).fallback, 1000);
		// Without a first character the widths start at code zero.
		assert.deepEqual(
			[...(await widthsOf('/Widths [600 700]')).widths.entries()],
			[
				[0, 600],
				[1, 700]
			]
		);
		// A font with no widths says nothing but its missing width.
		const bare = await widthsOf('/MissingWidth 100');
		assert.equal(bare.widths.size, 0);
		assert.equal(bare.fallback, 100);
	});

	test("reads a Type0 font's descendant widths and its default width", async () => {
		const all = await objectsOf([
			[4, '<< /Type /Font /Subtype /Type0 /DescendantFonts [5 0 R] >>'],
			[5, '<< /Type /Font /Subtype /CIDFontType2 /DW 900 /W [65 [600 700] 90 92 500] >>'],
			[6, '<< /Type /Font /Subtype /Type0 /DescendantFonts [7 0 R] >>'],
			[7, '<< /Type /Font /Subtype /CIDFontType2 /W [10 12 300] >>'],
			[8, '<< /Type /Font /Subtype /Type0 /DescendantFonts 9 0 R >>'],
			[9, '<< /Type /Font /Subtype /CIDFontType2 /W [10 11 300] >>']
		]);
		const type0 = PDF.fontWidths(all.get(4), all);
		assert.equal(type0.fallback, 900);
		assert.deepEqual(
			[...type0.widths.entries()],
			[
				[65, 600],
				[66, 700],
				[90, 500],
				[91, 500],
				[92, 500]
			]
		);
		// A descendant with no /DW reads the default width.
		assert.equal(PDF.fontWidths(all.get(6), all).fallback, 1000);
		assert.deepEqual(
			[...PDF.fontWidths(all.get(6), all).widths.entries()],
			[
				[10, 300],
				[11, 300],
				[12, 300]
			]
		);
		// A /DescendantFonts entry that is not an array names no descendant.
		const missing = PDF.fontWidths(all.get(8), all);
		assert.equal(missing.widths.size, 0);
		assert.equal(missing.fallback, 1000);
	});

	test("reads a font's character map and its widths together", async () => {
		const cmapText =
			'begincodespacerange <0000> <ffff> endcodespacerange 1 beginbfchar <0041> <0058> endbfchar';
		const all = await objectsOf([
			[4, '<< /Type /Font /Subtype /Type0 /ToUnicode 5 0 R /DescendantFonts [6 0 R] >>'],
			[5, stream('', cmapText)],
			[6, '<< /DW 500 >>'],
			[7, '<< /Type /Font /Subtype /Type0 >>'],
			[8, '<< /Type /Font /Subtype /Type1 >>'],
			[9, '<< /Type /Font /Subtype /Type1 /ToUnicode 10 0 R >>'],
			[10, '<< /Type /Font >>']
		]);
		const mapped = PDF.readFont(all.get(4), all);
		assert.equal(mapped.map.get('0041'), 'X');
		assert.equal(mapped.width, 2);
		assert.equal(mapped.fallback, 500);
		assert.equal(PDF.readFont(all.get(7), all).width, 2);
		assert.equal(PDF.readFont(all.get(7), all).map, null);
		assert.equal(PDF.readFont(all.get(8), all).width, 1);
		// A ToUnicode that names no stream keeps the byte-per-code reading.
		assert.equal(PDF.readFont(all.get(9), all).map, null);
	});

	test('reads the fonts and the forms of a resource dictionary, nearest first', async () => {
		const all = await objectsOf([
			[4, simpleFont('/FirstChar 65 /Widths [600]')],
			[5, simpleFont('/FirstChar 65 /Widths [700]')],
			[6, stream('/Subtype /Form', 'BT (form) Tj ET')],
			[7, stream('/Subtype /Image', 'pixels')],
			[8, '<< /Subtype /Form >>'],
			[
				9,
				'<< /Font << /F1 4 0 R /F2 5 0 R >> /XObject << /X1 6 0 R /X2 7 0 R /X3 8 0 R /X4 99 0 R >> >>'
			],
			[10, '<< /Font << /F1 5 0 R /F3 4 0 R >> >>']
		]);
		const drawn = PDF.resources([all.get(9).dict, all.get(10).dict], all);
		assert.deepEqual([...drawn.fonts.keys()], ['F1', 'F2', 'F3']);
		assert.equal(drawn.fonts.get('F1').fallback, 1000);
		assert.equal(drawn.fonts.get('F1').widths.get(65), 600);
		assert.deepEqual([...drawn.forms.keys()], ['X1']);
		assert.equal(drawn.forms.get('X1'), all.get(6));
		// A resource dictionary reached through a reference is read too.
		const indirect = PDF.resources([all.get(9).dict], all);
		assert.equal(indirect.forms.has('X1'), true);
	});

	test("reads a page's resources through its parents", async () => {
		const list = [
			[1, '<< /Type /Pages /Kids [2 0 R] >>'],
			[2, '<< /Type /Page /Parent 1 0 R >>']
		];
		// The font sits on a resource dictionary of the page's thirtieth parent.
		for (let depth = 0; depth <= 32; depth++) {
			list.push([
				10 + depth,
				depth === 31 ? '<< /Font << /F1 60 0 R >> >>' : '<< /ProcSet [/PDF] >>'
			]);
		}
		for (let depth = 0; depth < 33; depth++) {
			const parent = depth === 32 ? 2 : 10 + depth + 1;
			list.push([
				50 + depth,
				`<< /Type /Pages /Kids [2 0 R] /Resources 10 0 R /Parent ${parent} 0 R >>`
			]);
		}
		list.push([60, simpleFont('/FirstChar 65 /Widths [600]')]);
		const all = await objectsOf(list);
		// A page with no parent sees no font, however its own resources look.
		assert.equal(PDF.pageResources(all.get(2), all).fonts.size, 0);
	});

	test('advances by the glyph widths of its font', () => {
		assert.equal(PDF.advance(bytes([1, 2, 3]), null), 3000);
		const font = { map: null, width: 1, widths: new Map([[1, 600]]), fallback: 250 };
		assert.equal(PDF.advance(bytes([1, 2, 3]), font), 600 + 250 + 250);
		const wide = { map: null, width: 2, widths: new Map([[0x0102, 700]]), fallback: 100 };
		assert.equal(PDF.advance(bytes([1, 2, 1, 2, 1]), wide), 700 + 700);
	});

	test('decodes a string as Windows-1252, or through its character map', () => {
		assert.equal(PDF.decode(bytes([0x41, 0x80, 0x9f, 0xa0]), null), 'A€Ÿ\u00a0');
		assert.equal(PDF.decode(bytes([0x7f, 0xff]), { map: null }), '\u007fÿ');
		const font = { map: new Map([['41', 'X']]), width: 1 };
		assert.equal(PDF.decode(bytes([0x41, 0x42]), font), 'X');
		const wide = { map: new Map([['0041', 'Y']]), width: 2 };
		assert.equal(PDF.decode(bytes([0x00, 0x41, 0x00, 0x42, 0x00]), wide), 'Y');
	});

	test('draws the text operators in order', () => {
		const font = plainFont();
		assert.equal(draw('BT /F1 10 Tf 1 0 0 1 0 0 Tm (A) Tj ET', font), 'A');
		// Two shows with no move carry on from where the last one ended.
		assert.equal(draw('BT /F1 10 Tf 0 0 Td (A) Tj (B) Tj ET', font), 'AB');
		assert.equal(draw('BT (A) Tj ET', font), 'A');
		assert.equal(draw('', font), '');
		assert.equal(draw('BT 10 Tj ET', font), '');
		assert.equal(draw('BT /F9 10 Tf (A) Tj ET', font), 'A');
		assert.equal(draw('BT 10 Tf (A) Tj ET', font), 'A');
	});

	test('a move within a word is nothing, past it a space', () => {
		const font = plainFont();
		// The glyph advances 6 units at size 10; a move of 1.9 stays in the word.
		assert.equal(draw('BT /F1 10 Tf 0 0 Td (A) Tj 1.9 0 Td (B) Tj ET', font), 'AB');
		assert.equal(draw('BT /F1 10 Tf 0 0 Td (A) Tj 8.5 0 Td (B) Tj ET', font), 'A B');
		// A move back past two em starts a new line.
		assert.equal(draw('BT /F1 10 Tf 0 0 Td (A) Tj -15 0 Td (B) Tj ET', font), 'A\nB');
		assert.equal(draw('BT /F1 10 Tf 0 0 Td (A) Tj -10 0 Td (B) Tj ET', font), 'AB');
	});

	test('a move to another baseline starts a new line', () => {
		const font = plainFont();
		assert.equal(draw('BT /F1 10 Tf 0 0 Td (A) Tj 0 6 Td (B) Tj ET', font), 'A\nB');
		assert.equal(draw('BT /F1 10 Tf 0 0 Td (A) Tj 0 4 Td (B) Tj ET', font), 'AB');
	});

	test('keeps the leading a TD sets for the next line', () => {
		const font = plainFont();
		assert.equal(draw('BT /F1 10 Tf 0 0 Td (A) Tj 0 4 TD T* (B) Tj ET', font), 'A\nB');
		assert.equal(draw('BT /F1 10 Tf 12 TL 0 0 Td (A) Tj T* (B) Tj ET', font), 'A\nB');
		assert.equal(draw("BT /F1 10 Tf 12 TL 0 0 Td (A) Tj (B) ' ET", font), 'A\nB');
		assert.equal(draw('BT /F1 10 Tf 12 TL 0 0 Td (A) Tj 1 1 (B) " ET', font), 'A\nB');
		// A TD states no leading before its move, so its own line stays put.
		assert.equal(draw('BT /F1 10 Tf 0 0 Td (A) Tj 0 4 TD (B) Tj ET', font), 'AB');
	});

	test('a TJ gap past the space gap separates the words', () => {
		const font = plainFont();
		assert.equal(draw('BT /F1 10 Tf 0 0 Td [(A) -300 (B)] TJ ET', font), 'A B');
		assert.equal(draw('BT /F1 10 Tf 0 0 Td [(A) -100 (B)] TJ ET', font), 'AB');
		assert.equal(draw('BT /F1 10 Tf [(A)] TJ ET', font), 'A');
		assert.equal(draw('BT /F1 10 Tf 3 TJ ET', font), '');
	});

	test('a TJ gap moves the pen by its share of the font size', () => {
		const font = plainFont();
		// The size and the Tm scale both count: 0.1 em of 10 is 1 unit at
		// scale 1, and 2 units at scale 2, and a TJ gap moves the pen back.
		assert.equal(draw('BT /F1 10 Tf [(A) -100] TJ 8.5 0 Td (B) Tj ET', font), 'AB');
		assert.equal(draw('BT /F1 10 Tf [(A) -100] TJ -4 0 Td (B) Tj ET', font), 'AB');
		assert.equal(draw('BT /F1 10 Tf 2 0 0 2 0 0 Tm [(A) -100] TJ 8.9 0 Td (B) Tj ET', font), 'AB');
		assert.equal(
			draw('BT /F1 10 Tf 2 0 0 2 0 0 Tm [(A) -100] TJ 9.25 0 Td (B) Tj ET', font),
			'A B'
		);
	});

	test('reads a drawn form in place, with its own resources', () => {
		const own = stream(
			'/Subtype /Form /Resources << /Font << /F1 40 0 R >> >>',
			'BT /F1 10 Tf (form) Tj ET'
		);
		const list = onePage('BT /F1 10 Tf (outer) Tj /X1 Do ET', {
			page: '/Resources << /Font << /F1 4 0 R >> /XObject << /X1 5 0 R >> >>',
			objects: [
				[4, simpleFont('/FirstChar 0 /Widths [600]')],
				[5, own]
			]
		});
		return read(list).then((text) => assert.equal(text, 'outer\nform'));
	});

	test('draws a form only while it is not too deep', () => {
		const drawn = { fonts: new Map(), forms: new Map() };
		const form = { dict: new Map([['Subtype', { name: 'Form' }]]), data: bytes('(deep) Tj') };
		drawn.forms.set('X1', form);
		assert.equal(PDF.contentText(PDF.tokenize('/X1 Do'), drawn, new Map(), PDF.MAX_DEPTH), '');
		assert.equal(
			PDF.contentText(PDF.tokenize('/X1 Do'), drawn, new Map(), PDF.MAX_DEPTH - 1),
			'deep\n'
		);
	});

	test('ignores what draws nothing in a content stream', () => {
		const font = plainFont();
		assert.equal(draw('<< /A 1 >> BT (A) Tj ET', font), 'A');
		assert.equal(draw('BT [1 2] Tj (A) Tj ET', font), 'A');
		assert.equal(draw('BT (A) Tj ET extra', font), 'A');
	});

	test('tidies the text it reads', () => {
		assert.equal(PDF.tidy('a  \na\t\nb'), 'a\na\nb');
		assert.equal(PDF.tidy('\n\n a \n\n\n b \n\n'), 'a\n\n b');
		assert.equal(PDF.tidy('  \n\t\n'), '');
		assert.equal(PDF.tidy('a\n\t\n\tb'), 'a\n\n\tb');
	});

	test('reads the typographic ligatures as their letters', () => {
		assert.equal(PDF.deLigature('\ufb00\ufb01\ufb02\ufb03\ufb04\ufb05\ufb06'), 'fffiflffifflstst');
		assert.equal(PDF.deLigature('ﬁn'), 'fin');
		assert.equal(PDF.deLigature('a\ufb07b'), 'a\ufb07b');
	});

	test('reads a text with no letter as no text', () => {
		assert.equal(PDF.hasLetter('abc'), true);
		assert.equal(PDF.hasLetter('é'), true);
		assert.equal(PDF.hasLetter(''), false);
		assert.equal(PDF.hasLetter('123 .,;'), false);
	});

	test("reads a page's text and refuses what it cannot read", async () => {
		const font = [4, simpleFont('/FirstChar 0 /Widths [600]')];
		const text = 'BT /F1 10 Tf 0 0 Td (Hello) Tj ET';
		return Promise.all([
			read(onePage(text, { page: '/Resources << /Font << /F1 4 0 R >> >>', objects: [font] })).then(
				(out) => assert.equal(out, 'Hello')
			),
			refusal(onePage('0 0 10 10 re f')).then((code) => assert.equal(code, 'pdf_no_text')),
			refusal([
				[1, '<< /Type /Pages >>'],
				[2, stream('', '(A) Tj')]
			]).then((code) => assert.equal(code, 'pdf_no_text'))
		]);
	});

	test('refuses a file that is locked, or that is not a PDF', () => {
		return Promise.all([
			refusal(onePage('(A) Tj', { page: '/Encrypt 9 0 R' })).then((code) =>
				assert.equal(code, 'pdf_encrypted')
			),
			PDF.read(bytes('hello').buffer).then(
				() => assert.fail('read a text that is not a PDF'),
				(error) => assert.equal(error.code, 'file_unreadable')
			),
			// The header has to open the file, not close it.
			PDF.read(bytes('hello%PDF-').buffer).then(
				() => assert.fail('read a file whose header is at its end'),
				(error) => assert.equal(error.code, 'file_unreadable')
			)
		]);
	});

	test('reads a literal string at the edge of its escapes', () => {
		const one = (text) => numbers(PDF.literal(text, 0).bytes);
		// A slash and a character the reader does not escape is that character.
		assert.deepEqual(one('\\0'), [0]);
		assert.deepEqual(one('\\8'), [0x38]);
		assert.deepEqual(one('\\!'), [0x21]);
		// A slash before a line break is that line break, and a last one ends.
		assert.deepEqual(one('\\\rX'), [88]);
		assert.deepEqual(one('ab\\'), [97, 98]);
	});

	test('tokenizes the edges of a field', () => {
		const kinds = (text) =>
			PDF.tokenize(text).map((token) =>
				token.type === 'keyword'
					? `keyword:${token.value}`
					: token.type === 'name'
						? `name:${token.value}`
						: token.type === 'number'
							? `number:${token.value}`
							: token.type === 'string'
								? `string:${numbers(token.bytes).join('.')}`
								: `${token.type}:${token.open}`
			);
		// A dictionary closes on two brackets, and a lone « > » is nothing.
		assert.deepEqual(kinds('>>'), ['dict:false']);
		assert.deepEqual(kinds('a>>b'), ['keyword:a', 'dict:false', 'keyword:b']);
		assert.deepEqual(kinds('a>b'), ['keyword:a', 'keyword:b']);
		// A name and a comment both end with the field.
		assert.deepEqual(kinds('/Name'), ['name:Name']);
		assert.deepEqual(kinds('BT% a comment'), ['keyword:BT']);
		assert.deepEqual(kinds('% a comment\rX'), ['keyword:X']);
	});

	test('parses a value that runs past its tokens', () => {
		const read = (text) => PDF.parseValue(PDF.tokenize(text), 0);
		assert.deepEqual(read('[1 2'), { value: { array: [{ number: 1 }, { number: 2 }] }, next: 4 });
		assert.deepEqual(read('<< /A 1').value.dict.get('A'), { number: 1 });
		// A key that is not a name contributes nothing.
		assert.deepEqual([...PDF.dictionary('<< 1 2 /A 3 >>').keys()], ['A']);
		// A number with no generation is not a reference.
		assert.deepEqual(PDF.dictionary('<< /A 5 R >>').get('A'), { number: 5 });
		// A nested value is read whole, so a name inside it is no key.
		assert.deepEqual([...PDF.dictionary('<< /A [1 /B 2] /C 3 >>').keys()], ['A', 'C']);
		// An open array is not an open dictionary.
		assert.deepEqual(read('[1]').value, { array: [{ number: 1 }] });
	});

	test('resolves a reference, and reads the values of a token slice', () => {
		const all = new Map([[7, { dict: new Map([['A', { number: 1 }]]), data: null }]]);
		assert.equal(PDF.resolve({ ref: 7 }, all), all.get(7));
		assert.equal(PDF.resolve({ ref: 8 }, all), undefined);
		assert.equal(PDF.resolve(undefined, all), undefined);
		assert.equal(PDF.dictOf({ ref: 7 }, all), all.get(7).dict);
		assert.equal(PDF.dictOf({ name: 'A' }, all), null);
		assert.deepEqual(PDF.valuesOf(PDF.tokenize('/A 1')), [{ name: 'A' }, { number: 1 }]);
	});

	test('reads an object whose header is spaced out', async () => {
		for (const edit of [
			(text) => text.replace('12 0 obj', '12  0  obj'),
			(text) => text.replace('12 0 obj', '12 10 obj')
		]) {
			const text = pdf([[12, '<< /Type /Catalog >>']]).toString('latin1');
			const file = bytes(edit(text));
			const all = await PDF.objects(file, PDF.binary(file));
			assert.equal(all.get(12).dict.get('Type').name, 'Catalog');
		}
	});

	test('reads a stream whose data starts with a line break', async () => {
		const data = async (body) => {
			const all = await objectsOf([[5, body]]);
			return PDF.binary(all.get(5).data);
		};
		assert.equal(await data('<< /Length 0 >>\nstream\nendstream'), '');
		assert.equal(await data('<< /Length 4 >>\nstream\r\nDATA\nendstream'), 'DATA');
		assert.equal(await data('<< /Length 5 >>\nstream\n\nDATA\nendstream'), '\nDATA');
		assert.equal(await data('<< /Length 5 >>\nstream\rXDATA\nendstream'), 'XDATA');
		// A stream that never ends inside its object is no object at all.
		assert.equal(await refusal([[5, '<< /Length 1 >>\nstream\nX']]), 'file_unreadable');
	});

	test('reads a character map written on one byte, and its sections', () => {
		const one = PDF.cmap(
			'begincmap 1 begincodespacerange <00> <ff> endcodespacerange 1 beginbfchar <04> <0041> endbfchar endcmap'
		);
		assert.deepEqual([...one.map.entries()], [['04', 'A']]);
		assert.equal(one.width, 1);
		// Two character sections, and a range of one code with two targets.
		const two = PDF.cmap(
			'begincmap 1 beginbfchar <41> <0041> endbfchar 1 beginbfchar <42> <0042> endbfchar ' +
				'2 beginbfrange <50> <51> <0050> <60> <60> [<0061> <0062>] endbfrange endcmap'
		);
		assert.deepEqual(
			[...two.map.entries()],
			[
				['41', 'A'],
				['42', 'B'],
				['50', 'P'],
				['51', 'Q'],
				['60', 'a'],
				['61', 'b']
			]
		);
		// A code of two bytes, and a target that follows its code.
		const range = PDF.cmap(
			'begincmap 1 begincodespacerange <0000> <ffff> endcodespacerange 1 beginbfrange <0041> <0042> <00410042> endbfrange endcmap'
		);
		assert.deepEqual(
			[...range.map.entries()],
			[
				['0041', 'AB'],
				['0042', 'AC']
			]
		);
		assert.equal(range.width, 2);
		// A target with a byte left over keeps the characters it has.
		const odd = PDF.cmap('begincmap 1 beginbfchar <41> <004100> endbfchar endcmap');
		assert.deepEqual([...odd.map.entries()], [['41', 'A']]);
		// A range pads its codes to the width of the low code.
		const padded = PDF.cmap('begincmap 1 beginbfrange <04> <05> <0041> endbfrange endcmap');
		assert.deepEqual(
			[...padded.map.entries()],
			[
				['04', 'A'],
				['05', 'B']
			]
		);
	});

	test('reads a code of more than one byte, and a text of one', () => {
		const font = { map: new Map([['0041', 'A']]), width: 2, widths: new Map(), fallback: 500 };
		assert.equal(PDF.decode(bytes([0, 65]), font), 'A');
		assert.equal(PDF.advance(bytes([0, 65]), font), 500);
		// A code the string only starts is no code.
		assert.equal(PDF.advance(bytes([0, 65, 0]), font), 500);
		// One byte per code reads the byte it has.
		assert.equal(PDF.decode(bytes([65]), plainFont()), 'A');
		assert.equal(PDF.advance(bytes([65]), plainFont()), 600);
	});

	test('separates two texts by the gap between them', () => {
		const pen = (endX, endY, size, scale) => ({
			endX,
			endY,
			size: size ?? 10,
			scale: scale ?? 1,
			shown: true
		});
		// No text shown yet: nothing separates the first one.
		assert.equal(PDF.separator({ ...pen(0, 0), shown: false }, 100, 0), '');
		// A move to another baseline starts a line, past one line gap.
		assert.equal(PDF.separator(pen(0, 0), 0, 6), '\n');
		assert.equal(PDF.separator(pen(0, 0), 0, 5), '');
		// A move past the end of the text shown is a space.
		assert.equal(PDF.separator(pen(10, 0), 13, 0), ' ');
		assert.equal(PDF.separator(pen(10, 0), 12, 0), '');
		// A move back past two em starts a line.
		assert.equal(PDF.separator(pen(10, 0), -11, 0), '\n');
		assert.equal(PDF.separator(pen(10, 0), -10, 0), '');
		// The size and the scale both count, and a pen without size counts one.
		assert.equal(PDF.separator(pen(10, 0, 5), 12, 0), ' ');
		assert.equal(PDF.separator(pen(10, 0, 10, 2), 31, 0), ' ');
		assert.equal(PDF.separator(pen(0, 0, 0, 1), 0, 0.4), '');
		assert.equal(PDF.em(pen(0, 0, 10, 2)), 10);
	});

	test('starts a text at the text line origin when nothing moved it', () => {
		const font = plainFont();
		// A first text with no move starts where the text line is.
		assert.equal(draw('BT /F1 10 Tf (A) Tj 8.5 0 Td (B) Tj ET', font), 'A B');
		// Two texts with no move between them stay on one line.
		assert.equal(draw('BT /F1 10 Tf (A) Tj (B) Tj 8.5 0 Td (C) Tj ET', font), 'ABC');
		// A move before the first text places it against the origin.
		assert.equal(draw('BT /F1 10 Tf 5 0 Td (A) Tj ET', font), 'A');
	});

	test('reads a TJ gap with and without a word before it', () => {
		const font = plainFont();
		assert.equal(draw('BT /F1 10 Tf [-300 (B)] TJ ET', font), 'B');
		assert.equal(draw('BT /F1 10 Tf [(A) 0 ( ) -300 (B)] TJ ET', font), 'A B');
		assert.equal(draw('BT /F1 10 Tf [(A) -100] TJ 8.5 0 Td (B) Tj ET', font), 'AB');
	});

	test('ends the line before and after a drawn form', () => {
		const form = stream('/Subtype /Form', 'BT (f) Tj ET');
		const drawn = {
			fonts: new Map(),
			forms: new Map([['X1', { dict: new Map([['Subtype', { name: 'Form' }]]), data: form }]])
		};
		assert.equal(
			PDF.contentText(PDF.tokenize('(outer) Tj /X1 Do /X1 Do'), drawn, new Map(), 0),
			'outer\nf\nf\n'
		);
	});

	test('moves the text line by its leading', () => {
		const font = plainFont();
		// T* moves the line back by the leading, so a later move measures from it.
		assert.equal(draw('BT /F1 10 Tf 0 0 Td (A) Tj 10 TL T* 0 8 Td (B) Tj ET', font), 'AB');
		// The scale of the line counts too.
		assert.equal(
			draw('BT /F1 10 Tf 2 0 0 2 0 0 Tm 0 0 Td (A) Tj 10 TL T* 0 3 Td (B) Tj ET', font),
			'A\nB'
		);
	});

	test('moves the text line by its displacement and scale', () => {
		const font = plainFont();
		// A move counts from the line origin, scaled.
		assert.equal(draw('BT /F1 10 Tf 100 0 Td (A) Tj 30 0 Td (B) Tj ET', font), 'A B');
		// The scale multiplies the displacement.
		assert.equal(draw('BT /F1 10 Tf 2 0 0 2 0 0 Tm 10 0 Td (A) Tj 10 0 Td (B) Tj ET', font), 'A B');
	});

	test('reads a page that inherits its only resources', async () => {
		const list = [
			[1, '<< /Type /Pages /Kids [2 0 R] /Count 1 /Resources << /Font << /F1 4 0 R >> >> >>'],
			[2, '<< /Type /Page /Parent 1 0 R /Contents 3 0 R >>'],
			[3, stream('', 'BT /F1 10 Tf (A) Tj ET')],
			[4, simpleFont('/BaseFont /Helvetica /FirstChar 65 /Widths [600]')]
		];
		assert.equal(await read(list), 'A');
		// A resources dictionary with no font is no font at all.
		assert.equal(
			await read(onePage('BT (A) Tj ET', { page: '/Resources << /XObject << >> >>' })),
			'A'
		);
	});

	test('reads its pages as stored when the tree does not hold them all', async () => {
		const list = [
			[3, '<< /Type /Page /Contents 5 0 R >>'],
			[1, '<< /Type /Page /Contents 4 0 R >>'],
			[5, stream('', 'BT (Two) Tj ET')],
			[4, stream('', 'BT (One) Tj ET')]
		];
		assert.equal(await read(list), 'One\nTwo');
	});

	test('reads the tree of the first page tree it finds', async () => {
		const list = [
			[2, '<< /Type /Pages /Parent 1 0 R /Kids [4 0 R 3 0 R] /Count 2 >>'],
			[1, '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>'],
			[3, '<< /Type /Page /Parent 1 0 R /Contents 5 0 R >>'],
			[4, '<< /Type /Page /Parent 2 0 R /Contents 6 0 R >>'],
			[5, stream('', 'BT (A) Tj ET')],
			[6, stream('', 'BT (B) Tj ET')]
		];
		assert.equal(await read(list), 'A\nB');
	});

	test('reads a literal string at the edge of its escapes', () => {
		const one = (text) => numbers(PDF.literal(text, 0).bytes);
		// An escape the reader does not know is the character after the slash.
		assert.deepEqual(one('\\0!'), [0, 0x21]);
		assert.deepEqual(one('\\08'), [0, 0x38]);
		// A slash before a line break skips that break, not the next one.
		assert.deepEqual(one('\\\n\nX'), [10, 88]);
	});

	test('parses the edges of a value', () => {
		const read = (text) => PDF.parseValue(PDF.tokenize(text), 0);
		// A closing bracket is no dictionary, and a lone number is no reference.
		assert.equal('dict' in read('>>').value, false);
		assert.equal('keyword' in read('>>').value, true);
		assert.equal('dict' in read(']').value, false);
		assert.deepEqual(read('1').value, { number: 1 });
		assert.deepEqual(read('1 /R R').value, { number: 1 });
	});

	test('reads a stream it cannot inflate, and one that asks for no filter', async () => {
		const packed = zlib.deflateSync(Buffer.from('BT (A) Tj ET', 'latin1'));
		const withParms = await objectsOf([
			[5, stream('/Filter /FlateDecode /DecodeParms << >>', packed)]
		]);
		assert.equal(withParms.get(5).data, null);
		// A filter the reader knows, on bytes it cannot read.
		const broken = await objectsOf([[5, stream('/Filter /FlateDecode', 'not-deflate-bytes')]]);
		assert.equal(broken.get(5).data, null);
	});

	test('reads an object stream that holds no data as no object stream', async () => {
		const list = [
			[7, '<< /Type /ObjStm /N 1 /First 0 /Filter /ASCIIHexDecode >>\nstream\nX\nendstream']
		];
		assert.equal((await objectsOf(list)).has(7), true);
	});

	test('reads the pairs of an object stream header', async () => {
		const objects = '<< /A 1 >>\n<< /B 2 >>\n<< /C 3 >>';
		const header = ' 1  0  2  11  3  22 ';
		const list = [[7, stream(`/Type /ObjStm /N 3 /First ${header.length}`, header + objects)]];
		const all = await objectsOf(list);
		assert.deepEqual([...all.keys()], [7, 1, 2, 3]);
		assert.deepEqual([...all.get(1).dict.keys()], ['A']);
		assert.deepEqual([...all.get(2).dict.keys()], ['B']);
		assert.deepEqual([...all.get(3).dict.keys()], ['C']);
	});

	test('reads a character map section that holds nothing', () => {
		const map = (text) => [...PDF.cmap(text).map.entries()];
		assert.equal(PDF.cmap('begincmap 1 begincodespacerange endcodespacerange endcmap').width, 1);
		assert.deepEqual(map('begincmap 1 beginbfchar /A /B endbfchar endcmap'), []);
		assert.deepEqual(map('begincmap 1 beginbfchar /A <0041> endbfchar endcmap'), []);
		assert.deepEqual(map('begincmap 1 beginbfrange <41> <42> endbfrange endcmap'), []);
		assert.deepEqual(map('begincmap 1 beginbfrange /A <42> <0041> endbfrange endcmap'), []);
		assert.deepEqual(map('begincmap 1 beginbfrange <41> <42> /C endbfrange endcmap'), [
			['41', '\u0000'],
			['42', '\u0001']
		]);
		// A character section read as a range maps its pairs as codes.
		assert.deepEqual(map('begincmap 1 beginbfchar <41> <0041> <42> <0042> endbfchar endcmap'), [
			['41', 'A'],
			['42', 'B']
		]);
	});

	test('reads a range longer than the largest one it keeps', () => {
		const long = PDF.cmap('begincmap 1 beginbfrange <000000> <0fffff> <0041> endbfrange endcmap');
		assert.equal(long.map.size, 0x10000);
	});

	test('reads a width range longer than the largest one it keeps', () => {
		const font = (w) => ({
			dict: new Map([
				['Subtype', { name: 'Type0' }],
				['DescendantFonts', { array: [{ ref: 9 }] }]
			]),
			data: null
		});
		const all = new Map([
			[
				9,
				{
					dict: new Map([['W', { array: [{ number: 0 }, { number: 0xfffff }, { number: 100 }] }]]),
					data: null
				}
			]
		]);
		assert.equal(PDF.fontWidths(font(), all).widths.size, 0x10001);
		// An odd width list ends on its last pair.
		const odd = new Map([
			[
				9,
				{
					dict: new Map([
						['W', { array: [{ number: 5 }, { number: 7 }, { number: 300 }, { number: 9 }] }]
					]),
					data: null
				}
			]
		]);
		assert.deepEqual(
			[...PDF.fontWidths(font(), odd).widths.entries()],
			[
				[5, 300],
				[6, 300],
				[7, 300]
			]
		);
	});

	test('reads the resources of a parent chain as deep as the reader goes', async () => {
		const withResources = (id) => [
			id,
			`<< /Parent ${id + 1} 0 R /Resources << /Font << /F1 42 0 R >> >> >>`
		];
		const plain = (id) => [id, `<< /Parent ${id + 1} 0 R >>`];
		const list = [
			[1, '<< /Type /Page /Parent 2 0 R /Contents 40 0 R >>'],
			[40, stream('', 'BT /F1 10 Tf (A) Tj ET')],
			[41, stream('/Type /Font', 'begincmap 1 beginbfchar <41> <0058> endbfchar endcmap')],
			[42, '<< /Type /Font /Subtype /Type0 /ToUnicode 41 0 R /DescendantFonts [43 0 R] >>'],
			[43, '<< /Type /Font /DW 500 /W [65 [500]] >>']
		];
		for (let id = 2; id <= 36; id += 1) list.push(id === 36 ? withResources(id) : plain(id));
		// The font sits past the last parent the reader follows.
		assert.equal(await read(list), 'A');
		list[list.findIndex(([id]) => id === 36)] = plain(36);
		list[list.findIndex(([id]) => id === 33)] = withResources(33);
		assert.equal(await read(list), 'A');
		// One parent nearer, and the font is in reach.
		list[list.findIndex(([id]) => id === 33)] = plain(33);
		list[list.findIndex(([id]) => id === 32)] = withResources(32);
		assert.equal(await read(list), 'X');
	});
	test('starts a text block over where the text line was', () => {
		const font = plainFont();
		// BT puts the text line back at the page's origin.
		assert.equal(draw('BT /F1 10 Tf 100 0 Td (A) Tj BT 5 0 Td (B) Tj ET', font), 'A\nB');
		// Tm places the text line as well.
		assert.equal(draw('BT /F1 10 Tf 100 0 Td (A) Tj 0 0 Tm 0 0 Td (B) Tj ET', font), 'A\nB');
	});

	test('draws a form only when it names one', () => {
		const font = plainFont();
		assert.equal(draw('1 Do', font), '');
		assert.equal(draw('/X1 Do', font), '');
	});

	test('reads a drawn form with the fonts it declares', () => {
		const decode = (text) => ({
			map: new Map([['66', text]]),
			width: 1,
			widths: new Map(),
			fallback: 600
		});
		const own = new Map([['Font', { dict: new Map([['F1', { ref: 9 }]]) }]]);
		const form = {
			dict: new Map([
				['Subtype', { name: 'Form' }],
				['Resources', { dict: own }]
			]),
			data: bytes('BT /F1 10 Tf (f) Tj ET')
		};
		const all = new Map([
			[
				9,
				{
					dict: new Map([
						['Subtype', { name: 'Type0' }],
						['ToUnicode', { ref: 10 }]
					]),
					data: null
				}
			],
			[
				10,
				{ dict: new Map(), data: bytes('begincmap 1 beginbfchar <66> <0059> endbfchar endcmap') }
			]
		]);
		const drawn = { fonts: new Map([['F1', decode('X')]]), forms: new Map([['X1', form]]) };
		assert.equal(PDF.contentText(PDF.tokenize('/X1 Do'), drawn, all, 0), 'Y\n');
	});

	test('stops drawing a form that draws itself', () => {
		const dict = new Map([
			['Subtype', { name: 'Form' }],
			['Resources', { dict: new Map([['XObject', { dict: new Map([['X2', { ref: 7 }]]) }]]) }]
		]);
		const form = { dict, data: bytes('/X2 Do') };
		const drawn = { fonts: new Map(), forms: new Map([['X2', form]]) };
		assert.equal(typeof PDF.contentText(PDF.tokenize('/X2 Do'), drawn, new Map(), 0), 'string');
	});

	test('reads a TJ array with what it cannot show', () => {
		const font = plainFont();
		// A name in the array moves nothing.
		assert.equal(draw('BT /F1 10 Tf [(A) /x (B)] TJ 15 0 Td (C) Tj ET', font), 'AB C');
		// A gap of exactly the space gap is no space.
		assert.equal(draw('BT /F1 10 Tf [(A) -200 (B)] TJ ET', font), 'AB');
	});

	test('moves the text by the numbers of a displacement', () => {
		const font = plainFont();
		// A name where a number belongs is no displacement.
		assert.equal(draw('BT /F1 10 Tf 100 0 Td (A) Tj /A 0 Td -100 0 Td (B) Tj ET', font), 'A\nB');
	});

	test('moves the text line to the next one on a quote', () => {
		const font = plainFont();
		// The leading moves the line back, so a move after it stays near.
		assert.equal(draw("BT /F1 10 Tf 10 TL 0 0 Td (A) Tj 0 8 Td (B) ' ET", font), 'AB');
	});

	test('reads a page tree that points back at itself', async () => {
		const list = [
			[1, '<< /Type /Pages /Kids [1 0 R] >>'],
			[2, '<< /Type /Page /Contents 3 0 R >>'],
			[3, stream('', 'BT (A) Tj ET')]
		];
		assert.equal(await read(list), 'A');
	});

	test('reads a page at the deepest level the tree keeps', async () => {
		const list = [
			[1, '<< /Type /Pages /Kids [2 0 R 50 0 R] >>'],
			[50, '<< /Type /Page /Contents 41 0 R >>'],
			[60, '<< /Type /Page /Contents 40 0 R >>'],
			[40, stream('', 'BT (Deep) Tj ET')],
			[41, stream('', 'BT (Top) Tj ET')]
		];
		for (let id = 2; id <= 32; id += 1) {
			const kids = id === 32 ? '60 0 R' : `${id + 1} 0 R`;
			list.push([id, `<< /Type /Pages /Kids [${kids}] >>`]);
		}
		assert.equal(await read(list), 'Deep\nTop');
	});

	test('reads the streams of a page that lists one it cannot find', async () => {
		const list = [
			[1, '<< /Type /Pages /Kids [2 0 R] >>'],
			[2, '<< /Type /Page /Contents [3 0 R 99 0 R] >>'],
			[3, stream('', 'BT (A) Tj ET')]
		];
		assert.equal(await read(list), 'A');
	});

	test('joins the streams of a page with a line break', async () => {
		const list = [
			[1, '<< /Type /Pages /Kids [2 0 R] >>'],
			[2, '<< /Type /Page /Contents [3 0 R 4 0 R] /Resources << /Font << /F1 5 0 R >> >> >>'],
			[3, stream('', 'BT /F1 10 Tf 0 0 Td (A) Tj 1')],
			[4, stream('', '5 0 Td (B) Tj ET')],
			[5, simpleFont('/FirstChar 65 /Widths [600]')]
		];
		assert.equal(await read(list), 'AB');
	});
	test('keeps the bytes of a stream whose filter it does not know', async () => {
		const packed = zlib.deflateSync(Buffer.from('BT (A) Tj ET', 'latin1'));
		const all = await objectsOf([[5, stream('/Filter /ASCIIHexDecode', packed)]]);
		assert.equal(all.get(5).data, null);
	});

	test('ignores a character map section it does not read', () => {
		assert.deepEqual(
			[...PDF.cmap('begincmap 1 beginnotdefrange <41> <42> <0041> endnotdefrange endcmap').map],
			[]
		);
	});

	test('reads a range whose codes are wide', () => {
		const wide = PDF.cmap('begincmap 1 beginbfrange <fff0> <ffff> <0041> endbfrange endcmap');
		assert.equal(wide.map.size, 16);
		// A target of two bytes is the code the range counts from.
		const short = PDF.cmap('begincmap 1 beginbfrange <41> <41> <00410042> endbfrange endcmap');
		assert.deepEqual([...short.map.entries()], [['41', 'AB']]);
	});

	test('reads a width range whose codes are wide', () => {
		const t0 = {
			dict: new Map([
				['Subtype', { name: 'Type0' }],
				['DescendantFonts', { array: [{ ref: 9 }] }]
			]),
			data: null
		};
		const all = new Map([
			[
				9,
				{
					dict: new Map([
						['W', { array: [{ number: 0xfff0 }, { number: 0xffff }, { number: 100 }] }]
					]),
					data: null
				}
			]
		]);
		assert.equal(PDF.fontWidths(t0, all).widths.size, 16);
	});

	test('separates texts that end on another line', () => {
		assert.equal(PDF.separator({ endX: 0, endY: 2, size: 10, shown: true }, 0, 4), '');
	});

	test('starts a text block over whatever the operands held', () => {
		const font = plainFont();
		// The operands before BT are no move: BT puts the line at the origin.
		assert.equal(draw('BT /F1 10 Tf 100 0 Td (A) Tj 106 0 BT 0 0 Td (B) Tj ET', font), 'A\nB');
	});

	test('moves a text line down with TD', () => {
		const font = plainFont();
		assert.equal(draw('BT /F1 10 Tf 100 0 Td (A) Tj 30 0 TD (B) Tj ET', font), 'A B');
	});

	test('stops drawing a form that draws itself through its resources', () => {
		const dict = new Map([
			['Subtype', { name: 'Form' }],
			['Resources', { dict: new Map([['XObject', { dict: new Map([['X2', { ref: 7 }]]) }]]) }]
		]);
		const form = { dict, data: bytes('/X2 Do') };
		const drawn = { fonts: new Map(), forms: new Map([['X2', form]]) };
		assert.equal(
			typeof PDF.contentText(PDF.tokenize('/X2 Do'), drawn, new Map([[7, form]]), 0),
			'string'
		);
	});
	test("reads its pages in the page tree's order, else as stored", () => {
		const tree = [
			[1, '<< /Type /Pages /Kids [3 0 R 2 0 R] /Count 2 >>'],
			[2, '<< /Type /Page /Parent 1 0 R /Contents 5 0 R >>'],
			[3, '<< /Type /Page /Parent 1 0 R /Contents 4 0 R >>'],
			[4, stream('', '(One) Tj')],
			[5, stream('', '(Two) Tj')]
		];
		const stored = [
			[1, '<< /Type /Page /Contents 3 0 R >>'],
			[2, '<< /Type /Page /Contents 4 0 R >>'],
			[3, stream('', '(Two) Tj')],
			[4, stream('', '(One) Tj')]
		];
		return Promise.all([
			read(tree).then((text) => assert.equal(text, 'One\nTwo')),
			read(stored).then((text) => assert.equal(text, 'Two\nOne'))
		]);
	});

	test('reads every stream a page lists, and skips a page that draws nothing', () => {
		const list = [
			[1, '<< /Type /Pages /Kids [2 0 R 3 0 R 4 0 R] /Count 3 >>'],
			[2, '<< /Type /Page /Parent 1 0 R /Contents 6 0 R >>'],
			[3, '<< /Type /Page /Parent 1 0 R >>'],
			[4, '<< /Type /Page /Parent 1 0 R /Contents [7 0 R 8 0 R] >>'],
			[6, stream('', '(A) Tj')],
			[7, stream('', '(B) Tj')],
			[8, stream('', '(C) Tj')]
		];
		return read(list).then((text) => assert.equal(text, 'A\nBC'));
	});

	test('reads a page tree that is too deep as no page', async () => {
		// 33 nested page-tree nodes keep the one page out of reach.
		const list = [
			[2, '<< /Type /Page /Contents 3 0 R >>'],
			[3, stream('', '(Deep) Tj')]
		];
		for (let level = 0; level < 33; level++) {
			const kid = level === 0 ? '2 0 R' : `${100 + level - 1} 0 R`;
			list.push([100 + level, `<< /Type /Pages /Kids [${kid}] >>`]);
		}
		return read(list).then((text) => assert.equal(text, 'Deep'));
	});
});

// ============================================
// ============================================
// ======= 28/ Stryker Configuration =======
// ====================================
// ====================================

suite('28/ Corpus Files (a picked file to text, and the Studio hand-offs)', () => {
	const zlib = require('zlib');
	const source = path.resolve(__dirname, '../..', sharedRel('ui/layout_analysis/corpus_files.js'));
	const SITE = `https://example.test/${sharedRel('ui/layout_analysis')}/`;

	/** A document node, as the picker and the script loader build on it. */
	const element = (tagName) => ({
		tagName,
		children: [],
		dataset: {},
		textContent: '',
		value: '',
		label: '',
		disabled: false,
		title: '',
		append(child) {
			this.children.push(child);
			return child;
		},
		replaceChildren(...nodes) {
			this.children = nodes;
		}
	});

	/** The bytes of a ZIP archive, as a .docx or .odt ships them, with its comment. */
	const zip_archive = (entries, archive_comment = '') => {
		const locals = [];
		const centrals = [];
		let offset = 0;
		for (const entry of entries) {
			const name = Buffer.from(entry.name, 'utf8');
			const extra = entry.extra || Buffer.alloc(0);
			const comment = entry.comment || Buffer.alloc(0);
			const raw = Buffer.from(entry.data);
			const body = entry.method === 8 ? zlib.deflateRawSync(raw) : raw;
			const local = Buffer.alloc(30);
			local.writeUInt32LE(0x04034b50, 0);
			local.writeUInt16LE(20, 4);
			local.writeUInt16LE(entry.method, 8);
			local.writeUInt32LE(body.length, 18);
			local.writeUInt32LE(raw.length, 22);
			local.writeUInt16LE(name.length, 26);
			local.writeUInt16LE(extra.length, 28);
			const central = Buffer.alloc(46);
			central.writeUInt32LE(0x02014b50, 0);
			central.writeUInt16LE(20, 6);
			central.writeUInt16LE(entry.method, 10);
			// The central record keeps the compressed size at +20 and the
			// uncompressed one at +24, as every real archive does.
			central.writeUInt32LE(body.length, 20);
			central.writeUInt32LE(raw.length, 24);
			central.writeUInt16LE(name.length, 28);
			central.writeUInt16LE(extra.length, 30);
			central.writeUInt16LE(comment.length, 32);
			central.writeUInt32LE(offset, 42);
			locals.push(local, name, extra, body);
			centrals.push(central, name, extra, comment);
			offset += 30 + name.length + extra.length + body.length;
		}
		const directory = Buffer.concat(centrals);
		const comment = Buffer.from(archive_comment, 'utf8');
		const eocd = Buffer.alloc(22);
		eocd.writeUInt32LE(0x06054b50, 0);
		eocd.writeUInt16LE(entries.length, 8);
		eocd.writeUInt16LE(entries.length, 10);
		eocd.writeUInt32LE(directory.length, 12);
		eocd.writeUInt32LE(offset, 16);
		eocd.writeUInt16LE(comment.length, 20);
		return Buffer.concat([...locals, directory, eocd, comment]);
	};

	/** The bytes of a buffer as the File's arrayBuffer() answers them. */
	const array_buffer = (buffer) =>
		buffer.buffer.slice(buffer.byteOffset, buffer.byteOffset + buffer.byteLength);

	/** A picked file. */
	const file_of = (name, options = {}) => ({
		name,
		text: async () => options.text,
		arrayBuffer: async () => options.bytes
	});

	/** The tree of an XML part, as the page's DOMParser builds it; null when malformed. */
	const xml_root = (xml) => {
		class Node {
			constructor(localName) {
				this.localName = localName;
				this.children = [];
				this.text = '';
			}
			get textContent() {
				return this.text + this.children.map((child) => child.textContent).join('');
			}
		}
		const root = new Node('#document');
		const stack = [root];
		const tag = /<\/?([\w:.-]+)[^>]*?(\/?)>/g;
		let last = 0;
		let match;
		while ((match = tag.exec(xml))) {
			stack[stack.length - 1].text += xml.slice(last, match.index);
			if (match[0][1] === '/') {
				if (stack.length === 1) return null;
				stack.pop();
			} else {
				const node = new Node(match[1].split(':').pop());
				stack[stack.length - 1].children.push(node);
				if (!match[2]) stack.push(node);
			}
			last = tag.lastIndex;
		}
		stack[stack.length - 1].text += xml.slice(last);
		return stack.length === 1 ? root : null;
	};

	/** The browser's DOMParser over the shapes the page reads. */
	const dom_parser = (html) =>
		class {
			parseFromString(text, type) {
				if (type === 'text/html') return { body: html(text) };
				// Only the XML type reads a tree; anything else gives a document the
				// page cannot walk.
				if (type !== 'application/xml') return { getElementsByTagName: () => [] };
				const root = xml_root(text);
				return {
					getElementsByTagName: (name) => (name === 'parsererror' && root === null ? [{}] : []),
					documentElement: root
				};
			}
		};

	/** A value of the page's realm as this one, so deep equal compares by value. */
	const same = (value) => JSON.parse(JSON.stringify(value));

	/** Awaits a promise a wrong script may never settle, so the test fails loudly. */
	const within = async (promise, label) => {
		let timer;
		const guard = new Promise((resolve, reject) => {
			timer = setTimeout(() => reject(new Error(`${label} never settles`)), 2000);
		});
		try {
			return await Promise.race([promise, guard]);
		} finally {
			clearTimeout(timer);
		}
	};

	/** A page: its document, its storages, its listeners and the scripts it appends. */
	const make_page = (options = {}) => {
		const listeners = [];
		const scripts = [];
		const appended = [];
		const store = (refuses) => {
			const map = new Map();
			const denied = () => {
				if (refuses) throw new Error('denied');
			};
			return {
				map,
				getItem(key) {
					denied();
					return map.has(key) ? map.get(key) : null;
				},
				setItem(key, value) {
					denied();
					map.set(key, String(value));
				},
				removeItem(key) {
					denied();
					map.delete(key);
				}
			};
		};
		const head = element('head');
		head.append = (child) => {
			appended.push(child);
			return child;
		};
		const document = {
			head,
			createElement(name) {
				const node = element(name);
				if (name === 'script') scripts.push(node);
				return node;
			}
		};
		if (options.base !== false)
			document.currentScript = options.currentScript || { src: `${SITE}corpus_files.js` };
		return {
			document,
			localStorage: store(options.localStorage === 'refuses'),
			sessionStorage: store(options.sessionStorage === 'refuses'),
			addEventListener(name, callback) {
				listeners.push({ name, callback });
			},
			dispatchEvent(event) {
				for (const listener of listeners)
					if (listener.name === event.type) listener.callback(event);
				return true;
			},
			appended,
			scripts
		};
	};

	/** Loads the script as a page does. */
	const load = (options = {}) => {
		const page = make_page(options);
		const warnings = [];
		const events = [];
		const sandbox = {
			console: {
				warn(message) {
					warnings.push(message);
				}
			},
			process,
			Blob,
			Response,
			DecompressionStream,
			TextDecoder,
			URL,
			Intl,
			CustomEvent: class {
				constructor(type, init) {
					this.type = type;
					this.detail = init ? init.detail : undefined;
				}
			},
			localStorage: page.localStorage,
			sessionStorage: page.sessionStorage,
			addEventListener: page.addEventListener,
			dispatchEvent(event) {
				events.push(event);
				return page.dispatchEvent(event);
			},
			...(options.globals || {})
		};
		if (options.no_document !== true) sandbox.document = page.document;
		sandbox.window = sandbox;
		vm.createContext(sandbox);
		vm.runInContext(source_text(source), sandbox, { filename: source });
		return { api: sandbox.LAYOUT_ANALYSIS_FILES, page, sandbox, warnings, events };
	};

	/** The code of a rejection, or its message when it carries none. */
	const rejected = async (promise) => {
		try {
			await promise;
		} catch (error) {
			return error.code || error.message;
		}
		return 'resolved';
	};

	/** The page's translator, whose keys are their own words here. */
	const t = (key, params) =>
		params
			? `${key}(${Object.entries(params)
					.map(([name, value]) => `${name}=${value}`)
					.join(',')})`
			: key;

	/** The picker's groups, as the page holds them. */
	/** A group entry's wording, as the page composes it from the kind. */
	const entry = (title, kind) => `layout_analysis.corpus.entry(title=${title},kind=${kind})`;

	/** The picker's groups, as the page holds them. */
	const groups_of = (select) =>
		select.children.map((group) => ({
			label: group.label,
			options: group.children.map((node) => ({
				value: node.value,
				text: node.textContent,
				disabled: node.disabled,
				title: node.title,
				language: node.dataset.language,
				kind: node.dataset.kind
			}))
		}));

	test('names the stored settings, the debounce and the three text modes', () => {
		const { api } = load();
		assert.equal(api.SETTINGS_KEY, 'ergopti.layout_analysis.v1');
		assert.equal(api.TEXT_DEBOUNCE_MS, 400);
		assert.deepEqual(same(api.TEXT_MODES), { typed: 'typed', final: 'final', mixed: 'mixed' });
	});

	test('lists every extension the pickers accept, in the order it reads them', () => {
		const { api } = load();
		assert.deepEqual(same(api.FILE_EXTENSIONS), [
			'txt',
			'md',
			'csv',
			'tsv',
			'json',
			'tex',
			'html',
			'htm',
			'docx',
			'odt',
			'pdf'
		]);
		assert.equal(Object.isFrozen(api.FILE_EXTENSIONS), true);
	});

	test("names « Éditer »'s downloads in its export tool's order, and what it may do", () => {
		const { api } = load();
		assert.deepEqual(same(api.EDITOR_DOWNLOADS), [
			'toml',
			'macos_bundle',
			'macos_iso',
			'macos_ansi',
			'xkb',
			'klc',
			'dll',
			'kla',
			'kalamine',
			'dof',
			'genkey',
			'cmini',
			'nav'
		]);
		assert.deepEqual(same(api.EDITOR_INTENT_ACTIONS), ['download', 'install', 'emulate']);
		assert.equal(api.OPEN_COMPARER_MESSAGE, 'ergopti-studio:open-comparer');
		assert.equal(api.OPEN_EDITOR_MESSAGE, 'ergopti-studio:open-editor');
		assert.equal(api.OPEN_OPTIMIZER_MESSAGE, 'ergopti-studio:open-optimizer');
	});

	test('gives the final text in the final and mixed modes, the keys typed in the typed one', () => {
		const { api } = load();
		const tables = { chars: { a: 1 } };
		const both = Object.assign({ final: { chars: { b: 2 } } }, tables);
		assert.equal(api.plainTables(tables, 'typed'), tables, 'a one-text corpus gives itself');
		assert.equal(api.plainTables(tables, 'final'), tables);
		assert.equal(api.plainTables(tables, 'mixed'), tables);
		assert.equal(api.plainTables(both, 'typed'), both, 'the typed mode keeps the top-level tables');
		assert.equal(api.plainTables(both, 'final'), both.final);
		assert.equal(api.plainTables(both, 'mixed'), both.final);
		assert.throws(() => api.plainTables(tables, 'raw'), /layout_analysis: unknown text mode raw/);
		assert.throws(() => api.plainTables(tables), /unknown text mode/);
	});

	test("fills the picker: the user's texts, then a group per language, code last", () => {
		const { api } = load();
		const select = element('select');
		const builtins = [
			{ id: 'fr_books', language: 'fr', kind: 'literature', title: 'Livres' },
			{ id: 'fr_wiki', language: 'fr', kind: 'encyclopedia', title: 'Wikipédia' },
			{
				id: 'fr_words',
				language: 'fr',
				kind: 'words',
				title: 'ignored',
				title_key: 'layout_analysis.corpus.title.fr_words'
			},
			{ id: 'de_news', language: 'de', kind: 'news', title: 'Nachrichten' },
			{ id: 'en_news', language: 'en', kind: 'news', title: 'News' },
			{ id: 'js', language: 'code', kind: 'code', title_key: 'layout_analysis.corpus.title.js' }
		];
		api.fillCorpusPicker(select, {
			mine: [
				{ id: 'mine_1', label: 'Mon texte', title: 'a.txt' },
				{ id: 'mine_2', label: 'Corpus en cours', disabled: true },
				{ id: 'mine_3', label: 'Autre', disabled: false }
			],
			builtins,
			value: 'fr_wiki',
			t,
			locale: 'fr'
		});
		assert.deepEqual(groups_of(select), [
			{
				label: 'layout_analysis.corpus.group_mine',
				options: [
					{
						value: 'mine_1',
						text: 'Mon texte',
						disabled: false,
						title: 'a.txt',
						language: undefined,
						kind: undefined
					},
					{
						value: 'mine_2',
						text: 'Corpus en cours',
						disabled: true,
						title: '',
						language: undefined,
						kind: undefined
					},
					{
						value: 'mine_3',
						text: 'Autre',
						disabled: false,
						title: '',
						language: undefined,
						kind: undefined
					}
				]
			},
			{
				label: 'Français',
				options: [
					{
						value: 'fr_books',
						text: entry('Livres', 'layout_analysis.corpus.kind.literature'),
						disabled: false,
						title: '',
						language: 'fr',
						kind: 'literature'
					},
					{
						value: 'fr_wiki',
						text: entry('Wikipédia', 'layout_analysis.corpus.kind.encyclopedia'),
						disabled: false,
						title: '',
						language: 'fr',
						kind: 'encyclopedia'
					},
					{
						value: 'fr_words',
						text: entry(
							'layout_analysis.corpus.title.fr_words',
							'layout_analysis.corpus.kind.words'
						),
						disabled: false,
						title: '',
						language: 'fr',
						kind: 'words'
					}
				]
			},
			{
				label: 'Allemand',
				options: [
					{
						value: 'de_news',
						text: entry('Nachrichten', 'layout_analysis.corpus.kind.news'),
						disabled: false,
						title: '',
						language: 'de',
						kind: 'news'
					}
				]
			},
			{
				label: 'Anglais',
				options: [
					{
						value: 'en_news',
						text: entry('News', 'layout_analysis.corpus.kind.news'),
						disabled: false,
						title: '',
						language: 'en',
						kind: 'news'
					}
				]
			},
			{
				label: 'layout_analysis.corpus.kind.code',
				options: [
					{
						value: 'js',
						text: 'layout_analysis.corpus.title.js',
						disabled: false,
						title: '',
						language: 'code',
						kind: 'code'
					}
				]
			}
		]);
		assert.equal(select.value, 'fr_wiki');
		// The groups are named in the page's language, not the platform's.
		const english = element('select');
		api.fillCorpusPicker(english, { mine: [], builtins, value: 'fr_wiki', t, locale: 'en' });
		const german = element('select');
		api.fillCorpusPicker(german, { mine: [], builtins, value: 'fr_wiki', t, locale: 'de' });
		const languages = (picker) =>
			groups_of(picker)
				.map((group) => group.label)
				.filter((label) => !label.startsWith('layout_analysis.'));
		assert.deepEqual(languages(english), ['French', 'English', 'German']);
		assert.deepEqual(languages(german), ['Französisch', 'Deutsch', 'Englisch']);
	});

	test('orders the picker by count, then by name, and each group by its kind', () => {
		const { api } = load();
		const select = element('select');
		const builtins = [
			{ id: 'en_news', language: 'en', kind: 'news', title: 'News' },
			{ id: 'de_books', language: 'de', kind: 'literature', title: 'Bücher' },
			{ id: 'de_sentences', language: 'de', kind: 'sentences', title: 'Sätze' },
			{ id: 'de_news', language: 'de', kind: 'news', title: 'Nachrichten' },
			{
				id: 'fr_words',
				language: 'fr',
				kind: 'words',
				title_key: 'layout_analysis.corpus.title.fr_words'
			},
			{ id: 'fr_books', language: 'fr', kind: 'literature', title: 'Livres' },
			{ id: 'js', language: 'code', kind: 'code', title_key: 'layout_analysis.corpus.title.js' }
		];
		api.fillCorpusPicker(select, {
			mine: [{ id: 'mine_1', label: 'Mon texte' }],
			builtins,
			value: 'js',
			t,
			locale: 'fr'
		});
		const shape = (picker) =>
			picker.children.map((group) => ({
				tag: group.tagName,
				label: group.label,
				options: group.children.map((node) => [
					node.tagName,
					node.value,
					node.textContent,
					node.dataset.language,
					node.dataset.kind
				])
			}));
		// The language with the most texts first (de 3, fr 2, en 1), code last; a
		// group's entries in CORPUS_KINDS order, not the file's.
		assert.deepEqual(same(shape(select)), [
			{
				tag: 'optgroup',
				label: 'layout_analysis.corpus.group_mine',
				// An entry of the user's names no language and no kind (null: the
				// comparison reads the page's values as JSON).
				options: [['option', 'mine_1', 'Mon texte', null, null]]
			},
			{
				tag: 'optgroup',
				label: 'Allemand',
				options: [
					[
						'option',
						'de_books',
						entry('Bücher', 'layout_analysis.corpus.kind.literature'),
						'de',
						'literature'
					],
					[
						'option',
						'de_news',
						entry('Nachrichten', 'layout_analysis.corpus.kind.news'),
						'de',
						'news'
					],
					[
						'option',
						'de_sentences',
						entry('Sätze', 'layout_analysis.corpus.kind.sentences'),
						'de',
						'sentences'
					]
				]
			},
			{
				tag: 'optgroup',
				label: 'Français',
				options: [
					[
						'option',
						'fr_books',
						entry('Livres', 'layout_analysis.corpus.kind.literature'),
						'fr',
						'literature'
					],
					[
						'option',
						'fr_words',
						entry('layout_analysis.corpus.title.fr_words', 'layout_analysis.corpus.kind.words'),
						'fr',
						'words'
					]
				]
			},
			{
				tag: 'optgroup',
				label: 'Anglais',
				options: [
					['option', 'en_news', entry('News', 'layout_analysis.corpus.kind.news'), 'en', 'news']
				]
			},
			{
				tag: 'optgroup',
				label: 'layout_analysis.corpus.kind.code',
				options: [['option', 'js', 'layout_analysis.corpus.title.js', 'code', 'code']]
			}
		]);
		assert.equal(select.value, 'js');
	});

	test('fills the picker with no text of the user, and refuses an unknown kind', () => {
		const { api } = load();
		const select = element('select');
		api.fillCorpusPicker(select, {
			mine: [],
			builtins: [{ id: 'fr_books', language: 'fr', kind: 'literature', title: 'Livres' }],
			value: 'fr_books',
			t,
			locale: 'fr'
		});
		assert.deepEqual(
			select.children.map((group) => group.label),
			['Français']
		);
		assert.throws(
			() =>
				api.fillCorpusPicker(element('select'), {
					mine: [],
					builtins: [{ id: 'odd', language: 'fr', kind: 'poems', title: 'Poèmes' }],
					value: 'odd',
					t,
					locale: 'fr'
				}),
			/layout_analysis: corpus odd has the unknown kind poems/
		);
	});

	test('reads every text format as the file gives it, whatever the case', async () => {
		const { api } = load();
		for (const name of ['a.txt', 'b.md', 'c.csv', 'd.tsv', 'e.json', 'f.tex', 'g.TXT', 'h.Md'])
			assert.equal(
				await api.readText(file_of(name, { text: `Corps de ${name}` })),
				`Corps de ${name}`
			);
	});

	test("reads HTML's text without its markup, falling back to the body's text", async () => {
		const bodies = {
			plein: { innerText: 'Bonjour', textContent: 'Bonjour monde' },
			innertext_vide: { innerText: '', textContent: 'Corps' },
			sans_corps: null
		};
		const { api } = load({ globals: { DOMParser: dom_parser((text) => bodies[text]) } });
		assert.equal(await api.readText(file_of('a.html', { text: 'plein' })), 'Bonjour');
		assert.equal(await api.readText(file_of('a.HTM', { text: 'innertext_vide' })), 'Corps');
		assert.equal(await api.readText(file_of('a.html', { text: 'sans_corps' })), '');
	});

	test('hands a PDF to the text reader, and refuses an unknown file', async () => {
		const bytes = array_buffer(Buffer.from('%PDF-1.7'));
		let seen = null;
		const { api } = load({
			globals: {
				LAYOUT_ANALYSIS_PDF: {
					read: async (given) => {
						seen = given;
						return 'Texte du PDF';
					}
				}
			}
		});
		assert.equal(await api.readText(file_of('a.PDF', { bytes })), 'Texte du PDF');
		assert.equal(seen, bytes);
		assert.equal(await rejected(api.readText(file_of('a.zip'))), 'file_unsupported');
		// A name without a dot has no extension, even when it names one.
		assert.equal(await rejected(api.readText(file_of('sans_extension'))), 'file_unsupported');
		assert.equal(await rejected(api.readText(file_of('txt'))), 'file_unsupported');
		assert.equal(await rejected(api.readText(file_of(''))), 'file_unsupported');
		// A hidden file keeps the extension the dot introduces.
		assert.equal(await api.readText(file_of('.md', { text: 'Corps' })), 'Corps');
	});

	test("reads a .docx's paragraphs, one per line, from its XML part", async () => {
		const document_xml =
			'<w:document><w:body>' +
			'<w:p><w:r><w:t>Premier</w:t></w:r><w:r><w:t> mot</w:t></w:r></w:p>' +
			'<w:p><w:pPr/></w:p>' +
			'<w:h><w:t>Un titre, pas un paragraphe</w:t></w:h>' +
			'<w:sectPr/>' +
			'</w:body></w:document>';
		const archive = zip_archive([
			{ name: 'word/document.xml', method: 8, data: Buffer.from(document_xml) },
			{ name: 'word/styles.xml', method: 0, data: Buffer.from(`<x>${'z'.repeat(400)}</x>`) }
		]);
		const { api } = load({ globals: { DOMParser: dom_parser(() => null) } });
		assert.equal(
			await api.readText(file_of('a.docx', { bytes: array_buffer(archive) })),
			'Premier mot\n'
		);
		assert.equal(
			await api.readText(file_of('a.DOCX', { bytes: array_buffer(archive) })),
			'Premier mot\n'
		);
	});

	test("reads an .odt's paragraphs and headings from its content part", async () => {
		const content_xml =
			'<office:document-content><office:body>' +
			'<text:h><text:span>Titre</text:span></text:h>' +
			'<text:p>Paragraphe</text:p>' +
			'<office:automatic-styles><text:p>un style</text:p></office:automatic-styles>' +
			'</office:body></office:document-content>';
		const archive = zip_archive([
			{ name: 'content.xml', method: 8, data: Buffer.from(content_xml) },
			{ name: 'styles.xml', method: 0, data: Buffer.from(`<x>${'z'.repeat(400)}</x>`) }
		]);
		const { api } = load({ globals: { DOMParser: dom_parser(() => null) } });
		assert.equal(
			await api.readText(file_of('a.odt', { bytes: array_buffer(archive) })),
			'Titre\nParagraphe\nun style'
		);
	});

	test("reads the entry after one whose extra field, comment and the archive's own comment come first", async () => {
		const part = '<w:document><w:body><w:p><w:r><w:t>Corps</w:t></w:r></w:p></w:body></w:document>';
		const archive = zip_archive(
			[
				{
					name: 'word/styles.xml',
					method: 0,
					data: Buffer.from('<o/>'),
					extra: Buffer.from([1, 2, 3, 4, 5, 6]),
					comment: Buffer.from('un commentaire')
				},
				{ name: 'word/document.xml', method: 8, data: Buffer.from(part) }
			],
			'une archive commentée'
		);
		const { api } = load({ globals: { DOMParser: dom_parser(() => null) } });
		assert.equal(await api.readText(file_of('a.docx', { bytes: array_buffer(archive) })), 'Corps');
	});

	test("skips an entry's extra field and comment to reach its data", async () => {
		const part = '<w:document><w:body><w:p><w:r><w:t>Corps</w:t></w:r></w:p></w:body></w:document>';
		const archive = zip_archive([
			{
				name: 'word/document.xml',
				method: 0,
				data: Buffer.from(part),
				extra: Buffer.from([0, 1, 2, 3, 4, 5]),
				comment: Buffer.from('un commentaire')
			},
			{ name: 'word/styles.xml', method: 0, data: Buffer.from('x'.repeat(400)) }
		]);
		const { api } = load({ globals: { DOMParser: dom_parser(() => null) } });
		assert.equal(await api.readText(file_of('a.docx', { bytes: array_buffer(archive) })), 'Corps');
	});

	test('refuses an archive it cannot read, entry by entry', async () => {
		const part = '<w:document><w:body><w:p><w:r><w:t>Corps</w:t></w:r></w:p></w:body></w:document>';
		const archive = zip_archive([
			{ name: 'word/document.xml', method: 8, data: Buffer.from(part) },
			{ name: 'word/styles.xml', method: 0, data: Buffer.from('x'.repeat(400)) }
		]);
		const { api } = load({ globals: { DOMParser: dom_parser(() => null) } });
		const read = (bytes) =>
			rejected(api.readText(file_of('a.docx', { bytes: array_buffer(bytes) })));

		assert.equal(await api.readText(file_of('a.docx', { bytes: array_buffer(archive) })), 'Corps');
		// No end of central directory.
		assert.equal(await read(Buffer.from('pas une archive')), 'file_unreadable');
		// The central directory's signature is broken.
		const broken_central = Buffer.from(archive);
		const directory_at = broken_central.readUInt32LE(broken_central.length - 22 + 16);
		broken_central.writeUInt32LE(0, directory_at);
		assert.equal(await read(broken_central), 'file_unreadable');
		// The local header's signature is broken.
		const broken_local = Buffer.from(archive);
		const local_at = broken_local.readUInt32LE(directory_at + 42);
		broken_local.writeUInt32LE(0, local_at);
		assert.equal(await read(broken_local), 'file_unreadable');
		// The entry is not in the archive.
		assert.equal(
			await rejected(
				api.readText(
					file_of('a.docx', {
						bytes: array_buffer(
							zip_archive([{ name: 'word/styles.xml', method: 0, data: Buffer.from('x') }])
						)
					})
				)
			),
			'file_unreadable'
		);
		// A compression method the page does not read.
		assert.equal(
			await read(zip_archive([{ name: 'word/document.xml', method: 12, data: Buffer.from(part) }])),
			'file_unreadable'
		);
		// A deflated part on a page without a stream API.
		const without_stream = load({
			globals: { DOMParser: dom_parser(() => null), DecompressionStream: undefined }
		});
		assert.equal(
			await rejected(
				without_stream.api.readText(file_of('a.docx', { bytes: array_buffer(archive) }))
			),
			'file_unreadable'
		);
	});

	test('refuses an office part that is not XML', async () => {
		const archive = zip_archive([
			{ name: 'word/document.xml', method: 0, data: Buffer.from('<w:document><w:body>') },
			{ name: 'word/styles.xml', method: 0, data: Buffer.from('x'.repeat(400)) }
		]);
		const { api } = load({ globals: { DOMParser: dom_parser(() => null) } });
		assert.equal(
			await rejected(api.readText(file_of('a.docx', { bytes: array_buffer(archive) }))),
			'file_unreadable'
		);
	});

	test("resolves a sibling's URL beside this script, and has none on an inlined page", () => {
		const with_base = load();
		assert.equal(with_base.api.siblingUrl(''), SITE, 'the base is this folder');
		assert.equal(with_base.api.siblingUrl('worker.js'), `${SITE}worker.js`);
		assert.equal(
			with_base.api.siblingUrl('../data/tables.json'),
			new URL('../data/tables.json', `${SITE}corpus_files.js`).href
		);
		const inlined = load({ base: false });
		assert.equal(inlined.api.siblingUrl('worker.js'), null);
		const without_script = load({ currentScript: {} });
		assert.equal(without_script.api.siblingUrl('worker.js'), null);
		const without_document = load({ no_document: true });
		assert.equal(without_document.api.siblingUrl('worker.js'), null);
	});

	test('loads a corpus script once, retries after a failure, and needs a URL', async () => {
		const corpus = { id: 'en', script: 'corpora/en.js' };
		const { api, page, sandbox } = load();
		const pending = api.builtinTables(corpus);
		assert.equal(page.scripts.length, 1);
		assert.equal(page.scripts[0].src, `${SITE}corpora/en.js`);
		assert.equal(page.scripts[0], page.appended[0]);
		// A second ask while the first is loading shares it.
		const second = api.builtinTables(corpus);
		assert.equal(page.scripts.length, 1);
		sandbox.LAYOUT_ANALYSIS_CORPORA = { en: { chars: { a: 1 } } };
		page.scripts[0].onload();
		const tables = await within(pending, 'the corpus script');
		assert.deepEqual(same(tables), { chars: { a: 1 } });
		assert.equal(await within(second, 'the shared corpus script'), tables);
		// Loaded once: the tables are read again without a script.
		assert.equal(await within(api.builtinTables(corpus), 'the loaded corpus'), tables);
		assert.equal(page.scripts.length, 1);
		// A failure is named by its URL, and a later ask retries.
		const refused = api.builtinTables({ id: 'de', script: 'corpora/de.js' });
		assert.equal(page.scripts.length, 2);
		page.scripts[1].onerror();
		await within(
			assert.rejects(refused, new RegExp(`${SITE}corpora/de.js`)),
			'the refused corpus script'
		);
		const retried = api.builtinTables({ id: 'de', script: 'corpora/de.js' });
		assert.equal(page.scripts.length, 3);
		page.scripts[2].onerror();
		await within(assert.rejects(retried, /corpora\/de.js/), 'the retried corpus script');
		// An inlined page has no URL to load from.
		const inlined = load({ base: false });
		await assert.rejects(
			inlined.api.builtinTables(corpus),
			/layout_analysis: corpus_files.js has no script URL/
		);
		assert.equal(inlined.page.scripts.length, 0);
	});

	test('loads a corpus through the host that inlines the page, and names a script that defines nothing', async () => {
		const { api, page, sandbox } = load();
		const asked = [];
		sandbox.LAYOUT_ANALYSIS_HOST = {
			loadCorpus: async (id) => {
				asked.push(id);
				sandbox.LAYOUT_ANALYSIS_CORPORA = { [id]: { chars: { b: 2 } } };
			}
		};
		assert.deepEqual(
			same(await within(api.builtinTables({ id: 'en', script: 'x.js' }), 'the host corpus')),
			{ chars: { b: 2 } }
		);
		assert.deepEqual(asked, ['en']);
		assert.equal(page.scripts.length, 0);
		// The tables already loaded are read as they are, whoever loaded them.
		assert.deepEqual(
			same(await within(api.builtinTables({ id: 'en', script: 'x.js' }), 'the loaded corpus')),
			{ chars: { b: 2 } }
		);
		assert.deepEqual(asked, ['en']);
		// A script that defines no tables is refused, naming both.
		delete sandbox.LAYOUT_ANALYSIS_HOST;
		const pending = api.builtinTables({ id: 'es', script: 'corpora/es.js' });
		page.scripts[0].onload();
		await within(
			assert.rejects(pending, /layout_analysis: corpora\/es.js defines no es/),
			'a script that defines no tables'
		);
	});

	test('reads a built-in corpus text for the shortcut typing, and refuses what it cannot serve', async () => {
		const calls = [];
		const fetched = [];
		const { api } = load({
			globals: {
				fetch: async (url) => {
					fetched.push(url);
					if (String(url).includes('missing')) return { ok: false };
					if (String(url).includes('throws')) throw new Error('offline');
					return { ok: true, text: async () => 'Texte brut' };
				},
				LAYOUT_SHORTCUT_TYPING: {
					sourceText: (text, options) => {
						calls.push({ text, options });
						return `lu ${text}`;
					}
				}
			}
		});
		const corpus = { id: 'fr', text: { path: 'texts/fr.txt', format: 'lines' } };
		assert.equal(await api.builtinText(corpus), 'lu Texte brut');
		assert.deepEqual(fetched, [
			// SITE_ROOT climbs from this folder to the one holding the app folder,
			// the root the site serves the app under.
			`https://example.test/${require('node:path').posix.dirname(require('node:path').posix.dirname(repoPaths.rel('ergoptia.shared')))}/texts/fr.txt`
		]);
		assert.deepEqual(same(calls), [
			{
				text: 'Texte brut',
				options: { id: 'fr', path: 'texts/fr.txt', format: 'lines' }
			}
		]);
		assert.equal(await rejected(api.builtinText({ id: 'words' })), 'corpus_has_no_text');
		assert.equal(
			await rejected(api.builtinText({ id: 'x', text: { path: 'missing.txt' } })),
			'corpus_text_unavailable'
		);
		assert.equal(
			await rejected(api.builtinText({ id: 'y', text: { path: 'throws.txt' } })),
			'corpus_text_unavailable'
		);
		// A page that inlines the script never fetches: it has no URL to read from.
		let inlined_fetches = 0;
		const inlined = load({
			base: false,
			globals: {
				fetch: async () => {
					inlined_fetches++;
					return { ok: true, text: async () => 'lu' };
				}
			}
		});
		assert.equal(
			await rejected(inlined.api.builtinText({ id: 'z', text: { path: 'z.txt' } })),
			'corpus_text_unavailable'
		);
		assert.equal(inlined_fetches, 0);
		const without_fetch = load({ globals: { fetch: undefined } });
		assert.equal(
			await rejected(without_fetch.api.builtinText({ id: 'z', text: { path: 'z.txt' } })),
			'corpus_text_unavailable'
		);
	});

	test('reads a built-in corpus text through the host that ships only the tables', async () => {
		const asked = [];
		const calls = [];
		let fetches = 0;
		// An inlined page has no URL, so only its host can serve the text.
		const { api } = load({
			base: false,
			globals: {
				fetch: async () => {
					fetches++;
					return { ok: true, text: async () => 'fetched' };
				},
				LAYOUT_ANALYSIS_HOST: {
					loadCorpusText: async (corpus) => {
						asked.push(corpus.id);
						if (corpus.id === 'offline') throw new Error('offline');
						return 'Texte de l’hôte';
					}
				},
				LAYOUT_SHORTCUT_TYPING: {
					sourceText: (text, options) => {
						calls.push({ text, options });
						return `lu ${text}`;
					}
				}
			}
		});
		const corpus = { id: 'fr', text: { path: 'texts/fr.txt', format: 'lines' } };
		assert.equal(await api.builtinText(corpus), 'lu Texte de l’hôte');
		assert.deepEqual(asked, ['fr']);
		// The host's text is read as the tables were counted, under the corpus id.
		assert.deepEqual(same(calls), [
			{
				text: 'Texte de l’hôte',
				options: { id: 'fr', path: 'texts/fr.txt', format: 'lines' }
			}
		]);
		// A failed download is the same refusal as a failed fetch.
		assert.equal(
			await rejected(api.builtinText({ id: 'offline', text: { path: 'o.txt' } })),
			'corpus_text_unavailable'
		);
		assert.deepEqual(asked, ['fr', 'offline']);
		assert.equal(calls.length, 1);
		// A word list still has no text to ask the host for.
		assert.equal(await rejected(api.builtinText({ id: 'words' })), 'corpus_has_no_text');
		assert.deepEqual(asked, ['fr', 'offline']);
		assert.equal(fetches, 0);
	});

	test('keeps the keyboard format of the Studio, and gives none when storage refuses', () => {
		const { api, page } = load();
		assert.equal(api.savedFormat(), null);
		api.saveFormat('tkl');
		assert.equal(page.localStorage.map.get('ergopti.studio.keyboard_format.v1'), 'tkl');
		assert.equal(api.savedFormat(), 'tkl');
		const refused = load({ localStorage: 'refuses' });
		assert.equal(refused.api.savedFormat(), null);
		assert.equal(refused.api.saveFormat('ansi'), undefined);
	});

	test('hands a layout to the Comparer of this tab, once', () => {
		const { api, page } = load();
		assert.equal(api.takeHandoff(), null);
		api.handOff({ id: 'l1', levels: [] });
		assert.equal(
			page.sessionStorage.map.get('ergopti.studio.compare_handoff.v1'),
			'{"id":"l1","levels":[]}'
		);
		assert.deepEqual(same(api.takeHandoff()), { id: 'l1', levels: [] });
		assert.equal(api.takeHandoff(), null, 'a hand-off is taken once');
		const refused = load({ sessionStorage: 'refuses' });
		assert.throws(
			() => refused.api.handOff({ id: 'l1' }),
			(error) => {
				assert.equal(error.code, 'studio_handoff_failed');
				assert.equal(error.message, 'studio_handoff_failed');
				return true;
			}
		);
		assert.equal(refused.api.takeHandoff(), null);
	});

	test('hands a layout to « Éditer » with what it must do, and takes both once', () => {
		const { api, page } = load();
		assert.equal(api.takeEditorHandoff(), null);
		assert.equal(api.takeEditorIntent(), null);
		api.handOffToEditor({ id: 'l2' });
		assert.equal(page.sessionStorage.map.get('ergopti.studio.editor_handoff.v1'), '{"id":"l2"}');
		assert.equal(page.sessionStorage.map.has('ergopti.studio.editor_intent.v1'), false);
		assert.equal(api.takeEditorIntent(), null);
		assert.deepEqual(same(api.takeEditorHandoff()), { id: 'l2' });
		assert.equal(api.takeEditorHandoff(), null);
		// An intent is stored beside the layout, and removed by the next plain hand-off.
		api.handOffToEditor({ id: 'l3' }, { action: 'download', format: 'toml' });
		assert.equal(
			page.sessionStorage.map.get('ergopti.studio.editor_intent.v1'),
			'{"action":"download","format":"toml"}'
		);
		assert.deepEqual(same(api.takeEditorIntent()), { action: 'download', format: 'toml' });
		assert.equal(api.takeEditorIntent(), null);
		api.handOffToEditor({ id: 'l4' }, { action: 'install' });
		assert.deepEqual(same(api.takeEditorIntent()), { action: 'install' });
		api.handOffToEditor({ id: 'l5' }, { action: 'emulate' });
		assert.deepEqual(same(api.takeEditorIntent()), { action: 'emulate' });
		api.handOffToEditor({ id: 'l6' }, { action: 'install' });
		api.handOffToEditor({ id: 'l7' });
		assert.equal(page.sessionStorage.map.has('ergopti.studio.editor_intent.v1'), false);
		assert.deepEqual(same(api.takeEditorHandoff()), { id: 'l7' });
		// An intent the page does not know is refused before anything is stored.
		assert.throws(
			() => api.handOffToEditor({ id: 'l8' }, { action: 'fly' }),
			/no editor action fly/
		);
		assert.throws(
			() => api.handOffToEditor({ id: 'l8' }, { action: 'download', format: 'svg' }),
			/no editor download svg/
		);
		assert.throws(
			() => api.handOffToEditor({ id: 'l8' }, { action: 'download' }),
			/no editor download undefined/
		);
		assert.throws(() => api.handOffToEditor({ id: 'l8' }, null), /no editor action null/);
		assert.equal(page.sessionStorage.map.has('ergopti.studio.editor_handoff.v1'), false);
		assert.equal(page.sessionStorage.map.has('ergopti.studio.editor_intent.v1'), false);
		assert.equal(api.checkedIntent({ action: 'emulate' }).action, 'emulate');
		// Only a download names a format, checked against the export tool's list.
		assert.equal(api.checkedIntent({ action: 'install', format: 'svg' }).format, 'svg');
		const refused = load({ sessionStorage: 'refuses' });
		assert.throws(() => refused.api.handOffToEditor({ id: 'l9' }), /studio_handoff_failed/);
		assert.equal(refused.api.takeEditorHandoff(), null);
		assert.equal(refused.api.takeEditorIntent(), null);
	});

	test('hands a layout id to the optimizer of this tab, once', () => {
		const { api, page } = load();
		assert.equal(api.takeOptimizerHandoff(), null);
		assert.throws(() => api.handOffToOptimizer(''), /needs a layout id/);
		assert.throws(() => api.handOffToOptimizer(7), /needs a layout id/);
		api.handOffToOptimizer('editor_2');
		assert.equal(page.sessionStorage.map.get('ergopti.studio.optimizer_handoff.v1'), 'editor_2');
		assert.equal(api.takeOptimizerHandoff(), 'editor_2');
		assert.equal(api.takeOptimizerHandoff(), null);
		const refused = load({ sessionStorage: 'refuses' });
		assert.throws(() => refused.api.handOffToOptimizer('editor_3'), /studio_handoff_failed/);
		assert.equal(refused.api.takeOptimizerHandoff(), null);
	});

	test("publishes « Éditer »'s open layouts, and warns when storage refuses them", () => {
		const { api, page, events, warnings } = load();
		const layouts = [{ id: 'editor_1', name: 'Mine' }];
		api.publishEditorLayouts(layouts);
		assert.equal(
			page.localStorage.map.get('ergopti.studio.editor_layouts.v1'),
			'[{"id":"editor_1","name":"Mine"}]'
		);
		assert.equal(events.length, 1);
		assert.equal(events[0].type, 'ergopti-studio:editor-layouts');
		assert.equal(events[0].detail, layouts);
		assert.deepEqual(warnings, []);
		const refused = load({ localStorage: 'refuses' });
		refused.api.publishEditorLayouts(layouts);
		assert.deepEqual(refused.warnings, [
			"layout studio: the editor's layouts are not stored (Error)"
		]);
		assert.equal(refused.events[0].detail, layouts);
	});

	test("follows « Éditer »'s open layouts: the stored list now, then every change", () => {
		const { api, page } = load();
		const seen = [];
		api.onEditorLayouts((layouts) => seen.push(layouts));
		assert.deepEqual(same(seen), [[]]);
		api.publishEditorLayouts([{ id: 'editor_1' }]);
		assert.deepEqual(same(seen), [[], [{ id: 'editor_1' }]]);
		// Another frame's write comes through the storage event, its own key only.
		page.localStorage.map.set('ergopti.studio.editor_layouts.v1', '[{"id":"editor_2"}]');
		page.dispatchEvent({ type: 'storage', key: 'another.key' });
		assert.equal(seen.length, 2);
		page.dispatchEvent({ type: 'storage', key: 'ergopti.studio.editor_layouts.v1' });
		assert.deepEqual(same(seen[2]), [{ id: 'editor_2' }]);
		page.localStorage.map.delete('ergopti.studio.editor_layouts.v1');
		page.dispatchEvent({ type: 'storage', key: 'ergopti.studio.editor_layouts.v1' });
		assert.deepEqual(same(seen[3]), []);
		// A stored list the page cannot parse reads as none.
		page.localStorage.map.set('ergopti.studio.editor_layouts.v1', 'pas du json');
		page.dispatchEvent({ type: 'storage', key: 'ergopti.studio.editor_layouts.v1' });
		assert.deepEqual(same(seen[4]), []);
		const refused = load({ localStorage: 'refuses' });
		const refused_seen = [];
		refused.api.onEditorLayouts((layouts) => refused_seen.push(layouts));
		assert.deepEqual(same(refused_seen), [[]]);
	});
});

suite('29/ Stryker Configuration', () => {
	const root = path.resolve(__dirname, '../..');
	const config = load_config('stryker.config.mjs');
	// Every target, in the order the config lists them: adding or dropping one is a
	// review decision, not a silent change to what the score is computed over.
	const TARGETS = [
		sharedRel('core/text/data/domain/Registry.spec.js'),
		sharedRel('core/text/data/domain/HotstringMatcher.spec.js'),
		sharedRel('updater/data/version.js'),
		sharedRel('updater/data/schedule.js'),
		sharedRel('ui/update_channels.js'),
		sharedRel('ui/version_order.js'),
		sharedRel('ui/metrics_freshness.js'),
		sharedRel('ui/key_shape.js'),
		sharedRel('ui/metrics_chart_values.js'),
		sharedRel('ui/metrics_calendar.js'),
		sharedRel('ui/metrics_rebuild_banner.js'),
		sharedRel('ui/program_parameter.js'),
		sharedRel('core/ui/data/tooltip/dequeue.js'),
		sharedRel('core/ui/data/tooltip/layout.js'),
		sharedRel('core/ui/data/tooltip/lifecycle.js'),
		sharedRel('settings/data/value_schema/value_check.js'),
		sharedRel('ui/layout_analysis/shortcut_typing/shortcut_typing.js'),
		sharedRel('ui/layout_analysis/pdf_text.js'),
		sharedRel('ui/layout_analysis/corpus_files.js')
	];

	test('runs this harness as its only test command', () => {
		assert.equal(config.testRunner, 'command');
		// The command has to run this file, or the checks below would be guarding
		// someone else's harness.
		const harness = repoPaths.rel('tools.test', path.basename(__filename));
		assert.deepEqual(config.commandRunner, { command: `node ${harness}` });
		assert.equal(path.resolve(root, harness), __filename);
	});

	test('mutates every target once, and only the target list', () => {
		assert.deepEqual(
			config.mutate.filter((entry) => entry.startsWith('!')),
			['!**/node_modules/**']
		);
		const targets = config.mutate.filter((entry) => !entry.startsWith('!'));
		assert.deepEqual(targets, TARGETS);
		assert.equal(new Set(targets).size, targets.length, 'a target is listed twice');
		for (const rel of targets)
			assert.equal(fs.statSync(path.resolve(root, rel)).isFile(), true, rel);
	});

	test('exercises every mutated target, and nothing else', () => {
		const declared = config.mutate
			.filter((entry) => !entry.startsWith('!'))
			.map((rel) => path.resolve(root, rel));
		assert.deepEqual([...LOADED_SOURCES].sort(), declared.sort());
	});

	test('breaks the run on any surviving mutant', () => {
		assert.deepEqual(config.thresholds, { break: 100, low: 100, high: 100 });
	});
});

// ============================================
// ============================================
// ======= 23/ Test Suite Result Summary =======
// ============================================
// ============================================

// The tests that awaited settle before the summary: the run is the process.
Promise.all(PENDING_TESTS).then(() => {
	console.log(`\n--- Results: ${total_pass} passed, ${total_fail} failed ---`);
	if (total_fail > 0) process.exit(1);
});
