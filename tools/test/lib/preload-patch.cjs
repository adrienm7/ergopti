// tools/test/lib/preload-patch.cjs

/**
 * ==============================================================================
 * MODULE: Preload Module Patch
 * DESCRIPTION:
 * A test that runs a command on a planted checkout preloads a module replacing
 * some exports of the modules the command reads. This writes that replacement,
 * the same way for every such test.
 * ==============================================================================
 */

'use strict';

/**
 * The preload source that replaces exports of already loadable modules.
 * @param {[string, string][]} patches Each module file and the JavaScript object
 *   literal whose members replace its exports.
 * @returns {string}
 */
function preloadPatch(patches) {
	const lines = patches.map(([file, more]) => `patch(${JSON.stringify(file)}, ${more});`);
	return `const patch = (file, more) => {
	require(file);
	require.cache[file].exports = { ...require.cache[file].exports, ...more };
};
${lines.join('\n')}
`;
}

module.exports = { preloadPatch };
