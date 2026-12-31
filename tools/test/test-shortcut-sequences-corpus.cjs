// tools/test/test-shortcut-sequences-corpus.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequences Corpus And Single Source
 * DESCRIPTION:
 * Replays the shared double-tap and chord-sequence corpus
 * (common/tests/corpus/shortcuts/sequence_vectors.json) and the multi-tap
 * corpus through the page twins (the shortcut_sequences page scripts), the
 * third engine beside the Lua one and the AutoHotkey port, and holds the
 * values that live in two places together (ADR 013).
 *
 * FEATURES & RATIONALE:
 * 1. Every grammar, conflict and behaviour vector decides the same in the
 *    page as on the drivers, so the editor never accepts a binding a driver
 *    refuses.
 * 2. The defaults of the shortcuts.sequence_settings timings equal the timing
 *    registry's [shortcut_sequences] entries, and the page's role order equals
 *    slot_roles.json.
 * 3. The generated grammar twins match their source (the codegen output).
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const repoPaths = require('#paths');

const { shared } = require('../lib/paths.cjs');

const json = (...parts) => JSON.parse(fs.readFileSync(shared(...parts), 'utf8'));
const vm = require('vm');

/** Loads the page scripts in a sandbox, in the order a page loads them. */
function loadCore() {
	const sandbox = {};
	sandbox.window = sandbox;
	vm.createContext(sandbox);
	for (const file of [
		shared('ui', '_generated', 'shortcut_sequences_data.js'),
		shared('ui', 'shortcut_sequences.js'),
		shared('ui', 'shortcut_sequences_engine.js')
	])
		vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: path.basename(file) });
	return { ...sandbox.ShortcutSequences, ...sandbox.ShortcutSequenceEngine };
}
const Core = loadCore();

// The sandbox's objects carry its own prototypes: compare their JSON shape.
const plain = (value) => (value === undefined ? value : JSON.parse(JSON.stringify(value)));

const corpus = json('tests', 'corpus', 'shortcuts', 'sequence_vectors.json');
const multiTap = json('tests', 'corpus', 'keyboard', 'multi_tap_vectors.json');

let failures = 0;
let passes = 0;
/** Runs one named check and records its outcome. */
function check(name, fn) {
	try {
		fn();
		passes += 1;
	} catch (error) {
		failures += 1;
		console.error(`FAIL ${name}\n  ${error.message}`);
	}
}

/** What a decision sets, in the corpus's shape. */
function normalize(decision) {
	const result = {};
	if (decision.consume) result.consume = true;
	if (decision.fire) result.fire = decision.fire.action;
	if (decision.replay) result.replay = decision.replay;
	if (decision.replay_times) result.replay_times = decision.replay_times;
	if (decision.waiting) result.waiting = true;
	if (decision.cancelled) result.cancelled = decision.cancelled;
	if (decision.unknown) result.unknown = decision.unknown;
	return result;
}

assert(corpus.vectors.length >= 25 && corpus.checks.length >= 9, 'the corpus keeps its inventory');

for (const item of corpus.grammar.valid) {
	check(`grammar parses ${item.trigger}`, () => {
		const parsed = Core.parse(item.trigger);
		const { trigger, ...expected } = item;
		assert.deepStrictEqual(plain(parsed), expected);
		assert.strictEqual(Core.id(parsed.kind, parsed.steps, parsed.count), trigger);
	});
}
for (const trigger of corpus.grammar.invalid) {
	check(`grammar refuses '${trigger}'`, () =>
		assert.strictEqual(typeof Core.parse(trigger).refusal, 'string')
	);
}
for (const value of corpus.grammar.leaders.valid) {
	check(`leader '${value}' is accepted`, () =>
		assert.deepStrictEqual(plain(Core.leader(value)), { leader: value === '' ? null : value })
	);
}
for (const value of corpus.grammar.leaders.invalid) {
	check(`leader '${value}' is refused`, () =>
		assert.strictEqual(typeof Core.leader(value).refusal, 'string')
	);
}

for (const item of corpus.checks) {
	check(`conflicts: ${item.id}`, () => {
		const { accepted, problems } = Core.check(item.bindings, item.options || {});
		assert.deepStrictEqual(plain(accepted.map((binding) => binding.trigger)), item.accepted);
		assert.deepStrictEqual(
			plain(
				problems.map((problem) => [
					problem.trigger,
					problem.kind,
					...(problem.other ? [problem.other] : [])
				])
			),
			item.problems
		);
	});
}

for (const vector of corpus.vectors) {
	check(`behaviour: ${vector.id}`, () => {
		const engine = new Core.Engine({
			...corpus.defaults,
			...(vector.options || {}),
			bindings: vector.bindings
		});
		assert.deepStrictEqual(plain(engine.problems()), []);
		if (vector.first_steps) assert.deepStrictEqual(plain(engine.firstSteps()), vector.first_steps);
		vector.events.forEach((event, index) => {
			let decision;
			let expected;
			if (event[0] === 'press') {
				decision = engine.press(event[1], event[2], event[3]);
				expected = event[4];
			} else if (event[0] === 'tick') {
				decision = engine.tick(event[1]);
				expected = event[2];
			} else if (event[0] === 'interrupt') {
				decision = engine.interrupt();
				expected = event[2];
			} else if (event[0] === 'cancel') {
				decision = engine.cancel();
				expected = event[2];
			} else {
				throw new Error('unknown corpus event ' + event[0]);
			}
			assert.deepStrictEqual(plain(normalize(decision)), expected, `event ${index + 1}`);
		});
		if (vector.hints) {
			assert.deepStrictEqual(plain(engine.hints(null)), vector.hints);
			assert.deepStrictEqual(plain(engine.pathDisplay()), vector.path);
		}
	});
}

for (const vector of multiTap.vectors) {
	check(`multi-tap: ${vector.id}`, () => {
		const counter = new Core.MultiTap({ window_ms: vector.window_ms, max_count: vector.max_count });
		vector.events.forEach((event, index) => {
			const label = `event ${index + 1}`;
			if (event[0] === 'tap') assert.strictEqual(counter.tap(event[1], event[2]), event[3], label);
			else if (event[0] === 'interrupt') counter.interrupt();
			else if (event[0] === 'released') counter.released(event[1]);
			else if (event[0] === 'repeat') counter.repeatSeen(event[1]);
			else if (event[0] === 'pending')
				assert.deepStrictEqual(
					plain(counter.pending(event[1])),
					{ id: event[2], count: event[3], deadline: event[4] },
					label
				);
			else throw new Error('unknown multi-tap event ' + event[0]);
		});
	});
}

check('the page twin fails fast on invalid timings and settings', () => {
	const base = { double_window_ms: 300, step_wait_ms: 1500, unknown: 'pass' };
	assert.throws(() => new Core.Engine({ ...base, double_window_ms: 0 }));
	assert.throws(() => new Core.Engine({ ...base, step_wait_ms: 1.5 }));
	assert.throws(() => new Core.Engine({ ...base, unknown: 'beep' }));
	assert.throws(() => new Core.Engine({ ...base, leader: 's' }));
});

check('the timing defaults are one value in the manifest and the timing registry', () => {
	const toml = fs.readFileSync(shared('core', 'timing', 'data', 'constants.toml'), 'utf8');
	const section = toml.split(/^\[shortcut_sequences\]$/m)[1].split(/^\[/m)[0];
	const manifest = fs.readFileSync(
		repoPaths.abs('ergoptia.catalog', 'settings/manifest.toml'),
		'utf8'
	);
	for (const leaf of ['double_tap_window_ms', 'next_key_timeout_ms', 'hint_delay_ms']) {
		const timing = section.match(new RegExp(`^${leaf} = (\\d+)$`, 'm'));
		assert(timing, `the timing registry declares shortcut_sequences.${leaf}`);
		const row = manifest.match(
			new RegExp(
				`\\[\\[features\\.shortcuts\\.sequence_settings\\]\\]\\nid = "${leaf}"[\\s\\S]*?\\ndefault = (\\d+)`
			)
		);
		assert(row, `the manifest declares shortcuts.sequence_settings.${leaf}`);
		assert.strictEqual(row[1], timing[1], `${leaf}: manifest default and timing registry differ`);
	}
	// The phone keyboard has a setting of its own for each delay.
	const pages = JSON.parse(
		fs.readFileSync(
			repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/settings/pages.json'),
			'utf8'
		)
	);
	const find = (id, node) =>
		node === null || typeof node !== 'object'
			? undefined
			: node.id === id && 'default' in node
				? node
				: Object.values(node)
						.map((child) => find(id, child))
						.find(Boolean);
	for (const [id, leaf] of [
		['sequencesTap', 'double_tap_window_ms'],
		['sequencesNext', 'next_key_timeout_ms']
	]) {
		const row = find(id, pages);
		assert(row, `pages.json declares ${id}`);
		assert.strictEqual(
			row.default,
			Number(section.match(new RegExp(`^${leaf} = (\\d+)$`, 'm'))[1]),
			`${id}: the default of the phone and the timing registry differ`
		);
	}
});

check('the page role order is the slot grammar order', () => {
	const roles = json('shortcuts', 'data', 'actions', 'slot_roles.json').modifier_order;
	for (const role of roles) assert.strictEqual(Core.parseStep(role).kind, 'modifier', role);
	assert.strictEqual(Core.parseSlot(roles.join('_') + '_a').roles.length, roles.length);
});

console.log(`shortcut sequences corpus: ${passes} passed, ${failures} failed`);
if (failures > 0) process.exit(1);
