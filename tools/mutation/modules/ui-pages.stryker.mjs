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
 * 3. A surviving mutant is listed with its reason in ui-pages.equivalents.json;
 *    ui-pages.check.cjs judges the groups' reports against that list.
 * 4. program_parameter.js, update_channels.js, version_order.js and the value
 *    check are mutated by the repository's root Stryker configuration.
 *
 * USAGE:
 *   MUTATION_GROUP=<name> npx stryker run <this file>
 * ==============================================================================
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import paths from '../../lib/paths.cjs';
import repoPaths from '../../lib/repo-paths.cjs';

const { sharedRel } = paths;

const ui = (file) => sharedRel(`ui/${file}`);
const TESTS = `${repoPaths.rel('tools.test')}/ui-pages`;

/** Sources of each group, and the test files that must kill their mutants. */
export const GROUPS = {
	model_browser: [[ui('model_browser/script.js')], /^model-browser-/],
	prompt_editor: [[ui('prompt_editor/script.js')], /^prompt-editor-/],
	download_window: [
		[ui('download_window/script.js'), ui('download_window/network_failure.js')],
		/^download-window-/
	],
	user_workflows: [[ui('user_workflows/script.js')], /^(user-workflows|workflows)-/],
	step_value: [[ui('user_workflows/step_value.js')], /^user-workflows-step-value/],
	workflow_model: [[ui('workflow_model.js')], /^(workflow-model|user-workflows)-/],
	layout_manager: [[ui('layout_manager/script.js')], /^(layout-manager-|escape-input-composition)/],
	layout_editor_window: [
		[ui('layout_editor_window/script.js')],
		/^(layout-editor-window-|studio-tabs-keyboard-return)/
	],
	config_cleanup: [[ui('config_cleanup/script.js')], /^config-cleanup-/],
	error_dialog: [[ui('error_dialog/script.js')], /^error-dialog-/],
	personal_info_editor: [
		[ui('personal_info_editor/script.js')],
		/^(personal-info-editor-|personal-editor-escape)/
	],
	paths_editor: [[ui('paths_editor/script.js')], /^paths-editor-/],
	markdown: [[ui('markdown.js')], /^markdown-/],
	redact: [[ui('redact.js')], /^redact-/],
	issue_link: [[ui('issue_link.js')], /^issue-link-/],
	answer_charts: [[ui('answer_charts.js')], /^(answer_charts|answer-charts)-/],
	answer_drawing: [[ui('answer_drawing.js')], /^answer_drawing-/],
	answer_page: [[ui('answer_page.js')], /^answer_page-/],
	card_charts: [[ui('card_charts.js')], /^card_charts-/],
	activity_maps: [[ui('activity_maps.js')], /^activity_maps-/],
	view_drawings: [[ui('view_drawings.js')], /^view_drawings-/],
	edit_history: [[ui('edit_history.js')], /^edit-history-/],
	host_bridge: [[ui('host_bridge.js')], /^host-bridge-/],
	transfer_progress: [[ui('transfer_progress.js')], /^transfer-progress-/],
	a11y_prefs: [[ui('a11y_prefs.js')], /^a11y-prefs-/],
	page_turn: [[ui('page_turn.js')], /^page-turn-/],
	page_locale: [[ui('page_locale.js')], /^page-locale\./],
	theme_choice: [[ui('theme_choice.js')], /^theme-choice\./],
	theme_tokens: [[ui('theme_tokens.js')], /^theme-tokens\./],
	dom_utils: [[ui('dom_utils.js')], /^dom-utils\./],
	key_names: [[ui('key_names.js')], /^(key-names|key-names-inherited-ids)\./],
	minimum_system: [[ui('minimum_system.js')], /^minimum-system\./],
	repository_links: [[ui('repository_links.js')], /^repository-links\./],
	keyboards_editor: [
		[ui('keyboards_editor/script.js'), ui('keyboards_editor/keys.js')],
		/^keyboards-editor-/
	],
	i18n: [[`${repoPaths.rel('i18n.package')}/src/web/i18n.js`], /^i18n\./]
};

const name = process.env.MUTATION_GROUP;
if (!Object.hasOwn(GROUPS, name ?? ''))
	throw new Error(`MUTATION_GROUP must be one of ${Object.keys(GROUPS).join(', ')}`);
const [mutate, pattern] = GROUPS[name];
const tests = fs
	.readdirSync(new URL('../../test/ui-pages/', import.meta.url), { recursive: true })
	.filter((file) => /\.test\.(cjs|mjs)$/.test(file) && pattern.test(path.basename(file)))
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
