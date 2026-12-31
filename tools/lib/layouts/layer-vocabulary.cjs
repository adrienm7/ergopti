// tools/lib/layouts/layer-vocabulary.cjs

/**
 * ==============================================================================
 * MODULE: Layer Vocabulary for the Phone Keyboards
 * DESCRIPTION:
 * What a layer file may name, as flat tables: the Android build compiles them
 * into its shared data, and iOS reads them as a resource. The Java and Swift
 * readers of layers.toml then need neither a second table nor a TOML parser for
 * the vocabulary itself.
 *
 * FEATURES & RATIONALE:
 * 1. One source: layer_actions.toml and the registry of physical keys, read by
 *    the reference loader (keymap-layers.cjs).
 * 2. Fail fast: a rule the two readers do not know (a kind of input or a count
 *    kept to some systems) stops the build instead of being dropped.
 * ==============================================================================
 */

'use strict';

const { MAX_INTEGER_DIGITS, RECOMMENDED_PATH, loadContext } = require('./keymap-layers.cjs');

/** The entry of an action for every system that has none of its own. */
const EVERY_SYSTEM = 'all';

/**
 * The vocabulary of the layer files.
 * @returns {object} The version, the systems, the modifiers, the keys and the actions.
 * @throws {Error} When a rule names some systems only and no phone reader follows it.
 */
function layerVocabulary() {
	const { registry, vocabulary, platforms } = loadContext();
	const count = vocabulary.parameters.repeat_count;
	if (Object.keys(vocabulary.source_kinds ?? {}).length > 0)
		throw new Error('layer_actions.toml: the phone readers know no [source_kinds]');
	for (const [name, { platforms: own }] of Object.entries(vocabulary.parameters))
		if (own.join() !== platforms.join())
			throw new Error(`layer_actions.toml: the phone readers take ${name} on every system`);
	return {
		version: vocabulary._meta.layers_schema_version,
		file: vocabulary._meta.user_file,
		digits: MAX_INTEGER_DIGITS,
		platforms,
		order: vocabulary._meta.modifier_order,
		primary: platforms.map((platform) => vocabulary.primary_modifier[platform]),
		limited: Object.entries(vocabulary.modifiers).map(([id, rule]) => ({
			id,
			platforms: rule.platforms,
			reason: rule.reason_key
		})),
		count: { min: count.min, max: count.max },
		keys: Object.entries(registry.keys).map(([code, { kind }]) => ({
			code,
			typed: kind === 'key'
		})),
		actions: Object.entries(vocabulary.actions).map(([id, action]) => ({
			id,
			group: action.group ?? '',
			repeats: action.repeatable === true,
			reason: action.reason_key ?? '',
			does: platforms.map((platform) => action[platform] ?? action[EVERY_SYSTEM] ?? '')
		}))
	};
}

module.exports = Object.freeze({ RECOMMENDED_PATH, layerVocabulary });
