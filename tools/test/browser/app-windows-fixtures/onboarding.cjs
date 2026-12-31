// tools/test/browser/app-windows-fixtures/onboarding.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures — Onboarding
 * DESCRIPTION:
 * The setup wizard (../app-windows-fixtures.cjs).
 * ==============================================================================
 */

/* global hostCatalogue -- declared in every host function by bindHostGlobals */
'use strict';

const { folderName } = require('../../lib/app-dirs.cjs');
const APP_FOLDER = folderName('windows');

/**
 * Moves the onboarding forward from the language step, as a user presses
 * Next, and optionally answers « Yes » on the page reached.
 * @param {number} steps - Presses of Next.
 * @param {boolean} [answerYes]
 */
function onboardingStep(steps, answerYes) {
	return async (page) => {
		for (let i = 0; i < steps; i++) {
			await page.click('#btn-next');
			// The fake host answers the folder step's requests before the next press.
			await page.evaluate(() => new Promise((resolve) => setTimeout(resolve, 50)));
		}
		if (answerYes) await page.check('#page-yes');
	};
}

module.exports = require('../../lib/app-window-host.cjs').bindHostGlobals({ APP_FOLDER }, [
	{
		id: 'onboarding',
		bridge: 'hsOnboarding',
		host: async function (message) {
			if (!message || typeof message !== 'object') return;
			const root = `C:\\Users\\me\\AppData\\Local\\${APP_FOLDER}\\`;
			if (message.action === 'ready') {
				const strings = await hostCatalogue();
				window.initData({
					locale: window._i18n_locale,
					strings,
					default_config_dir: root,
					empty_config_dir: root,
					locales: [
						{ code: 'en', flag: '🇬🇧', name: 'English' },
						{ code: 'fr', flag: '🇫🇷', name: 'Français' },
						{ code: 'de', flag: '🇩🇪', name: 'Deutsch' }
					],
					config_dir: '',
					current: {},
					metrics_path: root + 'metrics',
					platform: 'windows',
					capabilities: { gesture_registration: true },
					import_detected: [
						{ id: 'espanso', path: 'C:\\Users\\me\\AppData\\Roaming\\espanso\\match' },
						{ id: 'powertoys', path: 'C:\\Users\\me\\AppData\\Local\\default.json' }
					]
				});
			} else if (message.action === 'loadExistingConfig')
				window.applyCurrentValues({ request: message.request, values: {} });
			else if (message.action === 'resolveMetricsPath')
				window.setMetricsPath({ request: message.request, path: root + 'metrics' });
		},
		ready: '#lang-list .lang-item',
		// Language (filled), folder, then pages of the Windows catalogue:
		// tap_holds shortcuts gestures keyboard_layout hotstrings
		// typography llm metrics,
		// the widgets, the import offer, and the hotstring to try.
		states: [
			{ name: 'folder', enter: onboardingStep(1) },
			{ name: 'shortcuts-yes', enter: onboardingStep(3, true) },
			{ name: 'gestures-yes', enter: onboardingStep(4, true) },
			{ name: 'keyboard-layout-yes', enter: onboardingStep(5, true) },
			{ name: 'hotstrings-yes', enter: onboardingStep(6, true) },
			{ name: 'typography-yes', enter: onboardingStep(7, true) },
			{ name: 'metrics-yes', enter: onboardingStep(9, true) },
			{
				// The three widgets shown, their gallery asked for.
				name: 'widgets',
				enter: async (page) => {
					await onboardingStep(10)(page);
					await page.locator('#step-widgets').waitFor();
					await page.click('#widgets-choose');
				}
			},
			{
				// The import offer, its supported tools listed open.
				name: 'import',
				enter: async (page) => {
					await onboardingStep(11)(page);
					await page.locator('#step-import').waitFor();
					await page.click('#import-supported-summary');
					await page.check('#import-yes');
				}
			},
			{
				// The hotstring to try closes the flow once the answers turn it on; its
				// result shows after the button has typed the magic key.
				name: 'practice',
				enter: async (page) => {
					await onboardingStep(6, true)(page);
					await onboardingStep(6)(page);
					await page.locator('#step-practice').waitFor();
					await page.fill('#practice-input', 'gg');
					await page.click('#practice-insert');
					await page.locator('#practice-result:not(:empty)').waitFor();
				}
			}
		]
	}
]);
