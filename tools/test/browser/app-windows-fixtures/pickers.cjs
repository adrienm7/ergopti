// tools/test/browser/app-windows-fixtures/pickers.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures — Palette, Clipboard History and Sequence Editor
 * DESCRIPTION:
 * The hotstring palette, the clipboard history and the shortcut sequence editor (../app-windows-fixtures.cjs).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { abs } = require('#paths');

// The clipboard history's page reads its rules from the host's first state.
const CLIPBOARD_RULES = JSON.parse(
	fs.readFileSync(abs('clipboard.package', 'catalog', 'common', 'clipboard.json'), 'utf8')
);

module.exports = require('../../lib/app-window-host.cjs').bindHostGlobals({ CLIPBOARD_RULES }, [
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
	},
	{
		id: 'clipboard_history',
		bridge: 'clipboard_history_bridge',
		host: function (message) {
			// Midday of one day, so no row changes its name between two scans.
			const now = new Date(2026, 11, 27, 12, 0).getTime();
			const clip = (id, minutes, text, more) =>
				Object.assign(
					{
						id,
						at: now - minutes * 60000,
						pinned: false,
						name: '',
						group: '',
						rank: 0,
						sensitive: false,
						app: 'browser',
						label: 'Browser',
						length: text.length,
						text
					},
					more
				);
			if (message === 'ready') {
				window.receiveClipboardHistory({
					session: 'clipboard_history-1',
					rules: CLIPBOARD_RULES,
					clips: [
						clip(1, 2, 'See https://example.com/a?utm_source=mail&id=7 or write to me@example.com'),
						clip(2, 5, 'https://example.com/article?utm_source=mail&id=42'),
						clip(3, 8, 'A quiet evening\nby the sea', { app: 'notes', label: 'Notes' }),
						clip(4, 30, 'hunter2-secret', { sensitive: true }),
						clip(5, 60, 'Best regards', { pinned: true, name: 'Signature' }),
						clip(6, 90, '482913'),
						clip(7, 200, '#336699', { app: 'draw', label: 'Drawing' }),
						clip(8, 2000, '', { length: 0, picture: { mime: 'image/png', bytes: 48210 } })
					],
					usage: { count: 8, letters: 214, pictures: 1, bytes: 48210, stored: true },
					clean: false,
					undo: 1,
					keys: { modifier: 'ctrl', modifier_label: 'Ctrl+' }
				});
			} else if (message.action === 'picture') {
				window.receiveClipboardHistory({
					session: message.session,
					picture: {
						id: message.id,
						url: 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='
					}
				});
			}
		},
		ready: '#copies li.active',
		states: [
			{
				name: 'searched',
				enter: (page) => page.fill('#search', 'sea')
			},
			{
				name: 'no-match',
				enter: (page) => page.fill('#search', 'zzz')
			},
			{
				name: 'sensitive',
				enter: (page) => page.click('#copy-4')
			},
			{
				name: 'picture',
				enter: (page) => page.click('#copy-8')
			},
			{
				name: 'together',
				enter: async (page) => {
					await page.press('#search', 'Shift+Enter');
					await page.press('#search', 'ArrowDown');
					await page.press('#search', 'Shift+Enter');
				}
			},
			{
				name: 'forget-question',
				enter: (page) => page.click('#forget')
			}
		]
	},
	{
		id: 'shortcut_sequences_editor',
		bridge: 'shortcut_sequences_bridge',
		host: function (message) {
			if (message !== 'ready') return;
			window.receiveShortcutSequences({
				session: 'shortcut-sequences-1',
				platform: 'linux',
				bindings: [
					{
						trigger: 'seq-primary_k-w-v',
						action: 'a',
						label: 'Split the window',
						swallow: false,
						scope: 'only',
						apps: ['code'],
						shipped: false,
						changed: true
					},
					{
						trigger: 'double-primary_k',
						action: 'b',
						label: 'Select the line',
						swallow: false,
						scope: 'all',
						apps: [],
						shipped: false,
						changed: true
					},
					{
						trigger: 'double-shift',
						action: 'hotstring_palette',
						label: 'Search hotstrings',
						swallow: false,
						scope: 'all',
						apps: [],
						shipped: true,
						changed: false
					},
					{
						trigger: 'release-left_ctrl-left_shift',
						action: 'hotstring_palette',
						label: 'Search hotstrings',
						swallow: false,
						scope: 'all',
						apps: [],
						shipped: true,
						changed: false
					}
				],
				slots: ['primary_m'],
				claimed: [{ role: 'shift', key: 'left_shift', label: 'Copy' }],
				free_roles: ['alt', 'meta', 'primary', 'shift'],
				settings: {
					double_tap_window_ms: 300,
					next_key_timeout_ms: 1500,
					hint_delay_ms: 400,
					leader: '',
					unknown_continuation: 'pass',
					show_hints: true
				},
				presets: {
					double_tap_window_ms: [200, 300, 400, 500],
					next_key_timeout_ms: [1000, 1500, 2000],
					hint_delay_ms: [0, 200, 400]
				},
				groups: { 'seq-primary_k-w': 'Windows' },
				layout_switch: { pairs: [['left_ctrl', 'left_shift']], stopped: false }
			});
		},
		ready: '#bindings li',
		states: [
			{
				name: 'composing-a-sequence',
				enter: async (page, speech) => {
					await page.click('#compose summary');
					if (speech) await speech.settle();
					await page.selectOption('#kind', 'sequence');
					await page.check('#step-0-primary');
					await page.selectOption('#step-0-key', 'k');
					await page.selectOption('#step-1-key', 'w');
				}
			},
			{
				name: 'composing-a-release',
				enter: async (page, speech) => {
					await page.click('#compose summary');
					// The preview is spoken once its panel is open to the reader: a choice
					// made in the same instant reached Orca with the panel (run 51802845256).
					if (speech) await speech.settle();
					await page.selectOption('#kind', 'release');
				}
			},
			{
				name: 'options-open',
				enter: (page) => page.click('#binding-0-options')
			},
			{
				name: 'recording',
				enter: (page) => page.click('#record')
			}
		]
	}
]);
