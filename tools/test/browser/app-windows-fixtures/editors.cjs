// tools/test/browser/app-windows-fixtures/editors.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures, Editors
 * DESCRIPTION:
 * Fake hosts of the editing windows: hotstrings, hotstring settings, paths,
 * personal information, prompts, numeric and token prompts, the model
 * browser, the physical shortcuts, the user workflows and the anti-sleep
 * library. See app-windows-fixtures.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
// The application's folder names (manifest/products.json via app_dirs).
const { folderName } = require('../../lib/app-dirs.cjs');
const APP_FOLDER = folderName('windows');

/** Waits until the page's locale strings have landed, as a host's late calls do. */
function stringsLoaded(page) {
	return page.waitForFunction(
		() => window._i18n_strings && Object.keys(window._i18n_strings).length > 100
	);
}

// Host functions run in the page from their source: bind the constants they use.
module.exports = require('../../lib/app-window-host.cjs').bindHostGlobals({ APP_FOLDER }, [
	{
		id: 'numeric_prompt',
		bridge: 'numeric_prompt_bridge',
		host: function (message) {
			// The host reads the typed text with the shared entry grammar and
			// answers a value out of range with its refusal.
			if (message && message.action === 'save') {
				window.show_refusal('Saisissez un nombre de 0 à 1,3.');
				return;
			}
			if (message !== 'ready') return;
			window.receive_prompt({
				title: 'Température',
				hint: 'Plus la valeur est haute, plus les suggestions sont variées.',
				value: 0.7,
				range: 'Saisissez un nombre de 0 à 1,3.',
				request_epoch: 3
			});
		},
		ready: '#range-hint:not(:empty)',
		states: [
			{
				name: 'refused',
				enter: async (page) => {
					await stringsLoaded(page);
					await page.fill('#value-input', '5');
					await page.click('#save-button');
					await page.locator('#error:not([hidden])').waitFor();
				}
			}
		]
	},
	{
		id: 'token_prompt',
		bridge: 'token_bridge',
		fill: stringsLoaded,
		ready: '#btn-validate:not(:empty)'
	},
	{
		id: 'prompt_editor',
		bridge: 'prompt_bridge',
		host: function (message) {
			if (!message || message.action !== 'ready') return;
			window.init({
				edit_id: 'summary',
				epoch: 4,
				title: 'Modifier le prompt',
				name: 'Résumé court',
				mode: 'parallel',
				prompt: 'Résume {context} en {n} phrases de {min_words} à {max_words} mots, en {language}.'
			});
		},
		fill: stringsLoaded,
		ready: '#e-out .token-chip'
	},
	{
		id: 'paths_editor',
		bridge: 'hsPaths',
		// The hosts send the strings with the data; the fake host reads the
		// French catalogue the page is served beside.
		host: async function (message) {
			if (!message || message.action !== 'ready') return;
			const strings = await (await fetch('../../core/i18n/data/locales/fr.json')).json();
			window.initData({
				configDir: 'D:\\Ergopti\\config\\',
				defaultConfigDir: `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\`,
				logsDir: `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\logs\\`,
				defaultLogsDir: `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\logs\\`,
				strings
			});
		},
		ready: '#default-config-dir:not(:empty)'
	},
	{
		id: 'personal_info_editor',
		bridge: 'hsPersonalInfo',
		host: async function (message) {
			if (!message || message.action !== 'ready') return;
			const strings = await (await fetch('../../core/i18n/data/locales/fr.json')).json();
			window.initData({
				strings,
				fields: [
					{ key: 'first_name', label: 'Prénom', value: 'Camille' },
					{ key: 'last_name', label: 'Nom', value: 'Martin' },
					{ key: 'email', label: 'Adresse e-mail', value: 'camille.martin@example.org' },
					{ key: 'phone', label: 'Téléphone', value: '06 12 34 56 78', hint: '(@@tel)' },
					{
						key: 'street_address',
						label: 'Adresse',
						value: '12 rue des Lilas\nBâtiment B'
					},
					{ key: 'city', label: 'Ville', value: 'Lyon' }
				]
			});
		},
		ready: '#rows textarea'
	},
	{
		id: 'hotstring_editor',
		bridge: 'hsEditor',
		// The section lists render their labels through the page's translator:
		// the data comes once the strings have landed, as the hosts send it on
		// their navigation-complete callback.
		fill: async (page) => {
			await stringsLoaded(page);
			await page.evaluate(() => {
				const entry = (trigger, output, flags) => ({
					trigger,
					output,
					is_word: false,
					auto_expand: false,
					is_case_sensitive: false,
					final_result: false,
					...flags
				});
				window.initData({
					trigger_char: '★',
					star: '★',
					compact_view: false,
					auto_close: false,
					default_priority: 50,
					open_mode: 'menu',
					// Every host states its system and the page refuses to guess it; a
					// system with a template executor keeps the variables panel live.
					platform: 'linux',
					import_detected: [
						{ id: 'espanso', path: '/srv/me/.config/espanso/match' },
						{ id: 'kanata', path: '/srv/me/.config/kanata' }
					],
					// Categories open collapsed; these two carry the fold state a
					// click leaves, so the audit reaches the rows and their controls.
					sections: [
						{
							name: 'signatures',
							description: 'Signatures',
							_exp: true,
							entries: [
								entry('sig★', 'Cordialement,\nCamille Martin', { is_word: true }),
								entry('adr★', '12 rue des Lilas, 69003 Lyon', { auto_expand: true })
							]
						},
						{
							name: 'code',
							description: 'Code',
							_exp: true,
							entries: [
								entry('cl★', 'console.log({context});', { is_case_sensitive: true }),
								entry('fn★', 'function () {}', { final_result: true, priority: 80 })
							]
						}
					]
				});
			});
		},
		ready: '.entry-row',
		states: [
			{
				name: 'entry form',
				enter: async (page) => {
					await page.click('.btn-add');
					await page.locator('#entry-modal.on').waitFor();
				}
			},
			{
				// The variables and actions panel, ticked and open: its hidden content
				// (every variable, filter and example, the key and date helpers) is
				// measured by the scan, not skipped as a collapsed disclosure.
				name: 'entry form with the template panel open',
				enter: async (page) => {
					await page.click('.btn-add');
					await page.locator('#entry-modal.on').waitFor();
					await page.check('#cb-template');
					await page.click('#tpl-panel > summary');
					await page.locator('#tpl-panel[open] .tpl-item').first().waitFor();
				}
			},
			{
				// The import from another application as it opens: the tools found on
				// this computer, the drop zone, the paste field and each tool's folder.
				name: 'import',
				enter: async (page) => {
					await page.click('#import-btn');
					await page.locator('#import-modal.on').waitFor();
					await page.click('.import-paste > summary');
					await page.click('.import-where > summary');
				}
			},
			{
				// Its preview: a script read as hotstrings and as remaps, a conflict
				// and its resolution, advice, a skipped snippet and an unknown file.
				name: 'import preview',
				enter: async (page, speech) => {
					await page.click('#import-btn');
					await page.locator('#import-modal.on').waitFor();
					const text = (name, lines) => ({
						name,
						mimeType: 'text/plain',
						buffer: Buffer.from(lines.join('\n'))
					});
					await page.setInputFiles('#import-files', [
						text('mine.ahk', [
							'::sig★::Bien à vous',
							'::the::them',
							'::btw::by the way',
							':X:run::MsgBox "x"',
							// No tap-hold equivalent: the settings to copy would name a TOML
							// table, which the raw locale key search takes for a key.
							'a::b',
							'^j::Send "x"'
						]),
						text('unknown.bin', ['nothing here'])
					]);
					await page.locator('.import-table').nth(1).waitFor();
					// The status names the sources read: the next click must not cut it
					// off before it is said (Orca missed it).
					if (speech) await speech.settle();
					await page.click('#import-skipped-0 > summary');
				}
			},
			{
				name: 'section form',
				enter: async (page) => {
					await page.click('#hdr .btn-p');
					await page.locator('#sec-modal.on').waitFor();
				}
			},
			{
				name: 'search',
				enter: async (page) => {
					await page.fill('#search-input', 'sig');
					await page.locator('#search-clear').waitFor();
				}
			},
			{
				// The row's checkbox answers on its whole 44 px label (WCAG 2.5.5),
				// not only on its 14 px box: a click on the label's edge selects
				// the row and opens no entry.
				name: 'selection',
				enter: async (page) => {
					await page.locator('.entry-cb-wrap >> nth=0').click({ position: { x: 2, y: 2 } });
					await page.locator('#bulk-bar').waitFor({ timeout: 5000 });
					assert.ok(await page.isChecked('.entry-cb >> nth=0'), 'The label selects its row');
					assert.equal(
						await page.locator('#entry-modal.on').count(),
						0,
						'A click on the checkbox label opens no entry'
					);
				}
			},
			{
				// Deleting the selection asks first; the dialog takes the focus.
				name: 'confirmation',
				enter: async (page) => {
					await page.check('.entry-cb >> nth=0');
					await page.click('.btn-bulk-del');
					await page.locator('#confirm-modal.on').waitFor();
					await page.waitForFunction(() =>
						document.getElementById('confirm-modal').contains(document.activeElement)
					);
				}
			},
			{
				// Saving a trigger that already exists asks first, with a warning
				// heading that names the dialog: the confirmation's one hidden
				// heading, which only this state renders.
				name: 'duplicate trigger',
				enter: async (page) => {
					await page.click('.btn-add');
					await page.locator('#entry-modal.on').waitFor();
					await page.click('#e-trig');
					await page.keyboard.type('sig★');
					await page.click('#e-out');
					await page.keyboard.type('Bonjour');
					await page.click('button[onclick="saveEntry(false)"]');
					await page.locator('#confirm-modal.on').waitFor();
					await page.locator('#confirm-title').waitFor({ state: 'visible' });
				}
			},
			{
				// The keyboard alone opens an entry: Enter on its trigger (WCAG 2.1.1).
				name: 'keyboard edit',
				enter: async (page) => {
					await page.focus('.trig-lbl');
					await page.keyboard.press('Enter');
					await page.locator('#entry-modal.on').waitFor();
				}
			},
			{
				// The keyboard alone reorders the sections, as a drag does (WCAG
				// 2.1.1, 2.5.7): ArrowDown on a section's handle moves it down, the
				// focus follows it and a status says where it stands.
				name: 'keyboard move',
				enter: async (page) => {
					const order = () =>
						page.evaluate(() =>
							Array.from(document.querySelectorAll('.sec-title'), (title) => title.textContent)
						);
					const before = await order();
					await page.focus('#dh-0');
					await page.keyboard.press('ArrowDown');
					const after = await order();
					if (after.join('|') !== [before[1], before[0], ...before.slice(2)].join('|'))
						throw new Error('ArrowDown did not move the first section down: ' + after.join(', '));
					const focused = await page.evaluate(() => document.activeElement.id);
					if (focused !== 'dh-1')
						throw new Error('The focus did not follow the section: ' + focused);
					const status = await page.locator('#move-status').textContent();
					if (!status.includes(before[0]) || !status.includes('2'))
						throw new Error('The move is not announced: ' + status);
					await page.keyboard.press('ArrowUp');
					if ((await order()).join('|') !== before.join('|'))
						throw new Error('ArrowUp did not move the section back');
				}
			}
		]
	},
	{
		id: 'hotstrings_config_window',
		bridge: 'hotstrings_config_bridge',
		host: function (message) {
			if (message !== 'ready') return;
			const section = (name, title, overrides) => ({
				name,
				title,
				delay_ms: 750,
				delay_default_ms: 750,
				color: '#4a9eff',
				priority: 50,
				priority_default: 50,
				show_tooltip: true,
				...overrides
			});
			window.setData({
				global_default_delay_ms: 750,
				presets: [
					{ label: 'Bleu', hex: '#4a9eff' },
					{ label: 'Vert', hex: '#32d74b' },
					{ label: 'Gris', hex: '#888888' }
				],
				groups: [
					{ key: 'ergopti', label: 'Ergopti+' },
					{ key: 'personal', label: 'Personnels' }
				],
				// Every host sends the never-corrected list; one entry gives its
				// re-enable button a focus stop.
				disabled_entries: {
					title: 'Mots jamais corrigés',
					none: 'Aucun mot',
					entries: [
						{
							key: 'french_autocorrection/circumflex/ca',
							label: 'Corriger de nouveau « ca »'
						}
					]
				},
				categories: [
					{
						...section('magic', 'Touche magique'),
						group: 'ergopti',
						sections: [
							section('suffixes', 'Suffixes', { delay_ms: 400, delay_overridden: true }),
							section('words', 'Mots courants', { color: '#32d74b', color_overridden: true })
						]
					},
					{
						...section('repeat', 'Répétitions', { show_tooltip: false }),
						group: 'ergopti',
						sections: [section('letters', 'Lettres doublées', { priority: 70 })]
					},
					{
						...section('mine', 'Mes hotstrings'),
						group: 'personal',
						personal_path: 'hotstrings/personal.toml',
						sections: [section('signatures', 'Signatures')]
					}
				]
			});
		},
		ready: '.cat .sec'
	},
	{
		id: 'model_browser',
		bridge: 'model_browser_bridge',
		fill: async (page) => {
			await stringsLoaded(page);
			await page.evaluate(() =>
				window.injectModels({
					session: 1,
					backend: 'ollama',
					active: 'qwen3:4b',
					backends: [
						{
							id: 'ollama',
							kind: 'local',
							brand: 'Ollama',
							emoji: '🦙',
							available: true,
							add_model: true
						},
						{
							id: 'mlx',
							kind: 'local',
							brand: 'MLX',
							emoji: '🍎',
							available: false,
							reason_key: 'model_browser.reason_mlx_intel',
							add_model: true
						},
						{
							id: 'openai',
							kind: 'remote',
							brand: 'OpenAI',
							emoji: '☁️',
							available: true,
							providers: [
								{ id: 'openai', label: 'OpenAI' },
								{ id: 'mistral', label: 'Mistral' }
							]
						}
					],
					models: [
						{
							name: 'qwen3:4b',
							backend: 'ollama',
							family: 'Qwen 3',
							installed: true,
							disk_gb: 2.6,
							ram_gb: 4,
							params_b: 4,
							is_default: true
						},
						{
							name: 'llama3.2:3b',
							backend: 'ollama',
							family: 'Llama 3.2',
							installed: true,
							disk_gb: 2,
							ram_gb: 3.5,
							params_b: 3
						},
						{
							name: 'mistral:7b',
							backend: 'ollama',
							family: 'Mistral',
							installed: false,
							disk_gb: 4.1,
							ram_gb: 8,
							params_b: 7
						},
						{
							name: 'hf.co/me/custom:Q4_K_M',
							backend: 'ollama',
							installed: true,
							custom: true,
							disk_gb: 3,
							ram_gb: 5,
							params_b: 4
						},
						{
							name: 'mlx-community/Qwen3-4B-4bit',
							backend: 'mlx',
							installed: false,
							disk_gb: 2.3,
							ram_gb: 4,
							params_b: 4
						},
						{ name: 'gpt-4o-mini', backend: 'openai', provider: 'OpenAI' }
					]
				})
			);
		},
		ready: '#models tbody tr',
		states: [
			{
				// Every backend's group unfolded, one model chosen: the rows and their actions.
				name: 'unfolded',
				enter: async (page) => {
					for (const toggle of await page.locator('.group-toggle').all()) await toggle.click();
					await page.click('tr[data-key*="llama3.2"] td >> nth=1');
					await page.locator('tr[aria-selected="true"]').waitFor();
				}
			}
		]
	},
	{
		id: 'user_workflows',
		bridge: 'hsWorkflows',
		// The host sends the strings, the step catalogue and the workflows with
		// the data; the fake host reads the files the page is served beside.
		host: async function (message) {
			if (!message || message.action !== 'ready') return;
			const read = async (rel) => (await fetch('../../' + rel)).json();
			window.initData({
				strings: await read('core/i18n/data/locales/fr.json'),
				catalogue: await read('shortcuts/data/workflows/steps.json'),
				vocabulary: await read('shortcuts/data/actions/send_keys.json'),
				timings: { wait_max_ms: 600000 },
				actions: [{ id: 'select_all', label: 'Tout sélectionner' }],
				approved: {},
				doc: {
					schema_version: 1,
					workflows: [
						{
							id: 'wf_form',
							name: 'Remplir le formulaire',
							origin: 'import',
							steps: [
								{ kind: 'focus_app', app: 'Firefox' },
								{ kind: 'clipboard_get', into: 'copied' },
								{
									kind: 'if',
									condition: { type: 'app_front', app: 'Firefox' },
									then: [{ kind: 'type_text', text: 'Réf : {{copied}}' }],
									else: [{ kind: 'notify', text: 'Firefox est fermé' }]
								},
								{ kind: 'repeat', count: 2, steps: [{ kind: 'send_keys', combo: 'ctrl+tab' }] },
								{ kind: 'shell', command: 'echo "$ERGOPTI_VAR_copied"' }
							]
						},
						{ id: 'wf_empty', name: 'Vide', origin: 'local', steps: [] }
					]
				}
			});
		},
		ready: '#steps .step'
	},
	{
		id: 'keep_awake_library',
		bridge: 'hsKeepAwake',
		// The host sends the strings, the defaults and the presets document; the
		// fake host reads the starters the page is served beside and adds one
		// image and one text target so every row kind is drawn.
		host: async function (message) {
			if (!message || message.action !== 'ready') return;
			const read = async (rel) => (await fetch('../../' + rel)).json();
			const starters = await read('shortcuts/data/keep_awake_presets.json');
			const presets = starters.presets;
			presets[1].images = [{ id: 'button', file: 'button.png', enabled: true, threshold: 0.92 }];
			window.initData({
				strings: await read('core/i18n/data/locales/fr.json'),
				os: 'linux',
				defaults: await read('shortcuts/data/auto_click_defaults.json'),
				doc: { version: starters.version, active: 'vscode', presets: presets },
				thumbnails: {}
			});
		},
		ready: '#images .target'
	}
]);
