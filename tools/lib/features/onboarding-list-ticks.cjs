// tools/lib/features/onboarding-list-ticks.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding List Ticks
 * DESCRIPTION:
 * The ticks of a first-run page that add one member to a list setting
 * ([onboarding.pages.<id>.members] of the manifest), such as English to the
 * typed languages. The page and the hosts keep the other members, so an answer
 * never erases a choice made elsewhere.
 * ==============================================================================
 */

'use strict';

/**
 * Builds the list ticks of one page on one platform.
 * @param {string} id Page id.
 * @param {object} page Declaration.
 * @param {string} platform Manifest platform token.
 * @param {object} features Indexed manifest features.
 * @param {object} projection Value projection.
 * @param {object} labels Label owner, which refuses an unknown key.
 * @returns {object[]} One group per list setting of the platform.
 */
function listTickGroups(id, page, platform, features, projection, labels) {
	return Object.entries(page.members || {}).flatMap(([settingPath, declared]) => {
		const where = `onboarding page ${id} list ${settingPath}`;
		labels.requireKey(declared.label_key, where);
		const feature = features.get(settingPath);
		if (!feature || projection.scopeOf(settingPath) !== id)
			throw new Error(`${where} is not a setting of its scope`);
		if (!feature.platforms.includes(platform)) return [];
		if (!(feature.enum_values || []).includes(declared.member))
			throw new Error(`${where} cannot hold ${declared.member}`);
		const values = projection.project(settingPath, platform);
		const item = {
			path: settingPath,
			value: [declared.member],
			default: values.default,
			recommended: values.recommended.includes(declared.member),
			member: declared.member,
			members: feature.enum_values,
			label: [{ key: declared.label_key }]
		};
		// No header: a group's header is a checkbox, and this is one choice.
		return [{ select_all: false, items: [item] }];
	});
}

/**
 * The JSON type a host reads for one field of a catalogue entry: a list tick
 * holds member names, so its list answers for them, as strings.
 * @param {object} entry Catalogue entry.
 * @param {string} field value or default.
 * @returns {string} A typeof name.
 */
function answerKind(entry, field) {
	const names = entry.member && entry[field].every((member) => typeof member === 'string');
	return names ? 'string' : typeof entry[field];
}

module.exports = { listTickGroups, answerKind };
