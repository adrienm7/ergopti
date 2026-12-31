// tools/test/browser/app-windows-fixtures/pickers.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures — Palette, Pickers, Widgets, Learned Words, Clipboard History and Sequence Editor
 * DESCRIPTION:
 * The hotstring palette, the emoji picker, the pages of the desktop widgets
 * and of the learned words, the GIF
 * search, the clipboard history and the shortcut sequence editor
 * (../app-windows-fixtures.cjs).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../../../lib/repo-paths.cjs');

/** The emojis' names as a host reads them, in the language of the pages under test. */
const EMOJI_NAMES = fs.readFileSync(
	repoPaths.abs('ergoptia.shared', 'ui', 'emoji_picker', 'data', 'locales', 'en.txt'),
	'utf8'
);

/** The rules the clipboard history's page reads from the host's first state. */
const CLIPBOARD_RULES = JSON.parse(
	fs.readFileSync(repoPaths.abs('clipboard.package', 'catalog', 'common', 'clipboard.json'), 'utf8')
);

/** What the engine of the desktop widgets tells their page, replayed by every system's suite. */
const WIDGETS_STATE = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'tests', 'corpus', 'metrics', 'widget_vectors.json'),
		'utf8'
	)
).page.state;

const globals = { EMOJI_NAMES, CLIPBOARD_RULES, WIDGETS_STATE };

module.exports = require('../../lib/app-window-host.cjs').bindHostGlobals(globals, [
	{
		id: 'widgets',
		bridge: 'widgets_bridge',
		host: function (message) {
			if (message === 'ready') window.receiveWidgets({ state: WIDGETS_STATE });
		},
		ready: '#gallery svg',
		states: [
			{
				name: 'none',
				enter: (page) =>
					page.evaluate((state) => {
						window.receiveWidgets({ state: JSON.stringify({ ...JSON.parse(state), widgets: [] }) });
					}, WIDGETS_STATE)
			},
			{
				name: 'statistics-off',
				enter: (page) =>
					page.evaluate((state) => {
						window.receiveWidgets({
							state: JSON.stringify({ ...JSON.parse(state), state: 'off', is_full: true })
						});
					}, WIDGETS_STATE)
			}
		]
	},
	{
		id: 'learned_words',
		bridge: 'learned_words_bridge',
		host: function (message) {
			if (message !== 'ready') return;
			window.receiveLearnedWords({
				session: 'learned-words-1',
				state: 'kept',
				learning: true,
				shortest: 3,
				longest: 40,
				words: [
					{ word: 'zorblax', times: 12 },
					{ word: 'été', times: 5 }
				],
				never: ['brouhaha']
			});
		},
		ready: '#list button',
		states: [
			{ name: 'asking', enter: (page) => page.click('#forget-all') },
			{ name: 'no-match', enter: (page) => page.fill('#search', 'nothing') },
			{
				name: 'unreadable',
				enter: (page) =>
					page.evaluate(() =>
						window.receiveLearnedWords({
							session: 'learned-words-1',
							state: 'unreadable',
							learning: false,
							shortest: 3,
							longest: 40,
							words: [],
							never: [],
							notice: 'forget_failed'
						})
					)
			}
		]
	},
	{
		id: 'gif_search',
		bridge: 'gif_search_bridge',
		// The page shows pictures of the network only: the smallest GIF there is answers this address.
		served: {
			'https://pictures.invalid/a.gif': {
				contentType: 'image/gif',
				body: Buffer.from('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7', 'base64')
			}
		},
		host: function (message) {
			const say = (state) => window.receiveGifSearch({ session: 'gif-search-1', ...state });
			const site = { id: 'giphy', name: 'GIPHY', kind: 'gif', credit: 'Powered By GIPHY' };
			const state = (more) => ({
				on: true,
				safe: true,
				site: 'giphy',
				sites: [{ ...site, needs_key: true, rated: true, ready: true, ...more }]
			});
			window.sayGifSearch = (more, change) => say({ ...state(more), ...change });
			if (message === 'ready') say(state());
			if (message.action !== 'search') return;
			const picture = (title) => ({
				title,
				images: { small: { url: 'https://pictures.invalid/a.gif', width: '220' } }
			});
			const body = JSON.stringify({ data: [picture('Cat'), picture('')] });
			say({ answer: { number: message.number, status: 200, body } });
		},
		ready: '#pictures button',
		states: [
			{ name: 'without-key', enter: (page) => page.evaluate(() => sayGifSearch({ ready: false })) },
			{ name: 'off', enter: (page) => page.evaluate(() => sayGifSearch({}, { on: false })) }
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
	},
	{
		id: 'emoji_picker',
		bridge: 'emoji_picker_bridge',
		host: function (message) {
			if (message !== 'ready') return;
			window.receiveEmojiPicker({
				session: 'emoji-picker-1',
				recents: ['👍🏽', '🎉'],
				tone: 3,
				most: 24,
				names: EMOJI_NAMES
			});
		},
		ready: '#emojis button',
		states: [
			{
				name: 'searched',
				enter: (page) => page.fill('#search', 'cat')
			},
			{
				name: 'no-match',
				enter: (page) => page.fill('#search', 'qxqx')
			},
			{
				name: 'a-group',
				enter: (page) => page.click('#group-2')
			},
			{
				name: 'skin-tones-of-an-emoji',
				enter: (page) => page.press('#emojis button', 'Shift+Enter')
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
