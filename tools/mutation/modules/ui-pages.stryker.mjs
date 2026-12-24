// tools/mutation/modules/ui-pages.stryker.mjs

/**
 * ==============================================================================
 * MODULE: Mutation Configuration of the ui-pages Lot
 * DESCRIPTION:
 * Mutates the shared pages and page scripts of the lot, one group at a time, so a
 * mutant replays only the tests that load its file.
 *
 * FEATURES & RATIONALE:
 * 1. The command runner cannot select tests by mutant: a group names its sources
 *    and its tests, and MUTATION_GROUP picks it.
 * 2. A mounted file is mutated at its package source.
 *
 * USAGE:
 *   MUTATION_GROUP=<name> npx stryker run <this file>
 * ==============================================================================
 */

import fs from 'node:fs';
import os from 'node:os';

import paths from '../../lib/paths.cjs';
import repoPaths from '../../lib/repo-paths.cjs';

const { sharedRel } = paths;

const ui = (file) => sharedRel(`ui/${file}`);
const TESTS = repoPaths.rel('tools.test');

/** Sources of each group, and the test files that must kill their mutants. */
export const GROUPS = {
	model_browser: [[ui('model_browser/script.js')], /^test-mutation-model-browser-/],
	prompt_editor: [[ui('prompt_editor/script.js')], /^test-mutation-prompt-editor-/],
	download_window: [
		[ui('download_window/script.js'), ui('download_window/network_failure.js')],
		/^test-mutation-download-window-/
	],
	user_workflows: [[ui('user_workflows/script.js')], /^test-mutation-user-workflows-/],
	workflow_model: [[ui('workflow_model.js')], /^test-mutation-(workflow-model|user-workflows)-/],
	layout_manager: [[ui('layout_manager/script.js')], /^test-mutation-layout-manager-/],
	layout_editor_window: [
		[ui('layout_editor_window/script.js')],
		/^test-mutation-layout-editor-window-/
	],
	config_cleanup: [[ui('config_cleanup/script.js')], /^test-mutation-config-cleanup-/],
	error_dialog: [[ui('error_dialog/script.js')], /^test-mutation-error-dialog-/],
	personal_info_editor: [
		[ui('personal_info_editor/script.js')],
		/^test-mutation-personal-info-editor-/
	],
	paths_editor: [[ui('paths_editor/script.js')], /^test-mutation-paths-editor-/],
	markdown: [[ui('markdown.js')], /^test-mutation-markdown-/],
	redact: [[ui('redact.js')], /^test-mutation-redact-/],
	issue_link: [[ui('issue_link.js')], /^test-mutation-issue-link-/],
	answer_charts: [[ui('answer_charts.js')], /^test-mutation-answer_charts-/],
	answer_drawing: [[ui('answer_drawing.js')], /^test-mutation-answer_drawing-/],
	answer_page: [[ui('answer_page.js')], /^test-mutation-answer_page-/],
	card_charts: [[ui('card_charts.js')], /^test-mutation-card_charts-/],
	activity_maps: [[ui('activity_maps.js')], /^test-mutation-activity_maps-/],
	view_drawings: [[ui('view_drawings.js')], /^test-mutation-view_drawings-/],
	edit_history: [[ui('edit_history.js')], /^test-mutation-edit-history-/],
	host_bridge: [[ui('host_bridge.js')], /^test-mutation-host-bridge-/],
	transfer_progress: [[ui('transfer_progress.js')], /^test-mutation-transfer-progress-/],
	a11y_prefs: [[ui('a11y_prefs.js')], /^test-mutation-a11y-prefs-/],
	page_turn: [[ui('page_turn.js')], /^test-mutation-page-turn-/],
	page_locale: [[ui('page_locale.js')], /^test-mutation-page-locale\./],
	theme_choice: [[ui('theme_choice.js')], /^test-mutation-theme-choice\./],
	theme_tokens: [[ui('theme_tokens.js')], /^test-mutation-theme-tokens\./],
	dom_utils: [[ui('dom_utils.js')], /^test-mutation-dom-utils\./],
	key_names: [[ui('key_names.js')], /^test-(mutation-key-names|key-names-inherited-ids)\./],
	minimum_system: [[ui('minimum_system.js')], /^test-mutation-minimum-system\./],
	repository_links: [[ui('repository_links.js')], /^test-mutation-repository-links\./],
	i18n: [[`${repoPaths.rel('i18n.package')}/src/web/i18n.js`], /^test-mutation-i18n\./]
};

const name = process.env.MUTATION_GROUP;
if (!Object.hasOwn(GROUPS, name ?? ''))
	throw new Error(`MUTATION_GROUP must be one of ${Object.keys(GROUPS).join(', ')}`);
const [mutate, pattern] = GROUPS[name];
const tests = fs
	.readdirSync(new URL('../../test/', import.meta.url))
	.filter((file) => pattern.test(file))
	.sort();
if (tests.length === 0) throw new Error(`no test for the group ${name}`);

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
export default {
	testRunner: 'command',
	commandRunner: { command: tests.map((file) => `node ${TESTS}/${file}`).join(' && ') },
	mutate,
	reporters: ['clear-text', 'json'],
	jsonReporter: { fileName: `reports/mutation/ui-pages/${name}.json` },
	thresholds: { break: 100, low: 100, high: 100 },
	timeoutMS: 10000,
	concurrency: Math.max(1, os.availableParallelism() - 1),
	tempDirName: `.stryker-tmp/${name}`,
	cleanTempDir: true,
	ignorePatterns: ['node_modules', 'reports', '.stryker-tmp', '.claude', '.git', 'static']
};
