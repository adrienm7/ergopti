// tools/test/test-phone-setting-defaults.cjs

/**
 * ==============================================================================
 * MODULE: Phone Setting Defaults Single Source
 * DESCRIPTION:
 * The default of every phone setting lives once, in the touch-keyboard module's
 * settings/pages.json: iOS reads it there, and Android compiles it as
 * Shared.Defaults (the Android tools' make-data.cjs). This gate
 * refuses a second copy in the Android sources:
 *   1. a default typed in Java, a literal (`getBoolean("caps", true)`) or a
 *      hand constant (`getInt("space", SPACE)`), whether it agrees or not;
 *   2. a setting that pages.json does not declare read with two defaults.
 *
 * ROOT CAUSE GUARDED:
 * Android typed each default again at every read, so the two phones could
 * drift with every gate green: nothing compared the Java literal with the file
 * the iOS keyboard reads. « captures » was read as on by one screen and off by
 * another, and « last » as five layouts here and none there.
 *
 * USAGE: npm run test:phone-setting-defaults
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { constantsIn, readsIn, scan } = require('../lib/phone-setting-defaults.cjs');

/** Fewer reads than this were not found at all: the scan lost the way Java reads its settings. */
const LEAST_READS = 200;

/** The detector must find what it guards against, or a green run proves nothing. */
function selfCheck() {
	const defaults = new Map(
		Object.entries({
			caps: { default: true },
			space: { default: 4 },
			width: { default: 100, perMode: true },
			side: { default: 4, perMode: true, follows: 'space' },
			top: { default: '', borrows: true }
		})
	);
	const names = constantsIn({
		Aims: '/** ON = "none" */ static final String ON = "caps", NAMED = "a, b";',
		Fixture: 'static final String ON = "space";'
	});
	const lines = [
		['p.getBoolean("caps", false)', 'mismatch'],
		['p.getBoolean(Aims.ON, true)', 'literal'],
		['p.getInt(ON, 5)', 'mismatch'],
		['p.getInt("space", KeyboardView.SPACE)', 'constant'],
		['p.getInt("space", Shared.Defaults.CAPS)', 'constant'],
		['p.getInt("width" + e, 100)', 'literal'],
		['ui.toggle("Name, quoted)", help("a", 1), "caps", true, null)', 'literal'],
		['ui.choice("Name", "", "caps", ids, names, CHOICES[0], null)', 'constant'],
		['p.getInt("side" + key, p.getInt("caps", Shared.Defaults.CAPS))', 'constant'],
		['p.getInt("side" + key, Shared.Defaults.SIDE)', 'constant'],
		['p.getBoolean("caps", Shared.Defaults.CAPS)', 'generated'],
		['p.getInt("width" + mode.key, Shared.Defaults.WIDTH)', 'generated'],
		['p.getInt("side" + key, p.getInt("space", Shared.Defaults.SPACE))', 'generated'],
		['p.getInt("top", p.back)', 'generated'],
		['p.getInt("top", SETS[0][0])', 'constant'],
		['p.getInt("top", 0)', 'mismatch'],
		['// p.getBoolean("caps", false)', 'nothing'],
		['p.getInt("caps" + name, 3)', 'nothing'],
		['p.getBoolean("other", true)', 'nothing']
	];
	for (const [line, wanted] of lines) {
		const found = readsIn(`${line};`, 'Fixture.java', defaults, names);
		const first = [
			found.mismatches.length > 0 && 'mismatch',
			found.literal.length > 0 && 'literal',
			found.constant.length > 0 && 'constant',
			found.generated > 0 && 'generated'
		].find(Boolean);
		assert.equal(first || 'nothing', wanted, line);
	}
	assert.deepEqual(
		readsIn('p.getBoolean("caps", false);\np.getBoolean("other", true);', 'Fixture.java', defaults)
			.values,
		[
			['caps', 'false'],
			['other', 'true']
		]
	);
}

/** Every complaint about today's tree; empty when the gate passes. */
function problems(result) {
	return [
		...result.literal_reads.map(
			({ file, line, id, literal }) =>
				`${file}:${line}: ${id} has its default typed again (${literal}); read Shared.Defaults instead`
		),
		...result.constant_reads.map(
			({ file, line, id, expression }) =>
				`${file}:${line}: ${id} has the default ${expression}; read Shared.Defaults instead`
		),
		...result.conflicting_ids.map(
			({ id, defaults }) =>
				`${id} is read with the defaults ${defaults.join(' and ')}: give it one, in pages.json`
		)
	];
}

selfCheck();
const result = scan(REPO_ROOT);
const found = problems(result);
if (found.length > 0) {
	console.error(`phone setting defaults: ${found.length} problem(s)\n  ${found.join('\n  ')}`);
	process.exit(1);
}
assert.ok(
	result.generated_reads >= LEAST_READS,
	'the scan no longer finds how Java reads a setting'
);
console.log(
	`phone setting defaults: ${result.shared_defaults} in pages.json, ${result.generated_reads} reads in Java, 0 copies`
);
