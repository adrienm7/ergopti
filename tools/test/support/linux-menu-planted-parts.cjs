// tools/test/support/linux-menu-planted-parts.cjs

/**
 * ==============================================================================
 * MODULE: Planted Linux Menu Parts
 * DESCRIPTION:
 * The small tray root and its parts that the wiring test composes and breaks.
 * ==============================================================================
 */

'use strict';

const { LINUX_MENU_ROOT: ROOT } = require('../../lib/menu/linux-menu-parts.cjs');

/** The path of a planted part. */
const at = (name) => `linux/menu/ui/builder/${name}.lua`;
/** Joins source lines, the last one ended. */
const lines = (...text) => `${text.join('\n')}\n`;
/** A fresh copy of the planted sources, by path. */
const planted = () => ({
	[ROOT]: lines(
		'-- the root',
		'local M = {}',
		'local Shared = require("core.shared")',
		'local LOG = "menu.ui.builder.builder"',
		'local _build_quit = require("menu.ui.builder.quit").build',
		'local _quit_row = require("menu.ui.builder.quit")._quit_row',
		'-- between',
		'local _build_reload = require("menu.ui.builder.reload").build',
		'function M.build()',
		'	return { _build_quit(), _quit_row(), _build_reload(Shared) }',
		'end',
		'return M'
	),
	[at('quit')]: lines(
		'-- quit',
		'local M = {}',
		'local Shared = require("core.shared")',
		'local Prompt = require("core.prompt")',
		'local ask = require("menu.ui.builder.dialogs").ask',
		'local LOG = "menu.ui.builder.quit"',
		'-- a row',
		'local function _quit_row()',
		'	return ask(Prompt)',
		'end',
		'local TITLE = "Quit"',
		'local COUNT = 12',
		'local function _build_quit()',
		'	return _quit_row(TITLE, Shared)',
		'end',
		'M.build = _build_quit',
		'M._quit_row = _quit_row',
		'return M'
	),
	[at('dialogs')]: lines(
		'local M = {}',
		'local Prompt = require("core.prompt")',
		'local LIMIT = 5',
		'local function ask(x)',
		'	return Prompt(x, LIMIT)',
		'end',
		'M.ask = ask',
		'return M'
	),
	[at('reload')]: lines(
		'local M = {}',
		'local ok, Clock = pcall(require, "core.clock")',
		'if not ok then Clock = nil end',
		'local ask = require("menu.ui.builder.dialogs").ask',
		'local function _build_reload(x)',
		'	return { x.M, ask(Clock) }',
		'end',
		'M.build = _build_reload',
		'return M'
	)
});

module.exports = { at, lines, planted };
