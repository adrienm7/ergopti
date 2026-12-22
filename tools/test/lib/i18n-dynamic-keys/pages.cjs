// tools/test/lib/i18n-dynamic-keys/pages.cjs

/**
 * ==============================================================================
 * MODULE: Page Key Families
 * DESCRIPTION:
 * The run-time key families of the shared pages: the diagnostics window
 * (model.js, checks.js, script.js and its native Windows fallback core.ahk),
 * the layout manager, the metrics charts, the Studio's « Essayer » tab and the
 * typing trainer (the ergotype page the Lab tree mounts). The diagnostics families read
 * the diagnostics schema the page renders from; the others read the constant
 * tables and loops of the page script itself, since those are the only
 * source of the ids the page appends.
 * ==============================================================================
 */

'use strict';

const ctx = require('./context.cjs');

/** The workflow editor page and the step catalogue its key families come from. */
const WORKFLOWS_PAGE = ctx.repoRel('lab.ui', 'user_workflows/script.js');
const WORKFLOW_STEPS = 'apps/ergoptia/_shared/shortcuts/data/workflows/steps.json';
/** The Windows library window host, which builds its page strings by name (keep_awake_library.json). */
const KEEP_AWAKE_LIBRARY_HOSTS = [
	'apps/ergoptia/windows/shortcuts/engine/keep_awake_library_window.ahk'
];
const KEEP_AWAKE_LIBRARY_DATA = 'apps/ergoptia/_shared/shortcuts/data/keep_awake_library.json';

const ROOT = 'apps/ergoptia/';
const TEMPLATE_REGISTRY = ROOT + '_shared/hotstrings/data/template_variables.json';
const TEMPLATE_EDITOR = ROOT + '_shared/ui/hotstring_editor/script.js';
const TEMPLATE_PICKER = ROOT + '_shared/ui/hotstring_template_picker.js';
// The import dialog and the closed codes its shared readers report.
const IMPORT_WIZARD = ROOT + '_shared/ui/hotstring_import/wizard.js';
const IMPORT_CORE = ROOT + '_shared/ui/hotstring_import/core.js';
const REMAP_CORE = ROOT + '_shared/ui/remap_import/core.js';
const LINUX_TEMPLATE_RUNNER = ROOT + 'linux/hotstrings/engine/template/runner.lua';
const SCHEMA = ROOT + '_shared/diagnostics/data/schema.json';
const MODEL = ROOT + '_shared/ui/healthcheck/model.js';
const CHECKS = ROOT + '_shared/ui/healthcheck/checks.js';
const PAGE_SCRIPT = ROOT + '_shared/ui/healthcheck/script.js';
const LAYOUT_MANAGER = ROOT + '_shared/ui/layout_manager/script.js';
const APPS_HELPERS = ROOT + '_shared/ui/metrics_apps/helpers.js';
const APPS_CHARTS = ROOT + '_shared/ui/metrics_apps/charts.js';
const TYPING_CHARTS = ROOT + '_shared/ui/metrics_typing/charts.js';
const CATALOGUE_AHK = ROOT + 'windows/layouts/engine/keylayout/catalogue.ahk';
const CATALOGUE_LUA = ROOT + '_shared/layouts/engine/composer/catalogue.lua';
const TRY_PAGE = ROOT + '_shared/ui/layout_try/try_page.js';
const TRY_TYPING = ROOT + '_shared/ui/layout_try/typing.js';
// The typing trainer as the app's Lab tree mounts it (manifest/paths.json
// mounts): its page and the engine scripts that declare the ids it appends.
const TRAINER = ROOT + '_shared/ui/ergotype/';
const TRAINER_PAGE = TRAINER + 'page.js';
const TRAINER_DRILLS = TRAINER + 'drills.js';
const TRAINER_SESSION = TRAINER + 'session.js';
const ANALYSIS_DATA = ROOT + '_shared/ui/layout_analysis/_generated/analysis_data.js';

// ==========================================
// ==========================================
// ======= 1/ Readers =======================
// ==========================================
// ==========================================

/**
 * The diagnostics schema the page and the native view both render from.
 * @returns {object}
 */
function schema() {
	return ctx.json(SCHEMA);
}

/**
 * The field rules the share policy enforces on one items section's rows: the
 * enums there are the values a driver may send for each column.
 * @param {string} section - Schema section id.
 * @returns {object}
 */
function itemFields(section) {
	const policy = schema().share_policy.projection.fields.sections.fields[section];
	return policy.fields.items.item.fields;
}

/**
 * Every match of a pattern's first group in a text, failing when none is
 * found so a renamed site cannot read as an empty family.
 * @param {string} text
 * @param {RegExp} pattern - Global pattern with one group.
 * @param {string} what - What the pattern reads, for the error.
 * @returns {string[]}
 */
function allOf(text, pattern, what) {
	const ids = [...text.matchAll(pattern)].map((m) => m[1]);
	if (ids.length === 0) throw new Error(`no ${what} found`);
	return ids;
}

/**
 * The text of a function's body in a page script. The body ends at the first
 * closing brace indented like the declaration, so a function nested in a page's
 * wrapper stops at its own end, not the wrapper's.
 * @param {string} rel - Repository-relative path.
 * @param {string} name - Function name.
 * @returns {string}
 */
function functionBody(rel, name) {
	const text = ctx.read(rel);
	const start = text.indexOf(`function ${name}(`);
	if (start < 0) throw new Error(`${rel} defines no ${name}`);
	const lineStart = text.lastIndexOf('\n', start) + 1;
	const indent = /^[\t ]*/.exec(text.slice(lineStart, start))[0];
	const end = text.indexOf(`\n${indent}}`, start);
	return text.slice(start, end < 0 ? undefined : end);
}

/**
 * The integers a `[0, 1, ...].map(...)` list holds in a page function.
 * @param {string} rel - Repository-relative path.
 * @param {string} name - Function name.
 * @returns {string[]}
 */
function mappedIndexes(rel, name) {
	const m = /\[([\d,\s]+)\]\.map/.exec(functionBody(rel, name));
	if (!m) throw new Error(`${name} maps no index list`);
	return m[1].split(',').map((n) => n.trim());
}

/**
 * The values of the contiguous constant block that follows a comment line:
 * the catalogue sources are declared together under one comment, apart from
 * the other sources (the composer) the page never shows.
 * @param {string} rel - Repository-relative path.
 * @param {string} comment - The comment text opening the block.
 * @param {RegExp} line - Pattern of one declaration, one group for its value.
 * @returns {string[]}
 */
function constantBlock(rel, comment, line) {
	const lines = ctx.read(rel).split('\n');
	let at = lines.findIndex((l) => l.includes(comment));
	if (at < 0) throw new Error(`${rel} has no "${comment}" block`);
	const ids = [];
	for (at++; at < lines.length; at++) {
		const m = line.exec(lines[at]);
		if (!m) break;
		ids.push(m[1]);
	}
	if (ids.length === 0) throw new Error(`${rel}: the "${comment}" block is empty`);
	return ids;
}

// ==========================================
// ==========================================
// ======= 2/ Families ======================
// ==========================================
// ==========================================

module.exports = [
	{
		prefix: 'import.skip.',
		files: [IMPORT_WIZARD],
		source: 'the SKIP codes of the hotstring import core',
		keys: () => ctx.keysOf('import.skip.', Object.values(ctx.literal(IMPORT_CORE, 'SKIP')))
	},
	{
		prefix: 'import.warn.',
		files: [IMPORT_WIZARD],
		source: 'the WARN codes of the hotstring import core',
		keys: () => ctx.keysOf('import.warn.', Object.values(ctx.literal(IMPORT_CORE, 'WARN')))
	},
	{
		prefix: 'import.lookalike.',
		files: [IMPORT_WIZARD],
		source: 'the LOOKALIKE codes of the hotstring import core',
		keys: () =>
			ctx.keysOf('import.lookalike.', Object.values(ctx.literal(IMPORT_CORE, 'LOOKALIKE')))
	},
	{
		prefix: 'import.advice.',
		files: [IMPORT_WIZARD],
		source: 'the ADVICE codes of the hotstring import core',
		keys: () => ctx.keysOf('import.advice.', Object.values(ctx.literal(IMPORT_CORE, 'ADVICE')))
	},
	{
		prefix: 'import.status.',
		files: [IMPORT_WIZARD],
		source: 'the row STATUS values of the hotstring import core',
		keys: () => ctx.keysOf('import.status.', Object.values(ctx.literal(IMPORT_CORE, 'STATUS')))
	},
	{
		prefix: 'import.col.',
		files: [IMPORT_WIZARD],
		source: 'the preview columns of the import dialog (ROW_COLUMNS)',
		keys: () => ctx.keysOf('import.col.', ctx.literal(IMPORT_WIZARD, 'ROW_COLUMNS'))
	},
	{
		prefix: 'import.resolution.',
		files: [IMPORT_WIZARD],
		source: 'the conflict choices of the import dialog (RESOLUTIONS)',
		keys: () => ctx.keysOf('import.resolution.', ctx.literal(IMPORT_WIZARD, 'RESOLUTIONS'))
	},
	{
		prefix: 'import.remap.col.',
		files: [IMPORT_WIZARD],
		source: 'the remap report columns of the import dialog (REMAP_COLUMNS)',
		keys: () => ctx.keysOf('import.remap.col.', ctx.literal(IMPORT_WIZARD, 'REMAP_COLUMNS'))
	},
	{
		prefix: 'import.remap_kind.',
		files: [IMPORT_WIZARD],
		source: 'the KIND values of the remap import core',
		keys: () => ctx.keysOf('import.remap_kind.', Object.values(ctx.literal(REMAP_CORE, 'KIND')))
	},
	{
		prefix: 'import.remap_reason.',
		files: [IMPORT_WIZARD],
		source: 'the REASON codes of the remap import core',
		keys: () => ctx.keysOf('import.remap_reason.', Object.values(ctx.literal(REMAP_CORE, 'REASON')))
	},
	{
		prefix: 'hotstring_template.family.',
		files: [TEMPLATE_EDITOR],
		source: 'the families of the hotstring template registry',
		keys: () => ctx.keysOf('hotstring_template.family.', ctx.json(TEMPLATE_REGISTRY).families)
	},
	{
		prefix: 'hotstring_template.availability.',
		files: [TEMPLATE_EDITOR],
		source: 'the partial and unavailable states of a registry variable on one system',
		keys: () => ctx.keysOf('hotstring_template.availability.', ['partial', 'no'])
	},
	{
		prefix: 'hotstring_template.reason.',
		files: [TEMPLATE_EDITOR],
		source: 'the reasons the registry gives for a variable that is partial or unavailable',
		keys: () =>
			ctx.keysOf('hotstring_template.reason.', [
				...new Set([
					...ctx
						.json(TEMPLATE_REGISTRY)
						.variables.map((variable) => variable.reason)
						.filter(Boolean),
					// A system without an operation executor yet (pending_executors).
					...Object.values(ctx.json(TEMPLATE_REGISTRY).pending_executors)
				])
			])
	},
	{
		prefix: 'hotstring_template.refusal.',
		files: [TEMPLATE_PICKER, LINUX_TEMPLATE_RUNNER],
		source: 'the closed refusal vocabulary of the hotstring template registry',
		keys: () => {
			const registry = ctx.json(TEMPLATE_REGISTRY);
			return ctx.keysOf('hotstring_template.refusal.', [
				...registry.parse_refusals,
				...registry.render_refusals
			]);
		}
	},
	{
		prefix: 'keepawake.library.',
		files: KEEP_AWAKE_LIBRARY_HOSTS,
		source: 'the page_keys of the anti-sleep library window protocol (keep_awake_library.json)',
		keys: () => ctx.keysOf('keepawake.library.', ctx.json(KEEP_AWAKE_LIBRARY_DATA).page_keys)
	},
	{
		prefix: 'workflows.field.',
		files: [WORKFLOWS_PAGE],
		source:
			'the field names of every step kind, target and condition of steps.json, plus the type selector',
		keys: () => {
			const steps = ctx.json(WORKFLOW_STEPS);
			const names = new Set(['type']);
			for (const kind of Object.values(steps.kinds))
				for (const name of Object.keys(kind.fields || {})) names.add(name);
			for (const table of [steps.targets, steps.conditions])
				for (const entry of Object.values(table))
					for (const name of Object.keys(entry.fields || entry)) names.add(name);
			return ctx.keysOf('workflows.field.', [...names]);
		}
	},
	{
		prefix: 'workflows.step.',
		files: [WORKFLOWS_PAGE],
		source: 'the step kinds of steps.json',
		keys: () => ctx.keysOf('workflows.step.', Object.keys(ctx.json(WORKFLOW_STEPS).kinds))
	},
	{
		prefix: 'workflows.value.',
		files: [WORKFLOWS_PAGE],
		source: 'the target and condition types of the shared workflow step catalogue (steps.json)',
		keys: () =>
			ctx.keysOf('workflows.value.', [
				...Object.keys(ctx.json(WORKFLOW_STEPS).targets),
				...Object.keys(ctx.json(WORKFLOW_STEPS).conditions)
			])
	},
	{
		prefix: 'workflows.refusal.',
		files: [WORKFLOWS_PAGE],
		source: 'the validation reasons of the shared workflow step catalogue (steps.json reasons)',
		keys: () => ctx.keysOf('workflows.refusal.', ctx.json(WORKFLOW_STEPS).reasons)
	},
	{
		prefix: 'workflows.reason.',
		files: [WORKFLOWS_PAGE],
		source: 'the run reasons of the shared workflow step catalogue (steps.json run_reasons)',
		keys: () => ctx.keysOf('workflows.reason.', ctx.json(WORKFLOW_STEPS).run_reasons)
	},
	{
		prefix: 'app_category.',
		files: [APPS_HELPERS],
		source: 'the preset ids of CATEGORY_ID_MAP in metrics_apps/helpers.js (CATEGORY_IDS)',
		keys: () =>
			ctx.keysOf('app_category.', Object.values(ctx.literal(APPS_HELPERS, 'CATEGORY_ID_MAP')))
	},
	{
		prefix: 'healthcheck.bus.',
		files: [MODEL],
		source: 'the peripheral_buses of the diagnostics schema',
		keys: () => ctx.keysOf('healthcheck.bus.', schema().peripheral_buses)
	},
	{
		prefix: 'healthcheck.column.',
		files: [MODEL],
		source: 'the columns of every items section of the diagnostics schema',
		keys: () =>
			schema()
				.sections.filter((section) => section.kind === 'items')
				.flatMap((section) =>
					section.columns.map((column) => `healthcheck.column.${section.id}.${column}`)
				)
	},
	{
		prefix: 'healthcheck.config_file.',
		files: [MODEL],
		source:
			"every driver's configuration.files of the diagnostics schema and the share policy's id enum",
		keys: () =>
			ctx.keysOf('healthcheck.config_file.', [
				...Object.values(schema().configuration.files).flat(),
				...itemFields('configuration_files').id.values
			])
	},
	{
		prefix: 'healthcheck.config_state.',
		files: [MODEL],
		source: "configuration.states of the diagnostics schema and the share policy's state enum",
		keys: () =>
			ctx.keysOf('healthcheck.config_state.', [
				...schema().configuration.states,
				...itemFields('configuration_files').state.values
			])
	},
	{
		prefix: 'healthcheck.day_log.',
		files: [PAGE_SCRIPT],
		source:
			'the day-log phases whose case labels fall through to the phase-named key in healthcheck/script.js',
		keys: () => {
			const m =
				/((?:case\s+'\w+':\s*)+)status\.textContent = t\('healthcheck\.day_log\.' \+ dayLog\.phase\)/.exec(
					ctx.read(PAGE_SCRIPT)
				);
			if (!m) throw new Error('the phase-named day-log key moved');
			return ctx.keysOf('healthcheck.day_log.', allOf(m[1], /case\s+'(\w+)'/g, 'phase'));
		}
	},
	{
		prefix: 'healthcheck.deep_tests.reason.',
		files: [CHECKS, MODEL],
		source:
			"the reasons of the schema's diagnostic_checks items, plus the not-run reasons checks.js writes (`reason: '...'`) and model.js defaults to",
		keys: () =>
			// Only a not_run result is labelled. checks.js assigns its other reason
			// (`result.reason = '...'`) to a failed check, which shows FAIL instead.
			ctx.keysOf('healthcheck.deep_tests.reason.', [
				...schema()
					.diagnostic_checks.items.filter((item) => item.reason)
					.map((item) => item.reason),
				...allOf(ctx.read(CHECKS), /reason:[^\n]*?'(\w+)'/g, 'not-run reason'),
				...allOf(ctx.read(MODEL), /result\.reason \|\| '(\w+)'/g, 'default reason')
			])
	},
	{
		prefix: 'healthcheck.device.',
		files: [MODEL],
		source: 'the peripheral_kinds of the diagnostics schema',
		keys: () => ctx.keysOf('healthcheck.device.', schema().peripheral_kinds)
	},
	{
		prefix: 'healthcheck.field.',
		files: [MODEL],
		source: 'the field ids of every section of the diagnostics schema (the page)',
		keys: () =>
			ctx.keysOf(
				'healthcheck.field.',
				schema().sections.flatMap((section) => (section.fields || []).map((field) => field.id))
			)
	},
	{
		prefix: 'healthcheck.permission.',
		files: [MODEL],
		source:
			"the permission ids of the diagnostics schema's permissions and of the share policy's id enum",
		keys: () =>
			ctx.keysOf('healthcheck.permission.', [
				...Object.values(schema().permissions).flatMap(Object.keys),
				...itemFields('permissions').id.values
			])
	},
	{
		prefix: 'healthcheck.permission_fix.',
		files: [MODEL],
		source: 'the permissions the diagnostics schema marks with a fix, on any driver',
		keys: () =>
			ctx.keysOf(
				'healthcheck.permission_fix.',
				Object.values(schema().permissions).flatMap((byId) =>
					Object.keys(byId).filter((id) => byId[id].fix)
				)
			)
	},
	{
		prefix: 'healthcheck.section.',
		files: [MODEL],
		source: 'the section ids of the diagnostics schema (the page)',
		keys: () =>
			ctx.keysOf(
				'healthcheck.section.',
				schema().sections.map((section) => section.id)
			)
	},
	{
		prefix: 'healthcheck.setting_type.',
		files: [MODEL],
		source: 'configuration.types of the diagnostics schema',
		keys: () => ctx.keysOf('healthcheck.setting_type.', schema().configuration.types)
	},
	{
		prefix: 'healthcheck.state.',
		files: [MODEL],
		source: "the share policy's permission state enum in the diagnostics schema",
		keys: () => ctx.keysOf('healthcheck.state.', itemFields('permissions').state.values)
	},
	{
		prefix: 'layout_manager.source_',
		files: [LAYOUT_MANAGER],
		source:
			'the catalogue index sources of layout_catalogue.ahk (Windows) and composer/catalogue.lua (macOS, Linux), plus the page default none',
		keys: () =>
			ctx.keysOf('layout_manager.source_', [
				...constantBlock(
					CATALOGUE_AHK,
					'Where the index the catalogue shows comes from.',
					/^global LAYOUT_CATALOGUE_SOURCE_\w+ := "(\w+)"/
				),
				...constantBlock(
					CATALOGUE_LUA,
					'Where the index shown by the catalogue comes from.',
					/^M\.SOURCE_\w+ = "(\w+)"/
				),
				// The page's own fallback when a host sends no source.
				...allOf(
					functionBody(LAYOUT_MANAGER, 'catalogueStatus'),
					/typeof state\.source === 'string' \? state\.source : '(\w+)'/g,
					'default source'
				)
			])
	},
	{
		prefix: 'layout_manager.status_',
		files: [LAYOUT_MANAGER],
		source: 'the statuses makeRow assigns in layout_manager/script.js',
		keys: () =>
			ctx.keysOf(
				'layout_manager.status_',
				allOf(functionBody(LAYOUT_MANAGER, 'makeRow'), /status = '(\w+)'/g, 'row status')
			)
	},
	{
		prefix: 'ui_typing.calendar_month_',
		files: [APPS_CHARTS],
		source: 'getUTCMonth(), whose 0..11 range the calendar fixes',
		keys: () =>
			ctx.keysOf(
				'ui_typing.calendar_month_',
				Array.from({ length: 12 }, (_, month) => String(month))
			)
	},
	{
		prefix: 'ui_typing.day_',
		files: [TYPING_CHARTS],
		source: 'the weekday indexes days_fr maps in metrics_typing/charts.js',
		keys: () => ctx.keysOf('ui_typing.day_', mappedIndexes(TYPING_CHARTS, 'days_fr'))
	},
	{
		prefix: 'ui_typing.heatmap_day_',
		files: [APPS_HELPERS],
		source: 'the weekday ids metricWeekdayLabels maps in metrics_apps/helpers.js',
		keys: () => {
			const m = /\[([^\]]+)\]\.map/.exec(functionBody(APPS_HELPERS, 'metricWeekdayLabels'));
			if (!m) throw new Error('metricWeekdayLabels maps no weekday list');
			return ctx.keysOf('ui_typing.heatmap_day_', allOf(m[1], /'(\w+)'/g, 'weekday'));
		}
	},
	{
		prefix: 'ui_typing.month_',
		files: [TYPING_CHARTS],
		source: 'the month indexes months_fr maps in metrics_typing/charts.js',
		keys: () => ctx.keysOf('ui_typing.month_', mappedIndexes(TYPING_CHARTS, 'months_fr'))
	},
	{
		prefix: 'layout_try.level.',
		files: [TRY_PAGE],
		source: 'the four library levels of layout_try/typing.js (LEVELS)',
		keys: () => ctx.keysOf('layout_try.level.', ctx.literal(TRY_TYPING, 'LEVELS'))
	},
	{
		prefix: 'layout_analysis.filter.origin_',
		files: [TRY_PAGE, TRAINER_PAGE],
		source:
			'the library origins the « Essayer » list and the typing trainer group (ORIGINS), but « library », its own key',
		keys: () =>
			ctx.keysOf(
				'layout_analysis.filter.origin_',
				[...ctx.literal(TRY_PAGE, 'ORIGINS'), ...ctx.literal(TRAINER_PAGE, 'ORIGINS')].filter(
					(origin) => origin !== 'library'
				)
			)
	},
	{
		prefix: 'typing_trainer.drill.',
		files: [TRAINER_PAGE],
		source: 'the drills of the typing trainer engine (drills.js DRILLS)',
		keys: () =>
			ctx.keysOf(
				'typing_trainer.drill.',
				ctx.page([TRAINER_DRILLS], 'TYPING_TRAINER_DRILLS.DRILLS')
			)
	},
	{
		prefix: 'typing_trainer.language.',
		files: [TRAINER_PAGE],
		source: 'the languages of the typing trainer page (LANGUAGE_CORPORA)',
		keys: () =>
			ctx.keysOf(
				'typing_trainer.language.',
				Object.keys(ctx.literal(TRAINER_PAGE, 'LANGUAGE_CORPORA'))
			)
	},
	{
		prefix: 'typing_trainer.mode.',
		files: [TRAINER_PAGE],
		source: 'the error modes of the typing trainer engine (session.js MODES)',
		keys: () =>
			ctx.keysOf(
				'typing_trainer.mode.',
				ctx.page([TRAINER_SESSION], 'TYPING_TRAINER_SESSION.MODES')
			)
	},
	{
		prefix: 'typing_trainer.keyboard_position.',
		files: [TRAINER_PAGE],
		source: 'the keyboard positions of the typing trainer page (KEYBOARD_POSITIONS)',
		keys: () =>
			ctx.keysOf(
				'typing_trainer.keyboard_position.',
				ctx.literal(TRAINER_PAGE, 'KEYBOARD_POSITIONS')
			)
	},
	{
		prefix: 'typing_trainer.sound.',
		files: [TRAINER_PAGE],
		source: 'the sound themes of the typing trainer page (SOUND_THEMES)',
		keys: () => ctx.keysOf('typing_trainer.sound.', ctx.literal(TRAINER_PAGE, 'SOUND_THEMES'))
	},
	{
		prefix: 'typing_trainer.finger.',
		files: [TRAINER_PAGE],
		source:
			'LAYOUT_ANALYSIS_DATA.model.fingers, which the trainer names in its finger drill and next-key line',
		keys: () =>
			ctx.keysOf(
				'typing_trainer.finger.',
				ctx.page([ANALYSIS_DATA], 'LAYOUT_ANALYSIS_DATA.model.fingers')
			)
	},
	{
		prefix: 'typing_trainer.level.',
		files: [TRAINER_PAGE],
		source:
			'the levels of the « Essayer » typist the trainer reads keys through (layout_try/typing.js LEVELS)',
		keys: () => ctx.keysOf('typing_trainer.level.', ctx.literal(TRY_TYPING, 'LEVELS'))
	},
	{
		prefix: 'typing_trainer.error.',
		files: [TRAINER_PAGE],
		source:
			'the generation error codes failure() names by their own key in the typing trainer page',
		keys: () =>
			ctx.keysOf(
				'typing_trainer.error.',
				allOf(functionBody(TRAINER_PAGE, 'failure'), /error\.code === '(\w+)'/g, 'error code')
			)
	},
	{
		prefix: 'typing_trainer.stat.',
		files: [TRAINER_PAGE],
		source: 'the statistics drawStats() lists in the typing trainer page',
		keys: () =>
			ctx.keysOf(
				'typing_trainer.stat.',
				allOf(functionBody(TRAINER_PAGE, 'drawStats'), /^\s*\['(\w+)',/gm, 'statistic')
			)
	},
	{
		prefix: 'typing_trainer.',
		files: [TRAINER_PAGE],
		source: 'the error table headings the typing trainer page loops over',
		keys: () => {
			const m = /for \(const key of \[([^\]]*)\]\)/.exec(ctx.read(TRAINER_PAGE));
			if (!m) throw new Error('the error table heading loop moved');
			return ctx.keysOf('typing_trainer.', allOf(m[1], /'(\w+)'/g, 'heading'));
		}
	}
];
