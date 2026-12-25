// apps/video/src/common/scripts/action-platforms.mjs

/**
 * ==============================================================================
 * MODULE: Action Platform Filter
 * DESCRIPTION:
 * Decides whether a catalogue action counts for a system. The
 * shared actions.toml `platform` field is "all" or a comma-separated list of
 * driver keys ("ahk", "hs,ahk", …), the form the generator of the drivers'
 * action catalogue validates.
 * ==============================================================================
 */

/**
 * Whether an action declared for `platform` is available on the driver `tag`.
 * @param {string} platform The action's catalogue platform field.
 * @param {string|null} tag The selected OS's driver key, null when none.
 * @returns {boolean}
 */
export function isActionOnPlatform(platform, tag) {
	if (platform === 'all') return true;
	if (tag === null) return false;
	return platform
		.split(',')
		.map((key) => key.trim())
		.includes(tag);
}
