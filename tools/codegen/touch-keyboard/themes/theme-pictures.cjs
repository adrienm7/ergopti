// tools/codegen/touch-keyboard/themes/theme-pictures.cjs

/**
 * ==============================================================================
 * MODULE: The Themes Over A Picture
 * DESCRIPTION:
 * Which scene each one shows, with the seed it is drawn from and the colors of the keys over it.
 * ==============================================================================
 */

'use strict';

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

module.exports = { PICTURES };
