// apps/ergoptia/src/android/tools/workflow-texts.cjs

/**
 * ==============================================================================
 * MODULE: Android Workflow Data
 * DESCRIPTION:
 * What the Android keyboard knows of workflows: the rules its engine checks and
 * runs them by, for the assets, and what its settings and its bar say of them, for
 * the class Shared of make-data.cjs.
 *
 * FEATURES & RATIONALE:
 * 1. Every name of a step, a field, a value or a reason is the one the window of the
 *    computers shows, read from the French locale: the keyboard still speaks French
 *    only, and no text is typed twice.
 * 2. The rules are steps.json itself with the vocabulary of its key combinations,
 *    without what only a reader of the source needs: they are read once, when the
 *    first workflow runs or is shown.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { parse: parseToml } = require('smol-toml');
const repoPaths = require('#paths');
const { name: productName } = require('#products');
const { sequences } = require('./sequence-texts.cjs');

const read = (id, ...parts) => fs.readFileSync(repoPaths.abs(id, ...parts), 'utf8');
const readJson = (...file) => JSON.parse(read(...file));
const steps = () => readJson('workflows', 'catalog/common/steps.json');
const phone = () => readJson('workflows', 'catalog/common/phone.json');

/** @returns {object} The rules, the deadlines and what a phone cannot do. */
function rules() {
	const { $description: _described, ...catalogue } = steps();
	const names = (entries) => entries.map(({ id, aliases }) => ({ id, aliases }));
	const { modifiers, keys } = readJson('actions', 'catalog/common/send_keys.json');
	const { steps: kinds, conditions, opens } = phone();
	const { workflows: timings, limits } = parseToml(
		read('ergoptia.shared', 'core/timing/data/constants.toml')
	);
	// The one bound of a step that the registry keeps for the whole tray menu.
	const { menu_item_ref_bytes } = limits;
	return {
		catalogue: {
			...catalogue,
			limits: { ...catalogue.limits, menu_item_ref_bytes },
			vocabulary: { modifiers: names(modifiers), keys: names(keys) }
		},
		timings,
		phone: { steps: kinds, conditions, opens }
	};
}

/** @returns {object} The texts of the settings and of the bar. */
function texts() {
	const french = readJson('i18n.package', 'locales/fr.json');
	const text = (key) => {
		if (!french[key]) throw new Error(`workflows: no French text ${key}`);
		return french[key].replace('{@app}', productName('app', 'display'));
	};
	const catalogue = steps();
	const own = phone();
	const named = (family, ids) => ids.map((id) => ({ id, name: text(`workflows.${family}.${id}`) }));
	const runs = Object.keys(own.steps).filter((kind) => !own.steps[kind]);
	const conditions = Object.keys(own.conditions).filter((type) => !own.conditions[type]);
	const { source, op } = catalogue.conditions.matches.fields;
	const { under, keys } = sequences();
	// The signs a step names by themselves, the shortcuts by a word.
	const { key_signs: signs } = readJson('shortcuts', 'catalog/common/shortcut_sequences.json');
	const editor = (key) => text(`workflows.editor.${key}`);
	const { timings } = rules();
	return {
		workflowsMax: catalogue.limits.workflows_max,
		nameBytes: catalogue.limits.name_bytes,
		waitMaxMs: timings.wait_max_ms,
		...own.texts,
		up: editor('move_up'),
		down: editor('move_down'),
		removeStep: editor('remove_step'),
		delete: editor('delete'),
		hint: editor('placeholder_hint'),
		yes: text('workflows.field.then'),
		no: text('workflows.field.else'),
		into: text('workflows.field.into'),
		duration: text('workflows.field.duration_ms'),
		count: text('workflows.field.count'),
		value: text('workflows.field.value'),
		variableName: text('workflows.field.name'),
		op: text('workflows.field.op'),
		// What a new step may be, then the names of all of them.
		kinds: named('step', runs),
		all: named('step', Object.keys(own.steps)),
		conditions: named('value', conditions),
		sources: named('value', source.values),
		ops: named('value', op.values),
		why: Object.entries(own.reasons).map(([id, name]) => ({ id, name })),
		runWhy: named('reason', catalogue.run_reasons),
		refusals: named('refusal', catalogue.reasons),
		waits: own.waits,
		repeats: own.repeats,
		// The keys Android has under one name on every keyboard, as send_keys spells them.
		under: under.map(({ id, name }) => ({
			id: id.replace('primary', 'ctrl').replace('_', '+'),
			name
		})),
		keys: keys.map(({ id, name }) => ({ id: signs[id] ?? id, name }))
	};
}

module.exports = Object.freeze({ rules, texts });
