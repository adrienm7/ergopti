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

const { BORROWED, PALETTES } = require('./theme-palettes.cjs');
const { PICTURES } = require('./theme-pictures.cjs');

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
	]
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

module.exports = { GROUPS, PALETTES, COLORS: [...COLORS, ...BORROWED], PICTURES, HUES };
