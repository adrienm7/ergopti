// tools/test/test-windows-words-host-identity.cjs

/**
 * ==============================================================================
 * MODULE: Windows Words Host Identity Test
 * DESCRIPTION:
 * Pins the committed words host of the Windows driver (the resident Lua host of
 * the word engine, built beside the export host from the same pinned Lua) to
 * the sources it claims, or neither of its files is shipped
 * (lib/lua-host-identity.cjs).
 * ==============================================================================
 */

'use strict';

const { COMMITTED_SOURCES } = require('../build/build-lua-export-host.cjs');
const { checkLuaHost } = require('./lib/lua-host-identity.cjs');

checkLuaHost({
	name: 'words_host',
	source: COMMITTED_SOURCES.words,
	title: 'Windows words host',
	absent: 'Windows corrects nothing'
});
