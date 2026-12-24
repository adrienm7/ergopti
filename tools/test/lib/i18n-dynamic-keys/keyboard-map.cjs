// tools/test/lib/i18n-dynamic-keys/keyboard-map.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Key Families
 * DESCRIPTION:
 * The run-time key families of « My keyboard »: its views, its kinds of
 * behaviour, its list's headings and its notes, read from the tables the page
 * itself loops over.
 * ==============================================================================
 */

'use strict';

const ctx = require('./context.cjs');

const PAGE = ctx.repoRel('lab.ui', 'keyboard_map') + '/';
const VIEW = PAGE + 'view.js';
const SCRIPT = PAGE + 'script.js';
const LIST = PAGE + 'list.js';
const views = () => ctx.literal(VIEW, 'VIEWS');

module.exports = [
	{
		prefix: 'keyboard_map.view.',
		files: [SCRIPT],
		source: 'VIEWS of view.js',
		keys: () => ctx.keysOf('keyboard_map.view.', views())
	},
	{
		prefix: 'keyboard_map.note.',
		files: [SCRIPT],
		source: 'VIEWS of view.js, but the layers, whose note depends on the layer',
		keys: () =>
			ctx.keysOf(
				'keyboard_map.note.',
				views().filter((view) => view !== 'layers')
			)
	},
	{
		prefix: 'keyboard_map.kind.',
		files: [SCRIPT, PAGE + 'board.js'],
		source: 'KINDS of view.js',
		keys: () => ctx.keysOf('keyboard_map.kind.', ctx.literal(VIEW, 'KINDS'))
	},
	{
		prefix: 'keyboard_map.family.',
		files: [LIST],
		source: 'FAMILIES of list.js, but the ones HEADINGS gives another text',
		keys: () => {
			const worded = Object.keys(ctx.literal(LIST, 'HEADINGS'));
			return ctx.keysOf(
				'keyboard_map.family.',
				ctx.literal(LIST, 'FAMILIES').filter((family) => !worded.includes(family))
			);
		}
	},
	{
		prefix: 'shortcut_sequences.editor.scope.',
		files: [PAGE + 'words.js'],
		source: 'SCOPES of model.js',
		keys: () =>
			ctx.keysOf('shortcut_sequences.editor.scope.', ctx.literal(PAGE + 'model.js', 'SCOPES'))
	}
];
