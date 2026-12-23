import { writable } from 'svelte/store';
import { SITE_GEOMETRY } from '#lib/keyboard/siteGeometry.js';
export const versionsList = ['1.1', '2.0', '2.1', '2.2'].reverse();
export const latestVersion = versionsList[0];
export let version = writable(latestVersion); // Default value
// The layouts the Disposition Ergopti pages can draw, Ergopti first
// (maintainer, 2026-11-24); each reads its .keylayout (lib/keyboard/siteKeyboard.js).
export const layoutsList = Object.freeze([
	Object.freeze({ id: 'ergopti', label: 'Ergopti' }),
	Object.freeze({ id: 'bepo', label: 'Bépo' })
]);
export const layout = writable(layoutsList[0].id);

// The parsed layouts of the chosen layout and version (siteKeyboard.js loadLayoutModels).
export const layoutModels = writable();
export { DISCORD as discordLink } from '#lib/navigation.js';

export const presentation = writable({
	emplacement: 'keyboard_presentation',
	plus: 'no',
	type: SITE_GEOMETRY,
	layer: 'Visuel',
	color: 'yes'
});

export const presentation_plus = writable({
	emplacement: 'keyboard_presentation_plus',
	plus: 'yes',
	type: SITE_GEOMETRY,
	layer: 'Visuel',
	color: 'yes'
});

export const reference = writable({
	emplacement: 'keyboard_reference',
	plus: 'yes',
	type: 'ergodox',
	layer: 'Visuel',
	color: 'yes'
});

export const frequences = writable({
	emplacement: 'keyboard_frequences',
	plus: 'no',
	type: SITE_GEOMETRY,
	layer: 'Primary',
	color: 'freq'
});

export const roulements = writable({
	emplacement: 'keyboard_roulements',
	plus: 'no',
	type: SITE_GEOMETRY,
	layer: 'Visuel',
	color: 'no'
});

export const controle = writable({
	emplacement: 'keyboard_controle',
	plus: 'no',
	type: 'ergodox',
	layer: 'Ctrl',
	color: 'yes'
});

export const raccourcis_ergodox = writable({
	emplacement: 'keyboard_raccourcis_ergodox',
	plus: 'no',
	type: 'ergodox',
	layer: 'Ctrl',
	color: 'yes'
});

export const symboles = writable({
	emplacement: 'keyboard_symboles',
	plus: 'no',
	type: SITE_GEOMETRY,
	layer: 'AltGr',
	color: 'no'
});

// The home row of the presentation, the keys its text names (distance_doigts_touches.svelte).
export const rangee_milieu = writable({
	emplacement: 'keyboard_rangee_milieu',
	plus: 'no',
	type: SITE_GEOMETRY,
	layer: 'Visuel',
	color: 'ergopti'
});
