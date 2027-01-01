// tools/test/mutation/tools/build/lib/ios-shared-data.js

/**
 * ==============================================================================
 * MODULE: Shared Data Of A Small iOS Build
 * DESCRIPTION:
 * The files both phones share, each with the least that make-resources.mjs reads.
 * ==============================================================================
 */

/** One entry of a list. */
export const choice = (id, name = id) => ({ id, name });
/** What only Android has. */
export const GRAY = { platforms: ['android'], unavailable: 'grey', reason_key: 'why' };
/** Each file, by its name without .json. */
export const SHARED = {
	look: { accents: ['blue'], sets: ['flat'], themes: [choice('dark'), choice('light')] },
	shapes: { last: 'cut,copy' },
	arrangements: {
		...{ actions: [choice('enter', 'Entrée'), choice('droid')], androidOnly: ['droid'] },
		...{ bottom: ['enter'], rows: { compact: 'enter,space' } }
	},
	gestures: {
		moves: [
			{ id: 'tap', name: 'Toucher', two: 'copy' },
			{ id: 'up', name: 'Haut', two: 'text' }
		],
		actions: [choice('none', 'Nothing'), choice('copy', 'Copier'), choice('text'), choice('droid')],
		androidOnly: ['droid'],
		layers: [{ id: 'enter', shift: 'copy', alt: 'none' }]
	},
	'settings/choices': { sizes: [choice('big'), choice('small')] },
	'settings/profiles': {
		profiles: [
			{ id: 'plain', name: 'Plain', help: 'As it was', set: ['sound=false', 'height*=7'] },
			{ id: 'own', name: 'Own', help: 'Of the phone', set: ['theme=light'] }
		]
	},
	hotstrings: { families: [choice('dates')] },
	themes: { groups: [choice('calm')], ready: [choice('night')] },
	typing: { accents: { e: 'éè' } },
	morse: { _comment: 'why', figures: { drawn: 1 }, codes: { a: '.-' } },
	emoji: { usual: 'a' },
	mail: { most: 1 },
	texts: { settings: { missing: '{name}, not on {system}' } },
	situations: {
		...{ limit: { steady: 2 }, drawing: { high: 5 }, table: 'phone.situations', mark: '@' },
		situations: [{ id: 'narrow', name: 'Narrow' }],
		...{ usual: {}, pages: ['main'] }
	},
	'settings/pages': {
		menu: [{ id: 'main', title: 'One', help: 'What it holds', pages: [] }],
		pages: {
			main: [
				{
					id: 'part',
					title: 'Part',
					rows: [
						{ id: 'sound', type: 'switch', default: true, label: 'Sound', when: { id: 'gone' } },
						{
							id: 'theme',
							type: 'choice',
							default: 'dark',
							label: 'Theme',
							choices: 'look.themes'
						},
						{ type: 'slot', slot: 'preview', label: 'Preview' },
						{ id: 'phone', type: 'switch', default: false, label: 'Phone', ...GRAY },
						{
							...{ id: 'wideFrom', type: 'slider', label: 'Wide', default: 5 },
							...{ min: 3, max: 8, step: 1 }
						},
						{ type: 'slot', slot: 'place', label: 'Place' }
					]
				}
			]
		}
	}
};
