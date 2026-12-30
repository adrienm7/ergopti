// tools/test/lib/lua-host-use.cjs

/**
 * ==============================================================================
 * MODULE: Windows Lua Host Uses
 * DESCRIPTION:
 * The Lua host of the Windows driver (lua_host.c) reads what it is for in its
 * first argument. The two executables it replaces, committed until its own is,
 * each have one use and take no such argument.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

const ONE_USE = new Set(['ergopti_lua_export', 'words_host']);

/**
 * What a host's command line starts with.
 * @param {string} host The host's executable.
 * @param {'words'|'export'} use What it is asked for.
 * @returns {string[]} The use, or nothing for a host that has only one.
 */
function hostUse(host, use) {
	return ONE_USE.has(path.basename(host, '.exe')) ? [] : [use];
}

module.exports = { hostUse };
