// tools/codegen/touch-keyboard/themes/theme-designs.cjs

/**
 * ==============================================================================
 * MODULE: The Designs Of The Themes
 * DESCRIPTION:
 * What each ready-made theme is: its names, its group and the colors a person would
 * choose. build-themes.cjs draws the pictures and writes what the applications read.
 *
 * FEATURES & RATIONALE:
 * 1. An id is kept for ever: it is stored on the phone of whoever wears the theme.
 * 2. A picture has its own seed, so that a new one moves nothing in the others.
 * ==============================================================================
 */

'use strict';

/** The groups in the order they are shown: id, French, English. */
const GROUPS = [
	['ergoptia', 'Ergoptia', 'Ergoptia'],
	['light', 'Clairs', 'Light'],
	['deep', 'Sombres', 'Dark'],
	['black', 'Noirs, pour les écrans AMOLED', 'Black, for AMOLED screens'],
	['contrast', 'Très contrastés', 'High contrast'],
	['minimal', 'Sans contour', 'Without key borders'],
	['adaptive', 'De jour et de nuit', 'By day and by night'],
	['single', 'Une seule couleur', 'One color'],
	['gradient', 'Dégradés et formes', 'Gradients and shapes'],
	['material', 'Matières', 'Materials'],
	['nature', 'Nature', 'Nature'],
	['sky', 'Ciel', 'Sky'],
	['season', 'Saisons', 'Seasons'],
	['feast', 'Fêtes', 'Feasts'],
	['sport', 'Sports', 'Sports'],
	['retro', 'Rétro', 'Retro'],
	['palette', 'Palettes connues', 'Well-known palettes']
];

/** The palettes of others, each under a license that lets anybody use it, with its notice. */
const PALETTES = [
	{
		id: 'solarized',
		name: 'Solarized',
		by: '2011 Ethan Schoonover',
		license: 'MIT',
		home: 'https://github.com/altercation/solarized'
	},
	{
		id: 'nord',
		name: 'Nord',
		by: '2016-present Sven Greb',
		license: 'MIT',
		home: 'https://github.com/nordtheme/nord'
	},
	{
		id: 'dracula',
		name: 'Dracula',
		by: '2023 Dracula Theme',
		license: 'MIT',
		home: 'https://github.com/dracula/dracula-theme'
	},
	{
		id: 'gruvbox',
		name: 'Gruvbox',
		by: 'Pavel Pertsev (morhetz)',
		license: 'MIT',
		home: 'https://github.com/morhetz/gruvbox'
	},
	{
		id: 'catppuccin',
		name: 'Catppuccin',
		by: '2021 Catppuccin',
		license: 'MIT',
		home: 'https://github.com/catppuccin/catppuccin'
	},
	{
		id: 'rose_pine',
		name: 'Rosé Pine',
		by: '2023 Rosé Pine',
		license: 'MIT',
		home: 'https://github.com/rose-pine/rose-pine-theme'
	},
	{
		id: 'everforest',
		name: 'Everforest',
		by: '2019 sainnhe',
		license: 'MIT',
		home: 'https://github.com/sainnhe/everforest'
	},
	{
		id: 'kanagawa',
		name: 'Kanagawa',
		by: '2021 Tommaso Laurenzi',
		license: 'MIT',
		home: 'https://github.com/rebelot/kanagawa.nvim'
	},
	{
		id: 'one_dark',
		name: 'One Dark',
		by: '2016 GitHub Inc.',
		license: 'MIT',
		home: 'https://github.com/atom/one-dark-syntax'
	}
];

/** Themes of colors alone: id, French, English, group, top, back, key, ink, accent, more. */
const COLORS = [
	[
		'ergopti_day',
		'Ergopti, jour',
		'Ergopti, day',
		'ergoptia',
		'#f4f9ff',
		'#dbe9f8',
		'#ffffff',
		'#14171a',
		'#0f5fae'
	],
	['paper', 'Papier', 'Paper', 'light', '#faf5ea', '#ece2cf', '#fffdf8', '#2b2118', '#8f3f17'],
	['mist', 'Brume', 'Mist', 'light', '#f0f4f7', '#d5dfe7', '#ffffff', '#17222b', '#2f5f80'],
	[
		'cherry',
		'Cerisier',
		'Cherry tree',
		'light',
		'#fef3f6',
		'#f5d3dd',
		'#fffbfc',
		'#331722',
		'#a12a55'
	],
	['mint', 'Menthe', 'Mint', 'light', '#eefaf4', '#cbe8da', '#fbfffd', '#10281e', '#12694a'],
	['lemon', 'Citron', 'Lemon', 'light', '#fffae3', '#f6e8a6', '#fffef7', '#2b2406', '#725400'],
	['lilac', 'Lilas', 'Lilac', 'light', '#f6f2fe', '#ddd3f4', '#fefdff', '#221737', '#5b39a8'],
	['dune', 'Dune', 'Dune', 'light', '#fbf2e4', '#ead4b7', '#fffaf3', '#2e1e10', '#8c421c'],
	[
		'ergopti_night',
		'Ergopti, nuit',
		'Ergopti, night',
		'ergoptia',
		'#15324d',
		'#0c1927',
		'#203d59',
		'#f3f8fd',
		'#6cb6ff'
	],
	['slate', 'Ardoise', 'Slate', 'deep', '#29313a', '#1a1f25', '#353f4a', '#f2f5f7', '#8fc1e3'],
	['forest', 'Forêt', 'Forest', 'deep', '#1d3e2d', '#0e1d15', '#28493a', '#eff7f1', '#8fd6a8'],
	['ocean', 'Océan', 'Ocean', 'deep', '#0d485c', '#05202c', '#164f62', '#ecf9fc', '#5fd4e6'],
	['dusk', 'Crépuscule', 'Dusk', 'deep', '#5b2b51', '#261433', '#573160', '#fdf1f6', '#ffb08a'],
	['ember', 'Braise', 'Embers', 'deep', '#501f14', '#1c0e0b', '#4e2b22', '#fff3ec', '#ff9a5c'],
	['plum', 'Prune', 'Plum', 'deep', '#3d2150', '#1e1028', '#472b59', '#faf1fe', '#e3a8ff'],
	['coffee', 'Café', 'Coffee', 'deep', '#392b21', '#1c1612', '#46372d', '#faf4ee', '#e3b98a'],
	[
		'aurora',
		'Aurore boréale',
		'Polar lights',
		'deep',
		'#0f4e4c',
		'#0b1330',
		'#1e3b5b',
		'#eefbfa',
		'#7cf0c0'
	],
	[
		'black_blue',
		'Noir et bleu',
		'Black and blue',
		'black',
		'#000000',
		'#000000',
		'#171a1e',
		'#f4f6f8',
		'#6cb6ff'
	],
	[
		'black_green',
		'Noir et vert',
		'Black and green',
		'black',
		'#000000',
		'#000000',
		'#121b16',
		'#f0f8f3',
		'#5fe39b'
	],
	[
		'black_amber',
		'Noir et ambre',
		'Black and amber',
		'black',
		'#000000',
		'#000000',
		'#1c170f',
		'#fbf6ec',
		'#ffc46b'
	],
	[
		'black_rose',
		'Noir et rose',
		'Black and pink',
		'black',
		'#000000',
		'#000000',
		'#1d1217',
		'#fdf2f6',
		'#ff9dbb'
	],
	[
		'contrast_dark',
		'Contraste, sombre',
		'Contrast, dark',
		'contrast',
		'#000000',
		'#000000',
		'#0b0b0b',
		'#ffffff',
		'#ffe600',
		{ strong: true }
	],
	[
		'contrast_light',
		'Contraste, clair',
		'Contrast, light',
		'contrast',
		'#ffffff',
		'#ffffff',
		'#ffffff',
		'#000000',
		'#003a8c',
		{ strong: true }
	],
	[
		'contrast_yellow',
		'Contraste, jaune sur noir',
		'Contrast, yellow on black',
		'contrast',
		'#000000',
		'#000000',
		'#0b0b0b',
		'#ffee32',
		'#7fe9ff',
		{ strong: true }
	],
	['neon', 'Néon', 'Neon', 'gradient', '#5c1b70', '#160d36', '#2c1d60', '#fdf3ff', '#ff7ad9'],
	[
		'handheld',
		'Console de poche',
		'Handheld console',
		'retro',
		'#d3dcb4',
		'#a9b886',
		'#e4ebcb',
		'#1b2a10',
		'#3d5216'
	],
	[
		'terminal',
		'Terminal',
		'Terminal',
		'retro',
		'#061006',
		'#020502',
		'#0e1c0f',
		'#8dffa6',
		'#ffd166'
	],
	[
		'marshmallow',
		'Guimauve',
		'Marshmallow',
		'gradient',
		'#ffdcec',
		'#d3e4ff',
		'#ffffff',
		'#2b1a35',
		'#7a3fae'
	],
	[
		'sunset',
		'Soleil couchant',
		'Sunset',
		'gradient',
		'#ffdfb3',
		'#f6b3ab',
		'#fff8f1',
		'#36181a',
		'#972f36'
	],
	[
		'galaxy',
		'Galaxie',
		'Galaxy',
		'gradient',
		'#2b1e66',
		'#05060f',
		'#241f4a',
		'#f4f2ff',
		'#a7b8ff'
	],
	[
		'minimal_white',
		'Page blanche',
		'Blank page',
		'minimal',
		'#ffffff',
		'#ffffff',
		'#ffffff',
		'#17191c',
		'#0f5fae',
		{ wears: ['look=bare'] }
	],
	[
		'minimal_sand',
		'Sable nu',
		'Bare sand',
		'minimal',
		'#f3ece0',
		'#f3ece0',
		'#f3ece0',
		'#2b2216',
		'#87440f',
		{ wears: ['look=bare'] }
	],
	[
		'minimal_sage',
		'Sauge nue',
		'Bare sage',
		'minimal',
		'#e1ebe1',
		'#e1ebe1',
		'#e1ebe1',
		'#17271b',
		'#24603a',
		{ wears: ['look=bare'] }
	],
	[
		'minimal_ink',
		'Encre',
		'Ink',
		'minimal',
		'#15181c',
		'#15181c',
		'#15181c',
		'#f2f4f6',
		'#8fc1e3',
		{ wears: ['look=bare'] }
	],
	[
		'minimal_night',
		'Nuit nue',
		'Bare night',
		'minimal',
		'#101b30',
		'#101b30',
		'#101b30',
		'#eef4fd',
		'#8ab8ff',
		{ wears: ['look=bare'] }
	],
	[
		'minimal_black',
		'Noir nu',
		'Bare black',
		'minimal',
		'#000000',
		'#000000',
		'#000000',
		'#f4f4f4',
		'#7fd8c8',
		{ wears: ['look=bare'] }
	],
	[
		'auto_ergoptia',
		'Ergoptia, jour et nuit',
		'Ergoptia, day and night',
		'adaptive',
		'#f4f9ff',
		'#dbe9f8',
		'#ffffff',
		'#14171a',
		'#0f5fae',
		{ night: 'ergopti_night' }
	],
	[
		'auto_paper',
		'Papier et café',
		'Paper and coffee',
		'adaptive',
		'#faf5ea',
		'#ece2cf',
		'#fffdf8',
		'#2b2118',
		'#8f3f17',
		{ night: 'coffee' }
	],
	[
		'auto_mint',
		'Menthe et forêt',
		'Mint and forest',
		'adaptive',
		'#eefaf4',
		'#cbe8da',
		'#fbfffd',
		'#10281e',
		'#12694a',
		{ night: 'forest' }
	],
	[
		'auto_lilac',
		'Lilas et prune',
		'Lilac and plum',
		'adaptive',
		'#f6f2fe',
		'#ddd3f4',
		'#fefdff',
		'#221737',
		'#5b39a8',
		{ night: 'plum' }
	],
	[
		'auto_sea',
		'Vagues et fond marin',
		'Waves and deep sea',
		'adaptive',
		'#d6eef3',
		'#a8d4e0',
		'#ffffff',
		'#0b2a3a',
		'#0c5f86',
		{ scene: 'waves', night: 'abyss' }
	],
	[
		'auto_sky',
		'Petit matin et Voie lactée',
		'Early morning and Milky Way',
		'adaptive',
		'#dfe6f5',
		'#f8e4da',
		'#ffffff',
		'#2a2136',
		'#8a3f6b',
		{ scene: 'dawn', night: 'stars' }
	],
	[
		'auto_forest',
		'Brume et jungle',
		'Mist and jungle',
		'adaptive',
		'#dfeee4',
		'#b5d2c0',
		'#fbfffc',
		'#0c2a1e',
		'#1a6446',
		{ scene: 'forest', night: 'jungle' }
	],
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

/** Themes over a picture: scene, seed, French, English, group, key, ink, accent, more. */
const PICTURES = [
	[
		'stars',
		7,
		'Voie lactée',
		'Milky Way',
		'sky',
		'#141c3f',
		'#f4f6ff',
		'#9fb8ff',
		{ effect: 'twinkle' }
	],
	['aurora', 38, 'Aurore du nord', 'Northern lights', 'sky', '#0c2b38', '#effcf8', '#7cf0c0'],
	[
		'planets',
		69,
		'Planètes',
		'Planets',
		'sky',
		'#22194a',
		'#f8f2ff',
		'#ffc98a',
		{ effect: 'twinkle' }
	],
	['moonlit', 100, 'Clair de lune', 'Moonlight', 'sky', '#1b2b55', '#f4f7ff', '#ffe9a8'],
	['sunset', 131, 'Soleil sur la mer', 'Sun over the sea', 'sky', '#3a1f4f', '#fff3ec', '#ffc078'],
	['dawn', 162, 'Petit matin', 'Early morning', 'sky', '#ffffff', '#2a2136', '#8a3f6b'],
	[
		'meteors',
		193,
		'Étoiles filantes',
		'Shooting stars',
		'sky',
		'#10234a',
		'#f2f7ff',
		'#a8d0ff',
		{ effect: 'twinkle' }
	],
	['eclipse', 224, 'Éclipse', 'Eclipse', 'sky', '#191021', '#fff4e6', '#ffb46b'],
	['waves', 255, 'Vagues', 'Waves', 'nature', '#ffffff', '#0b2a3a', '#0c5f86'],
	[
		'abyss',
		286,
		'Fond marin',
		'Deep sea',
		'nature',
		'#07355c',
		'#effaff',
		'#ffb8e6',
		{ effect: 'rise' }
	],
	[
		'mountains',
		317,
		'Montagnes bleues',
		'Blue mountains',
		'nature',
		'#ffffff',
		'#14263a',
		'#8f4a1c'
	],
	['forest', 348, 'Forêt dans la brume', 'Misty forest', 'nature', '#fbfffc', '#0c2a1e', '#1a6446'],
	['dunes', 379, 'Dunes', 'Dunes', 'nature', '#fffaf0', '#33190a', '#8c3c10'],
	['jungle', 441, 'Jungle', 'Jungle', 'nature', '#0b3a2c', '#effcf5', '#8ff0b8'],
	['meadow', 472, 'Champ de fleurs', 'Flower meadow', 'nature', '#ffffff', '#13290f', '#a3241f'],
	['lavender', 503, 'Lavande', 'Lavender', 'nature', '#fdfbff', '#24163f', '#5c35a0'],
	['peonies', 534, 'Pivoines', 'Peonies', 'nature', '#3d1828', '#fff2f5', '#ffb0c4'],
	['feathers', 565, 'Plumes', 'Feathers', 'nature', '#ffffff', '#1c2536', '#3f5690'],
	['bamboo', 658, 'Bambous', 'Bamboo', 'nature', '#fdfff9', '#16300f', '#2c6a24'],
	[
		'rain',
		627,
		'Pluie sur la vitre',
		'Rain on the window',
		'nature',
		'#263747',
		'#f3f8fb',
		'#ffd08a',
		{ effect: 'fall' }
	],
	['lake', 689, 'Lac au crépuscule', 'Lake at dusk', 'nature', '#33305f', '#fdf4f6', '#ffcfa8'],
	[
		'sakura',
		410,
		'Cerisiers en fleurs',
		'Cherry blossom',
		'season',
		'#fffdfd',
		'#3a1522',
		'#a5274f',
		{ effect: 'petals' }
	],
	['beach', 1526, 'Plage d’été', 'Summer beach', 'season', '#ffffff', '#0c2d3a', '#0b6282'],
	[
		'autumn',
		596,
		'Feuilles d’automne',
		'Autumn leaves',
		'season',
		'#fffaf1',
		'#35190a',
		'#95360f',
		{ effect: 'leaves' }
	],
	[
		'snow',
		1154,
		'Sous la neige',
		'Under the snow',
		'season',
		'#ffffff',
		'#13263f',
		'#1f5590',
		{ effect: 'snow' }
	],
	['frost', 1185, 'Givre', 'Frost', 'season', '#ffffff', '#12283d', '#1d5c8c', { effect: 'snow' }],
	[
		'christmas',
		1123,
		'Noël',
		'Christmas',
		'feast',
		'#0f3d2e',
		'#f6fff9',
		'#ffd27a',
		{ effect: 'snow', season: '12-01..12-26' }
	],
	[
		'fireworks',
		1216,
		'Nouvel an',
		'New Year',
		'feast',
		'#16163f',
		'#f7f5ff',
		'#ffd27a',
		{ effect: 'sparks', season: '12-31..01-02' }
	],
	[
		'lanterns',
		1247,
		'Nouvel an lunaire',
		'Lunar New Year',
		'feast',
		'#7d0f15',
		'#fff6e6',
		'#ffd98a'
	],
	['eid', 1278, 'Aïd', 'Eid', 'feast', '#103052', '#fff8ea', '#ffd98a', { effect: 'twinkle' }],
	[
		'diwali',
		1309,
		'Diwali',
		'Diwali',
		'feast',
		'#43174c',
		'#fff5ea',
		'#ffc46b',
		{ effect: 'sparks' }
	],
	['hanukkah', 1340, 'Hanoucca', 'Hanukkah', 'feast', '#153766', '#f7faff', '#ffd98a'],
	[
		'halloween',
		1371,
		'Halloween',
		'Halloween',
		'feast',
		'#2b1540',
		'#fff3e6',
		'#ffa85c',
		{ season: '10-25..10-31' }
	],
	['easter', 1402, 'Pâques', 'Easter', 'feast', '#ffffff', '#1f2b14', '#8a3358'],
	[
		'hearts',
		1433,
		'Saint-Valentin',
		'Valentine’s Day',
		'feast',
		'#ffffff',
		'#3b0f1e',
		'#a81b46',
		{ season: '02-14..02-14' }
	],
	['holi', 1464, 'Holi', 'Holi', 'feast', '#ffffff', '#2a1733', '#8a1f8f'],
	[
		'carnival',
		1495,
		'Carnaval',
		'Carnival',
		'feast',
		'#3b1f70',
		'#fcf5ff',
		'#ffdc5c',
		{ effect: 'confetti' }
	],
	[
		'midautumn',
		1557,
		'Fête de la mi-automne',
		'Mid-Autumn Festival',
		'feast',
		'#1a355e',
		'#fdf9ec',
		'#ffc56b'
	],
	[
		'pitch',
		1588,
		'Terrain de football',
		'Football pitch',
		'sport',
		'#114a22',
		'#f3fff5',
		'#d9ff8a'
	],
	[
		'court',
		1619,
		'Parquet de basket',
		'Basketball court',
		'sport',
		'#fff9f1',
		'#351a08',
		'#8f2a1c'
	],
	['clay', 1650, 'Terre battue', 'Clay court', 'sport', '#fff8f3', '#3a170a', '#8f3512'],
	['track', 1681, 'Piste d’athlétisme', 'Running track', 'sport', '#6e1a10', '#fff5f0', '#ffd9a8'],
	['lanes', 1712, 'Piscine', 'Swimming pool', 'sport', '#ffffff', '#06293d', '#0a5b87'],
	['slope', 1743, 'Piste de ski', 'Ski slope', 'sport', '#ffffff', '#10263d', '#b02222'],
	['climb', 1774, 'Mur d’escalade', 'Climbing wall', 'sport', '#2f3844', '#f7f9fb', '#ffd06b'],
	['carbon', 720, 'Carbone', 'Carbon', 'material', '#1d2125', '#f4f6f7', '#7fd0ff'],
	['wood', 751, 'Bois', 'Wood', 'material', '#fff8ec', '#331a08', '#87400f'],
	[
		'paper',
		782,
		'Papier déchiré',
		'Torn paper',
		'material',
		'#fffdf8',
		'#2e2412',
		'#87440f',
		{ wears: ['font=serif'] }
	],
	['glass', 813, 'Verre', 'Glass', 'material', '#ffffff', '#1d1a3d', '#5a2f9c'],
	[
		'bubbles',
		844,
		'Bulles de savon',
		'Soap bubbles',
		'material',
		'#ffffff',
		'#1c2440',
		'#4a46a8',
		{ effect: 'rise' }
	],
	['steel', 875, 'Acier brossé', 'Brushed steel', 'material', '#ffffff', '#171c21', '#1c568a'],
	['gold', 906, 'Or', 'Gold', 'material', '#33240a', '#fff7e0', '#ffd876'],
	['linen', 937, 'Lin', 'Linen', 'material', '#fffdf8', '#2d2517', '#7c4a17'],
	['denim', 968, 'Jean', 'Denim', 'material', '#1c3458', '#f3f7fd', '#ffc07a'],
	['knit', 999, 'Tricot', 'Knitting', 'material', '#5a1620', '#fff5ee', '#ffd9b0'],
	['marble', 1030, 'Marbre', 'Marble', 'material', '#ffffff', '#1a1e25', '#7a5510'],
	['leather', 1061, 'Cuir', 'Leather', 'material', '#3b2012', '#fff5ea', '#ffcb8f'],
	['slate', 1092, 'Pierre d’ardoise', 'Slate stone', 'material', '#2a323a', '#f3f7fa', '#9fd0ee'],
	['synthwave', 1805, 'Néon 1985', 'Neon 1985', 'retro', '#2a0f4d', '#fdf2ff', '#ff9ae0'],
	[
		'pixels',
		1836,
		'Pixels au crépuscule',
		'Pixels at dusk',
		'retro',
		'#2d2558',
		'#fbf4ff',
		'#ffd98a',
		{ wears: ['font=monospace', 'round=0'] }
	],
	[
		'arcade',
		1867,
		'Salle d’arcade',
		'Arcade',
		'retro',
		'#14143a',
		'#f2f4ff',
		'#6de8ff',
		{ wears: ['font=monospace', 'round=0'] }
	],
	['circuit', 1898, 'Circuit imprimé', 'Circuit board', 'retro', '#0a3b30', '#effdf7', '#ffd876'],
	[
		'phosphor',
		1929,
		'Écran vert',
		'Green screen',
		'retro',
		'#04200f',
		'#a6ffc4',
		'#ffe08a',
		{ wears: ['font=monospace', 'round=2', 'soundSet=click'] }
	],
	[
		'typewriter',
		1960,
		'Machine à écrire',
		'Typewriter',
		'retro',
		'#2b2824',
		'#fbf6ea',
		'#ffb59c',
		{ wears: ['font=serif', 'round=30', 'soundSet=typewriter'] }
	],
	[
		'cassette',
		1991,
		'Bandes des années 70',
		'Seventies stripes',
		'retro',
		'#fff8e8',
		'#32150c',
		'#93300f'
	],
	[
		'aqua',
		2022,
		'Eau et verre, 2000',
		'Water and glass, 2000',
		'retro',
		'#ffffff',
		'#0c2742',
		'#0f5c9e'
	],
	['mesh_peach', 2053, 'Pêche', 'Peach', 'gradient', '#ffffff', '#3a1620', '#a32c48'],
	['mesh_sea', 2084, 'Lagon', 'Lagoon', 'gradient', '#083a5c', '#effcff', '#7ff0e0'],
	['mesh_dusk', 2115, 'Crépuscule doux', 'Soft dusk', 'gradient', '#321a58', '#fdf3ff', '#ffb79a'],
	['mesh_lime', 2146, 'Citron vert', 'Lime', 'gradient', '#ffffff', '#14290f', '#27662c'],
	['mesh_candy', 2177, 'Barbe à papa', 'Cotton candy', 'gradient', '#ffffff', '#271c40', '#6a35a0'],
	['mesh_lava', 2208, 'Lave', 'Lava', 'gradient', '#2c0810', '#fff4ea', '#ffc04d'],
	['topo', 2239, 'Courbes de niveau', 'Contour lines', 'gradient', '#1b3437', '#effaf7', '#8fe8cc'],
	['facets', 2270, 'Facettes', 'Facets', 'gradient', '#23327a', '#f3f6ff', '#9fe0ff'],
	['terrazzo', 2301, 'Terrazzo', 'Terrazzo', 'gradient', '#ffffff', '#26212b', '#9a3b22'],
	['waves_paper', 2332, 'Papier découpé', 'Paper cut', 'gradient', '#fffaf5', '#38142a', '#93304e'],
	[
		'magic',
		2363,
		'Touche magique',
		'Magic key',
		'ergoptia',
		'#143354',
		'#f3f9ff',
		'#8cc6ff',
		{ effect: 'twinkle' }
	],
	['keycaps', 2394, 'Touches', 'Keycaps', 'ergoptia', '#ffffff', '#0f2236', '#0f5fae'],
	['ribbon', 2425, 'Rubans', 'Ribbons', 'ergoptia', '#122c47', '#f3f9ff', '#ff9d85']
];

/** One color from the darkest to the lightest: id, French, English, hue in degrees (nothing: a gray). */
const HUES = [
	['red', 'Rouge', 'Red', 2],
	['orange', 'Orange', 'Orange', 24],
	['honey', 'Miel', 'Honey', 42],
	['olive', 'Olive', 'Olive', 74],
	['grass', 'Herbe', 'Grass', 125],
	['emerald', 'Émeraude', 'Emerald', 158],
	['teal', 'Canard', 'Teal', 184],
	['azure', 'Azur', 'Azure', 206],
	['indigo', 'Indigo', 'Indigo', 232],
	['purple', 'Pourpre', 'Purple', 276],
	['fuchsia', 'Fuchsia', 'Fuchsia', 312],
	['gray', 'Gris', 'Gray', null]
];

module.exports = { GROUPS, PALETTES, COLORS, PICTURES, HUES };
