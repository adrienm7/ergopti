// stryker.config.mjs

/**
 * ==============================================================================
 * MODULE: Stryker Mutation Testing Configuration
 * DESCRIPTION:
 * Configures Stryker to run mutation testing against the JS domain layer.
 * Targets the reference implementations in test-mutation-targets.cjs, which
 * exercise the Registry tail-char bucketing, HotstringMatcher algorithm, and
 * Expander decide/cycle logic.
 *
 * FEATURES & RATIONALE:
 * 1. Command runner: no test framework adapter needed — scripts run via Node
 *    directly, so the built-in "command" runner handles execution.
 * 2. Focused mutants: only domain and port spec files are mutated; generated
 *    code and node_modules are excluded to avoid noise.
 * 3. Thresholds: 100 on all three levels — every mutant of every target is now
 *    reachable through the harness, so any survivor fails the run.
 * ==============================================================================
 */

// The targets live in the shared tree, whose location the paths manifest owns.
import os from 'node:os';

import paths from './tools/lib/paths.cjs';

const { sharedRel } = paths;

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'command',
	commandRunner: {
		command: 'node tools/test/test-mutation-targets.cjs'
	},

	mutate: [
		// Only mutate domain files that contain actual algorithm logic exercised by
		// the test harness. Domain spec files that are purely pseudocode + typedefs
		// (Expander, GestureRecognizer, Terminators, ProfileSelector, PromptBuilder)
		// produce unkillable mutants and inflate the surviving count without
		// measuring anything real. Registry and HotstringMatcher contain
		// the canonical algorithmic code (bucketing, sorting, matching) that the
		// harness actually exercises — those are the meaningful mutation targets.
		sharedRel('core/text/data/domain/Registry.spec.js'),
		sharedRel('core/text/data/domain/HotstringMatcher.spec.js'),
		// The canonical semver ordering the three updaters replay. It is pure
		// logic with a shared vector table, so every mutant is killable.
		sharedRel('updater/data/version.js'),
		// The canonical update-check schedule the three updaters replay. Same
		// shape: pure arithmetic over a shared vector table, every mutant killable.
		sharedRel('updater/data/schedule.js'),
		// The update-channel registry interpreter the Versions page, the Lua port
		// and the AHK port share: a pure data interpreter with one vector table.
		sharedRel('ui/update_channels.js'),
		// The semver order the Versions page loads as a plain script, replayed
		// against the same shared vector table version.js is pinned to.
		sharedRel('ui/version_order.js'),
		// The freshness banner both metrics dashboards load: a pure core plus the
		// one banner it paints, driven through a page fixture.
		sharedRel('ui/metrics_freshness.js'),
		// The one ISO-Enter outline every board draws: pure key geometry, every
		// branch reachable from a rectangle that is not an L.
		sharedRel('ui/key_shape.js'),
		// The chart disclosure plugin both metrics dashboards load: tooltip words,
		// one disclosure per canvas, and the reading font and spacing.
		sharedRel('ui/metrics_chart_values.js'),
		// The day identity both metrics dashboards load: the date keys they store
		// and read, the day and month arithmetic, and the hour window they chart.
		sharedRel('ui/metrics_calendar.js'),
		// The rebuild banner both dashboards load: the host's percentage and
		// remaining time, the partial-data notice and the status region it paints.
		sharedRel('ui/metrics_rebuild_banner.js'),
		// The program parameter both hosts serialise for the action picker: the
		// version, the executable in the host's syntax and the literal arguments,
		// read back and refused field by field.
		sharedRel('ui/program_parameter.js'),
		// The stacked-row expiry engine the AHK and Hammerspoon tooltips both
		// replay: one shared corpus, every deadline branch reachable from rows.
		sharedRel('core/ui/data/tooltip/dequeue.js'),
		// The layout engine the same two tooltips share: the anchor cascade, the
		// screen clamp and both canvas geometries, driven by the layout corpus.
		sharedRel('core/ui/data/tooltip/layout.js'),
		// The ordered phases and the invariants both tooltips follow while they
		// are hidden, so no driver can show a surface before it is painted.
		sharedRel('core/ui/data/tooltip/lifecycle.js'),
		// The one value rule the three drivers and the web pages share: the
		// schema, the stored and typed vectors, and the refusal sentences.
		sharedRel('settings/data/value_schema/value_check.js'),
		// The shortcut typing engine (« typed with the shortcuts ») the Studio pages and
		// the worker share: the case rules, the registration variants, the
		// end-character and cascade selection, and the planner that types only
		// the replacement it can prove a driver would type back.
		sharedRel('ui/layout_analysis/shortcut_typing/shortcut_typing.js'),
		// The PDF text reader the Comparer reads a .pdf through: its lexer, its
		// dictionaries and fonts, and the pen that follows the text operators,
		// each a published stage the harness pins on its own input.
		sharedRel('ui/layout_analysis/pdf_text.js'),
		sharedRel('ui/layout_analysis/corpus_files.js'),
		'!**/node_modules/**'
	],

	reporters: ['html', 'clear-text', 'progress'],
	htmlReporter: { fileName: 'reports/mutation/mutation.html' },

	thresholds: {
		// The normative tables are pinned value by value, so a drift in a fixture
		// fails like a logic change and every mutant is killable.
		break: 100,
		low: 100,
		high: 100
	},

	// The whole harness runs in about a second, so a mutant still running after
	// five more is an infinite loop; a longer grace only lets it eat the
	// runner's memory, which once got the CI runner shut down.
	timeoutMS: 5000,
	// Every mutant reruns the whole harness, so the run scales with the cores,
	// one kept free for Stryker and the runner itself.
	concurrency: Math.max(1, os.availableParallelism() - 1),
	tempDirName: '.stryker-tmp',
	cleanTempDir: true,

	// `.claude` holds agent scratch state including git WORKTREES, whose .husky/_
	// entries are not copyable — Stryker died with EPERM trying to clone one into
	// its sandbox, so `npm run test:js -- --full` could not complete locally at
	// all. CI only runs mutation on main, so this stayed invisible on dev. `.git`
	// is excluded for the same reason: it is large, irrelevant to mutants, and
	// full of files that resist copying.
	ignorePatterns: ['_generated', 'node_modules', 'reports', '.stryker-tmp', '.claude', '.git']
};

export default config;
