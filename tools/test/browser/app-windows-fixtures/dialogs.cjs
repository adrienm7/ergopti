// tools/test/browser/app-windows-fixtures/dialogs.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures, Dialogs
 * DESCRIPTION:
 * Fake hosts of the small windows: the error window, the diagnostics, the
 * download and update windows, the release notes, the changelog, the action
 * picker, the configuration clean-up and the emulation picker. See app-windows-fixtures.cjs.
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

/** A model download half way through, as models_manager pushes it. */
async function downloading(page) {
	await stringsLoaded(page);
	await page.evaluate(() => {
		setKind('mlx_model', null, null, 7);
		setModel('mlx-community/Qwen2.5-7B-Instruct-4bit');
		update(47, '2,1 Go / 4,3 Go', '18,4 Mo/s', '2 min 05 s', '3/7');
		addLog('Fetching 7 files');
		addLog('model-00001-of-00002.safetensors: done');
	});
}

// A release body as CI writes it: title, changelog (lists, a link, code), downloads.
const RELEASE_BODY = [
	'## Ergopti+ v0.0.0-dev.150',
	'',
	'Version de développement.',
	'',
	'## Changelog',
	'',
	'### Nouveautés',
	'',
	'- Le **Comparateur** classe les dispositions par effort ([#812](https://github.com/Ergopti/ergopti/pull/812)).',
	'- La fenêtre des diagnostics copie le rapport en un clic.',
	'',
	'### Corrections',
	'',
	'- `Ctrl+Retour arrière` efface de nouveau un mot entier.',
	'- Les raccourcis à une touche ne se déclenchent plus dans les jeux.',
	'',
	'## Downloads',
	'',
	'| Système | Fichier |',
	'| --- | --- |',
	'| Windows | [Ergoptia.exe](https://github.com/Ergopti/ergopti/releases/download/v0.0.0-dev.150/Ergoptia.exe) |'
].join('\n');

/** The update check's answer, sent once the strings are loaded. */
function updateState(state) {
	return async (page) => {
		await stringsLoaded(page);
		await page.evaluate((message) => window.receiveUpdateCheck(message), {
			type: 'state',
			channel: 'dev',
			current: 'v0.0.0-dev.144',
			others: [{ channel: 'main', tag: 'v1.2.0' }],
			...state
		});
	};
}

/**
 * The action picker's catalogue as the Windows host pushes it
 * (action_picker_webview.ahk), with the vocabulary the page is served beside.
 */
async function pickerCatalogue(page) {
	await page.evaluate(async () => {
		const vocabulary = await (await fetch('../../shortcuts/data/actions/send_keys.json')).json();
		init({
			title: 'Action de la touche',
			label: 'Touche CapsLock, appui court',
			searchPlaceholder: 'Rechercher une action',
			cancelLabel: 'Annuler',
			noneLabel: 'Aucune action',
			allowNative: true,
			nativeLabel: 'Comportement natif de la touche',
			noResults: 'Aucune action ne correspond',
			current: 'send_text',
			editCurrentLabel: 'Modifier l’action actuelle',
			executableSyntax: 'windows',
			commandIsPrimary: false,
			sendVocabulary: vocabulary,
			promptChoices: [
				{ value: 'basic', label: 'Correction' },
				{ value: 'rewrite', label: 'Reformulation' }
			],
			defaultCount: 3,
			visionChoices: [{ value: 'local', label: 'Local', defaultModel: 'qwen2.5vl:3b' }],
			languageChoices: [
				{ value: 'ui', label: 'Menu (Français)' },
				{ value: 'en', label: 'English' }
			],
			parameterStrings: {
				save: 'Enregistrer',
				back: 'Retour',
				captureKey: 'Appuyez sur une touche',
				captureShortcut: 'Appuyez sur un raccourci',
				promptLabel: 'Prompt',
				countLabel: 'Nombre de propositions',
				countDefault: 'Menu ({1})',
				visionProviderLabel: 'Fournisseur',
				visionModelLabel: 'Modèle',
				visionModelDefault: 'Par défaut : {1}',
				visionModelRequired: 'Obligatoire',
				languageLabel: 'Traduire en',
				programExecutableLabel: 'Programme',
				programArgumentsLabel: 'Arguments',
				programAddLabel: 'Ajouter un argument',
				programRemoveLabel: 'Retirer l’argument',
				prompts: {
					text: 'Texte à taper :',
					key: 'Touche à envoyer :',
					shortcut: 'Raccourci à envoyer :'
				},
				errors: {
					text: 'Texte invalide',
					key: 'Touche inconnue',
					shortcut: 'Raccourci invalide',
					llm_prompt: 'Prompt invalide',
					llm_vision: 'Fournisseur invalide',
					llm_language: 'Langue invalide'
				}
			},
			items: [
				{ type: 'heading', level: 1, text: 'Saisie' },
				{
					type: 'action',
					id: 'send_text',
					label: 'Taper un texte',
					parameter: 'text',
					parameterValue: 'Bonjour'
				},
				{ type: 'action', id: 'send_key', label: 'Envoyer une touche', parameter: 'key' },
				{ type: 'action', id: 'enter', label: 'Entrée' },
				{ type: 'heading', level: 2, text: 'Édition' },
				{ type: 'action', id: 'select_word', label: 'Sélectionner le mot' },
				{
					type: 'action',
					id: 'ocr_region',
					label: 'Lire le texte d’une zone',
					disabled: true,
					hint: 'Tesseract n’est pas installé'
				},
				{ type: 'heading', level: 1, text: 'Intelligence artificielle' },
				{
					type: 'action',
					id: 'llm_prompt_prediction',
					label: 'Proposer une suite',
					parameter: 'llm_prompt',
					parameterValue: 'rewrite|2'
				}
			]
		});
	});
}

/**
 * The diagnostics window's first answer, as the hosts build it: the shared
 * schema and redaction rules the page is served beside, a detailed snapshot,
 * then the probes' answers.
 */
async function diagnostics(page) {
	await stringsLoaded(page);
	// The page function runs from its source: the folder name is passed in.
	await page.evaluate(async (APP_FOLDER) => {
		const read = async (file) => (await fetch(file)).json();
		const schema = await read('../../diagnostics/data/schema.json');
		schema.export_strings = window._i18n_strings;
		const redaction = await read('../../diagnostics/data/redaction.json');
		const home = 'C:\\Users\\camille';
		window.receiveDiagnostics({
			type: 'init',
			config: {
				schema,
				redaction,
				context: { home, user: 'camille', case_insensitive: true },
				capabilities: { diagnostic_collection: false }
			},
			snapshot: {
				schema_version: 2,
				export_revision: 1,
				driver: 'windows',
				generated_at: '2026-11-18T09:30:00Z',
				detailed: true,
				sections: {
					paths: {
						logs_dir: home + `\\AppData\\Local\\${APP_FOLDER}\\logs`,
						diagnostics_dir: home + `\\AppData\\Local\\${APP_FOLDER}\\diagnostics`
					},
					versions: { ergopti_version: '2.2.0', commit: 'ff83b6f04 (git)' },
					system: { os: 'Windows 11 Famille 24H2', uptime: 86400, elevated: false },
					input: { paused: false },
					network: {},
					peripherals: {
						items: [
							{
								bus: 'usb',
								kind: 'keyboard',
								vendor_id: '046d',
								product_id: 'c52b',
								name: 'Logitech K120'
							}
						]
					},
					issues: { warn_count: 3, err_count: 1, last_error: 'keystats flush failed' },
					developer: { modules_failed: [] }
				},
				probes: {
					github_api: { state: 'pending' },
					ai_health: { state: 'pending' },
					system_details: { state: 'pending' }
				}
			}
		});
		window.receiveDiagnostics({
			type: 'probe',
			id: 'github_api',
			result: { state: 'ok', ms: 42 },
			sections: { network: { github_api: 'HTTP 200, 59/60' } }
		});
	}, APP_FOLDER);
}

/** The Versions window's release list, as the hosts fetch it from GitHub. */
async function releaseList(page) {
	await stringsLoaded(page);
	await page.evaluate((body) => {
		const release = (tag, day, prerelease) => ({
			tag_name: tag,
			published_at: '2026-11-' + day + 'T10:00:00Z',
			prerelease,
			body: body.replace(/v0\.0\.0-dev\.150/g, tag),
			html_url: 'https://github.com/Ergopti/ergopti/releases/tag/' + tag
		});
		injectReleases(
			[
				release('v0.0.0-dev.150', '17', true),
				release('v0.0.0-dev.149', '15', true),
				release('v0.0.0-dev.148', '12', true),
				release('v1.2.0', '10', false),
				release('v0.0.0-dev.147', '08', true),
				release('v1.1.0', '01', false)
			],
			'dev'
		);
	}, RELEASE_BODY);
}

// Host functions run in the page from their source: bind the constants they use.
module.exports = require('../../lib/app-window-host.cjs').bindHostGlobals({ APP_FOLDER }, [
	{
		id: 'error_dialog',
		bridge: 'error_dialog',
		host: function (message) {
			if (message !== 'ready') return;
			window.receiveErrorDialog({
				type: 'init',
				kind: 'error',
				module: 'keystats',
				message: 'Flush failed: disk full\nstack traceback:\n\tkeystats.lua:12',
				log_path: `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\logs\\errors.log`,
				text: '# Ergoptia diagnostics\n\n```text\nerror:\n  module: keystats\n```\n',
				more: 2
			});
		},
		// Enabled by the host's data, named by the locale strings: both must have landed.
		ready: '#btn-copy:not([disabled]):not(:empty)',
		states: [{ name: 'details', enter: (page) => page.click('#details > summary') }]
	},
	{
		id: 'field_report',
		bridge: 'field_report',
		host: function (message) {
			if (message !== 'ready') return;
			window.receiveFieldReport({
				type: 'init',
				steps: [
					{ id: 'field_network', title: 'Tester le réseau (PAC, proxy, téléchargement)' },
					{ id: 'field_composer', title: 'Tester la disposition composée' },
					{ id: 'field_boot_cost', title: 'field_boot_cost' }
				],
				not_run: [{ id: 'driver_reload', reason: 'needs_collector' }],
				open_key: 'field_report.open_explorer'
			});
			window.receiveFieldReport({ type: 'step', id: 'field_network', state: 'pass' });
			window.receiveFieldReport({ type: 'step', id: 'field_composer', state: 'running' });
		},
		// Named by the locale strings: the step list rendered in the user's language.
		ready: '#steps li.running',
		states: [
			{
				name: 'done',
				enter: (page) =>
					page.evaluate((APP_FOLDER) => {
						window.receiveFieldReport({ type: 'step', id: 'field_composer', state: 'fail' });
						window.receiveFieldReport({ type: 'step', id: 'field_boot_cost', state: 'timeout' });
						window.receiveFieldReport({
							type: 'done',
							passed: false,
							interrupted: false,
							counts: { pass: 1, fail: 1, timeout: 1 },
							folder: `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\field-run\\results\\app-20261124T120000Z`
						});
					}, APP_FOLDER)
			}
		]
	},
	{
		id: 'config_cleanup',
		bridge: 'config_cleanup_bridge',
		host: function (message) {
			if (message !== 'ready') return;
			window.receiveConfigCleanup({
				session: 'c0ffee',
				status: 'ready',
				path: `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\config.ini`,
				keys: [
					{ section: 'Hotstrings', key: 'old_autocorrect', value: 'true' },
					{ section: 'Shortcuts', key: 'legacy_capslock_mode', value: 'toggle' },
					{ section: 'Metrics', key: 'flush_seconds_v1', value: '30' },
					{ section: '', key: 'theme_v0', value: 'dark' }
				]
			});
		},
		ready: '#btn-clean:not([disabled])',
		states: [
			{
				name: 'removed',
				enter: (page) =>
					page.evaluate(
						(APP_FOLDER) =>
							window.receiveConfigCleanup({
								session: 'c0ffee',
								status: 'removed',
								path: `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\config.ini`,
								removed: 4,
								backup: `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\config.ini.bak`,
								keys: []
							}),
						APP_FOLDER
					)
			}
		]
	},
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
				name: 'new-from-concealed-clipboard',
				enter: (page) => page.click('#btn-new')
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
				groups: { 'seq-primary_k-w': 'Windows' }
			});
		},
		ready: '#bindings li',
		states: [
			{
				name: 'composing-a-sequence',
				enter: async (page) => {
					await page.click('#compose summary');
					await page.selectOption('#kind', 'sequence');
					await page.check('#step-0-primary');
					await page.selectOption('#step-0-key', 'k');
					await page.selectOption('#step-1-key', 'w');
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
	},
	{
		id: 'download_window',
		bridge: 'dl_bridge',
		fill: downloading,
		ready: '#file-count',
		states: [
			{
				name: 'network-failure',
				enter: (page) =>
					page.evaluate(() => {
						showLog();
						done(false, null, null);
						window.showNetworkFailure(
							{
								message_key: 'network.failure.unknown',
								actions: [
									{ id: 'retry', label_key: 'network.action.retry' },
									{ id: 'diagnostics', label_key: 'error_dialog.open_log' }
								]
							},
							7,
							1
						);
					})
			},
			{
				name: 'done',
				enter: (page) => page.evaluate(() => done(true, null, null))
			}
		]
	},
	{
		id: 'update_check',
		bridge: 'update_check_bridge',
		fill: updateState({
			state: 'available',
			latest: 'v0.0.0-dev.150',
			notes: { body: RELEASE_BODY, owner: 'Ergopti', repo: 'ergopti' }
		}),
		ready: '#btn-update:not([hidden])',
		states: [
			{ name: 'up-to-date', enter: updateState({ state: 'up_to_date' }) },
			{
				name: 'error',
				enter: updateState({
					state: 'error',
					reason_key: 'updater.no_connection',
					log_path: `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\logs\\updater.log`
				})
			}
		]
	},
	{
		// The pane inside the Windows update prompt; it has no manifest window of
		// its own (release_notes_prompt.ahk sizes the prompt), so it gives a size.
		id: 'release_notes',
		bridge: 'release_notes_bridge',
		size: { width: 560, height: 420 },
		// The seed the Windows host prepends to the page (changelog.ahk,
		// _Updater_ReleaseNotesSeed), run before the page's own scripts.
		seed: {
			script: (body) => {
				window.__release_notes = { body, owner: 'Ergopti', repo: 'ergopti', session: 'a1b2c3' };
			},
			arg: RELEASE_BODY
		},
		ready: '#release-notes a'
	},
	{
		id: 'changelog',
		bridge: 'changelog_bridge',
		// The seed the hosts prepend: the running build, its channel, the
		// backup the last install left.
		seed: {
			script: () => {
				window.__installed_version = '0.0.0-dev.148';
				window.__subscribed_channel = 'dev';
				window.__changelog_gh_owner = 'Ergopti';
				window.__changelog_gh_repo = 'ergopti';
				window.__restorable_backup = {
					id: 'pre-install-20261112',
					created_at: '2026-11-12T09:00:00Z',
					tag: 'v0.0.0-dev.147'
				};
			},
			arg: null
		},
		fill: releaseList,
		ready: '#btn-install:visible',
		states: [
			{
				name: 'downloads',
				enter: (page) =>
					page.evaluate(() =>
						document.querySelectorAll('#release-body details').forEach((node) => {
							node.open = true;
						})
					)
			},
			{
				name: 'install-failed',
				enter: async (page) => {
					await page.click('#btn-install');
					await page.evaluate(
						(APP_FOLDER) =>
							window.setInstallProgress({
								tag: 'v0.0.0-dev.150',
								phase: 'failed',
								reason_key: 'changelog_window.install_error_verify',
								backup_path: `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\backups\\pre-install`
							}),
						APP_FOLDER
					);
				}
			},
			{
				name: 'other-channel',
				enter: async (page) => {
					await page.click('#channel-toggle .channel-btn:not(.active)');
					await page.click('#btn-subscribe');
				}
			},
			{
				// A release row is a keyboard stop that Enter picks: the scan alone
				// cannot tell a row the keyboard never reaches.
				name: 'keyboard-pick',
				enter: async (page) => {
					await page.focus('.release-item[data-idx="1"]');
					await page.keyboard.press('Enter');
					assert.equal(
						await page.getAttribute('.release-item[data-idx="1"]', 'aria-current'),
						'true',
						'Enter on a focused release row selects it'
					);
					assert.equal(await page.textContent('#release-tag'), 'v0.0.0-dev.149');
					// The arrow keys, Home and End move along the list.
					const focusedIndex = () =>
						page.evaluate(() => document.activeElement.getAttribute('data-idx'));
					await page.keyboard.press('ArrowDown');
					assert.equal(await focusedIndex(), '2', 'ArrowDown moves to the next release');
					await page.keyboard.press('ArrowUp');
					assert.equal(await focusedIndex(), '1', 'ArrowUp moves to the previous release');
					await page.keyboard.press('Home');
					assert.equal(await focusedIndex(), '0', 'Home moves to the first release');
				}
			},
			{
				name: 'error',
				enter: (page) =>
					page.evaluate(() => injectError('Impossible de joindre GitHub (délai dépassé).'))
			}
		]
	},
	{
		id: 'healthcheck',
		bridge: 'healthcheck',
		fill: diagnostics,
		ready: '#btn-copy:not([disabled])',
		states: [
			{ name: 'preview', enter: (page) => page.click('#preview > summary') },
			{
				name: 'day-log',
				enter: async (page) => {
					await page.check('#chk-day-log');
					await page.evaluate(() => {
						const line = (n) =>
							'2026-11-18 09:' + String(n).padStart(2, '0') + ' INFO keystats flush';
						window.receiveDiagnostics({
							type: 'action',
							action: 'day_log',
							ok: true,
							state: 'ready',
							bytes: 48213,
							lines: 612,
							cap_bytes: 4194304,
							first_time: '2026-11-18 00:00:01',
							last_time: '2026-11-18 09:29:58',
							head: Array.from({ length: 20 }, (_, n) => line(n)),
							tail: Array.from({ length: 20 }, (_, n) => line(n + 30))
						});
					});
					await page.click('#day-log-preview > summary');
				}
			},
			{
				name: 'saved',
				enter: (page) =>
					page.evaluate(() =>
						window.receiveDiagnostics({
							type: 'action',
							action: 'save',
							ok: 1,
							path: 'C:\\Users\\camille\\Desktop\\ergopti-diagnostics.md'
						})
					)
			}
		]
	},
	{
		id: 'action_picker',
		bridge: 'action_picker_bridge',
		fill: pickerCatalogue,
		ready: '#list .row',
		states: [
			{ name: 'contents', enter: (page) => page.click('#toc-btn') },
			{
				// Folding and the contents work from the keyboard alone, and the
				// focus stays where the user is: the scan cannot see either.
				name: 'keyboard-fold',
				enter: async (page) => {
					const focused = () =>
						page.evaluate(() => [
							document.activeElement.className,
							document.activeElement.getAttribute('aria-expanded')
						]);
					// The search field's second focus try must not take the focus back
					// from a control reached meanwhile (it did, and failed this state
					// whenever the load and this step fell inside its delay).
					await page.evaluate(() => {
						focusSearch();
						document.getElementById('toc-btn').focus();
					});
					await page.evaluate(
						(delay) => new Promise((resolve) => setTimeout(resolve, delay * 2)),
						await page.evaluate(() => FOCUS_RETRY_MS)
					);
					assert.equal(
						await page.evaluate(() => document.activeElement.id),
						'toc-btn',
						'The delayed search focus leaves a moved focus alone'
					);
					await page.focus('#list .heading');
					await page.keyboard.press('Enter');
					assert.deepEqual(await focused(), ['heading lvl1 collapsed', 'false'], 'Enter folds');
					assert.equal(await page.locator('#list .row[data-id="send_text"]').count(), 0);
					await page.keyboard.press('Space');
					assert.deepEqual(await focused(), ['heading lvl1', 'true'], 'Space unfolds');
					await page.focus('#toc-btn');
					await page.keyboard.press('Enter');
					assert.equal(await page.getAttribute('#toc-btn', 'aria-expanded'), 'true');
					assert.deepEqual(await focused(), ['toc-item lvl1', null], 'The contents take the focus');
					await page.keyboard.press('Escape');
					assert.equal(await page.evaluate(() => document.activeElement.id), 'toc-btn');
				}
			},
			{
				// The search field is a combobox: the arrows move the highlight
				// onto an option it names as its active descendant, so a screen
				// reader announces each one (WCAG 4.1.2).
				name: 'arrow-highlight',
				enter: async (page) => {
					const active = () =>
						page.evaluate(() => {
							const search = document.getElementById('search');
							const option = document.getElementById(
								search.getAttribute('aria-activedescendant') || ''
							);
							return option
								? [
										search.getAttribute('role'),
										option.getAttribute('role'),
										option.getAttribute('aria-selected'),
										option.dataset.id,
										search
											.getAttribute('aria-controls')
											.split(' ')
											.includes(option.parentElement.id)
									]
								: null;
						});
					await page.focus('#search');
					// Taking the focus, the field is read as itself (its name and role),
					// not as the highlighted option: it names none until a key moves it.
					assert.equal(await active(), null, 'The focused search field names no option yet');
					const first = await page
						.locator('#list [role="option"][aria-selected="true"]')
						.getAttribute('data-id');
					await page.keyboard.press('ArrowDown');
					const next = await active();
					assert.ok(next, 'The search field names the option the arrow highlighted');
					assert.deepEqual(next.slice(0, 3), ['combobox', 'option', 'true']);
					assert.equal(next[4], true, 'The field controls the option list box');
					assert.notEqual(next[3], first, 'ArrowDown moves the announced highlight');
					assert.equal(
						await page.locator('#list [role="option"][aria-selected="true"]').count(),
						1,
						'One option is selected at a time'
					);
				}
			},
			{ name: 'text-editor', enter: (page) => page.click('#btn-edit-current') },
			{
				name: 'prompt-editor',
				enter: (page) => page.click('#list .row[data-id="llm_prompt_prediction"]')
			}
		]
	}
]);
