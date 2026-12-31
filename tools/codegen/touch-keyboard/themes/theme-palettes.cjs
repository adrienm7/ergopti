// tools/codegen/touch-keyboard/themes/theme-palettes.cjs

/**
 * ==============================================================================
 * MODULE: The Palettes Of Others
 * DESCRIPTION:
 * The well-known palettes with a free license, with their notice, then the themes made of them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const { hosts } = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'core', 'text', 'data', 'identifiers.json'),
		'utf8'
	)
);

/** The palettes of others, each under a license that lets anybody use it, with its notice and its repository. */
const PALETTES = [
	{
		id: 'solarized',
		name: 'Solarized',
		by: '2011 Ethan Schoonover',
		license: 'MIT',
		home: 'altercation/solarized'
	},
	{
		id: 'nord',
		name: 'Nord',
		by: '2016-present Sven Greb',
		license: 'MIT',
		home: 'nordtheme/nord'
	},
	{
		id: 'dracula',
		name: 'Dracula',
		by: '2023 Dracula Theme',
		license: 'MIT',
		home: 'dracula/dracula-theme'
	},
	{
		id: 'gruvbox',
		name: 'Gruvbox',
		by: 'Pavel Pertsev (morhetz)',
		license: 'MIT',
		home: 'morhetz/gruvbox'
	},
	{
		id: 'catppuccin',
		name: 'Catppuccin',
		by: '2021 Catppuccin',
		license: 'MIT',
		home: 'catppuccin/catppuccin'
	},
	{
		id: 'rose_pine',
		name: 'Rosé Pine',
		by: '2023 Rosé Pine',
		license: 'MIT',
		home: 'rose-pine/rose-pine-theme'
	},
	{
		id: 'everforest',
		name: 'Everforest',
		by: '2019 sainnhe',
		license: 'MIT',
		home: 'sainnhe/everforest'
	},
	{
		id: 'kanagawa',
		name: 'Kanagawa',
		by: '2021 Tommaso Laurenzi',
		license: 'MIT',
		home: 'rebelot/kanagawa.nvim'
	},
	{
		id: 'one_dark',
		name: 'One Dark',
		by: '2016 GitHub Inc.',
		license: 'MIT',
		home: 'atom/one-dark-syntax'
	}
];

/** Their themes, written as those of our own colors. */
const BORROWED = [
	[
		'solarized_light',
		'Solarized, clair',
		'Solarized light',
		'palette',
		'#fdf6e3',
		'#eee8d5',
		'#fdf6e3',
		'#073642',
		'#1a6aa5',
		{ palette: 'solarized' }
	],
	[
		'solarized_dark',
		'Solarized, sombre',
		'Solarized dark',
		'palette',
		'#002b36',
		'#002b36',
		'#073642',
		'#eee8d5',
		'#5fb3ea',
		{ palette: 'solarized' }
	],
	[
		'nord',
		'Nord',
		'Nord',
		'palette',
		'#2e3440',
		'#2e3440',
		'#3b4252',
		'#eceff4',
		'#88c0d0',
		{ palette: 'nord' }
	],
	[
		'dracula',
		'Dracula',
		'Dracula',
		'palette',
		'#282a36',
		'#282a36',
		'#44475a',
		'#f8f8f2',
		'#d3b4fb',
		{ palette: 'dracula' }
	],
	[
		'gruvbox_light',
		'Gruvbox, clair',
		'Gruvbox light',
		'palette',
		'#fbf1c7',
		'#ebdbb2',
		'#fbf1c7',
		'#3c3836',
		'#8f3a00',
		{ palette: 'gruvbox' }
	],
	[
		'gruvbox_dark',
		'Gruvbox, sombre',
		'Gruvbox dark',
		'palette',
		'#282828',
		'#282828',
		'#3c3836',
		'#fbf1c7',
		'#fabd2f',
		{ palette: 'gruvbox' }
	],
	[
		'catppuccin_latte',
		'Catppuccin Latte',
		'Catppuccin Latte',
		'palette',
		'#eff1f5',
		'#dce0e8',
		'#eff1f5',
		'#36384a',
		'#7225c9',
		{ palette: 'catppuccin' }
	],
	[
		'catppuccin_mocha',
		'Catppuccin Mocha',
		'Catppuccin Mocha',
		'palette',
		'#1e1e2e',
		'#11111b',
		'#313244',
		'#e3e9fb',
		'#cba6f7',
		{ palette: 'catppuccin' }
	],
	[
		'rose_pine',
		'Rosé Pine',
		'Rosé Pine',
		'palette',
		'#191724',
		'#191724',
		'#26233a',
		'#e0def4',
		'#ebbcba',
		{ palette: 'rose_pine' }
	],
	[
		'rose_pine_dawn',
		'Rosé Pine Dawn',
		'Rosé Pine Dawn',
		'palette',
		'#faf4ed',
		'#f2e9e1',
		'#fffaf3',
		'#433d63',
		'#8f3f55',
		{ palette: 'rose_pine' }
	],
	[
		'everforest',
		'Everforest',
		'Everforest',
		'palette',
		'#2d353b',
		'#232a2e',
		'#3d484d',
		'#eee6d3',
		'#a7c080',
		{ palette: 'everforest' }
	],
	[
		'kanagawa',
		'Kanagawa',
		'Kanagawa',
		'palette',
		'#1f1f28',
		'#16161d',
		'#2a2a37',
		'#dcd7ba',
		'#7fb4ca',
		{ palette: 'kanagawa' }
	],
	[
		'one_dark',
		'One Dark',
		'One Dark',
		'palette',
		'#282c34',
		'#21252b',
		'#353b45',
		'#dfe3ea',
		'#61afef',
		{ palette: 'one_dark' }
	]
];

module.exports = {
	BORROWED,
	PALETTES: PALETTES.map((one) => ({ ...one, home: `https://${hosts.github}/${one.home}` }))
};
