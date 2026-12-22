// tools/test/browser/app-windows-fixtures/pickers.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures — Pickers
 * DESCRIPTION:
 * The emulation picker and the hotstring palette (../app-windows-fixtures.cjs).
 * ==============================================================================
 */

'use strict';

module.exports = require('../../lib/app-window-host.cjs').bindHostGlobals({}, [
	{
		id: 'emulation_picker',
		bridge: 'emulation_picker_bridge',
		host: function (message) {
			if (message !== 'ready') return;
			window.receiveEmulationPicker({
				session: 'emulation-picker-1',
				choices: [
					{ id: 'ergopti', label: 'Ergopti', current: false },
					{ id: 'ergopti_plus', label: 'Ergopti+', current: true },
					{ id: 'bepo', label: 'BÉPO', current: false },
					{ id: 'ergol', label: 'Ergo‑L', current: false },
					{ id: 'qwerty_lafayette', label: 'QWERTY-Lafayette', current: false }
				]
			});
		},
		ready: '#choices li[aria-selected="true"]',
		states: [
			{
				name: 'searched',
				enter: (page) => page.fill('#search', 'bepo')
			},
			{
				name: 'no-match',
				enter: (page) => page.fill('#search', 'dvorak')
			}
		]
	},
	{
		id: 'hotstring_palette',
		bridge: 'hotstring_palette_bridge',
		host: function (message) {
			if (message !== 'ready') return;
			window.receiveHotstringPalette({
				session: 'hotstring-palette-1',
				entries: [
					{
						id: 'p1',
						trigger: ',sig',
						output: 'Best regards',
						category: 'personal',
						category_label: 'Personal',
						personal: true
					},
					{
						id: 's1',
						trigger: 'cv★',
						output: 'ça va',
						category: 'magickey',
						category_label: 'Magic key'
					},
					{
						id: 's2',
						trigger: 'eme★',
						output: 'ème',
						category: 'magickey',
						category_label: 'Magic key'
					}
				],
				categories: [
					{ id: 'magickey', label: 'Magic key' },
					{ id: 'personal', label: 'Personal' }
				],
				history: ['sig'],
				keys: { modifier: 'ctrl', modifier_label: 'Ctrl+' },
				clipboard: { concealed: true }
			});
		},
		ready: '#results li[aria-selected="true"]',
		states: [
			{
				name: 'searched',
				enter: (page) => page.fill('#search', 'eme')
			},
			{
				name: 'category-pills',
				enter: (page) => page.fill('#search', '#')
			},
			{
				name: 'no-match',
				enter: (page) => page.fill('#search', 'zzz')
			},
			{
				name: 'actions-of-a-result',
				enter: (page) => page.press('#search', 'ArrowRight')
			},
			{
				name: 'new-from-concealed-clipboard',
				enter: (page) => page.click('#btn-new')
			}
		]
	}
]);
