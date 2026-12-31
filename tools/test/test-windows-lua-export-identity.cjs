// tools/test/test-windows-lua-export-identity.cjs

/**
 * ==============================================================================
 * MODULE: Windows Lua Export Host Identity Test
 * DESCRIPTION:
 * Pins the committed export step host of the Windows layout editor window
 * (windows/vendor/ergopti_lua_export.exe and its identity JSON, built by
 * {tools.build}/windows/build_windows_lua_export.ps1) to the sources it claims, or
 * neither of its files is shipped (lib/lua-host-identity.cjs).
 * ==============================================================================
 */

'use strict';

const { HOST_SOURCE } = require('../build/linux/build-lua-export-host.cjs');
const { checkLuaHost } = require('./lib/lua-host-identity.cjs');

checkLuaHost({
	name: 'ergopti_lua_export',
	source: HOST_SOURCE,
	title: 'Windows Lua export host',
	absent: 'the editor keeps fengari'
});
