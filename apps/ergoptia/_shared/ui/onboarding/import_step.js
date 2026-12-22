// _shared/ui/onboarding/import_step.js

/**
 * ==============================================================================
 * MODULE: Onboarding Import Step
 * DESCRIPTION:
 * The last step of the first-run wizard on Windows, macOS and Linux: it offers
 * to bring the snippets and key remaps of another application over. It only
 * asks: the host opens the import dialog of the personal hotstrings editor
 * (_shared/ui/hotstring_import/wizard.js) once the setup is finished and the
 * driver has restarted on the saved answers.
 *
 * FEATURES & RATIONALE:
 * 1. Never in the way: the answer starts at No like every question of the
 *    wizard, and neither answer can refuse the Finish button.
 * 2. The tools the host found on this computer are named, from the ids it
 *    passes as import_detected and the names of the import catalogue
 *    (_generated/hotstring_import_sources.js). A host that found nothing, or
 *    could not look, only loses that list.
 * 3. Self-contained: script.js gives it the translator and reads its answer;
 *    nothing here touches the configuration pages.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_SOURCES */
// eslint-disable-next-line no-unused-vars
var OnboardingImportStep = (function () {
	'use strict';

	var STEP_ID = 'import';
	// Locale key of the tray row that opens the same import later.
	var MENU_ROW_KEY = 'menu.hotstrings.import';

	var _detected = [];
	var _wanted = false;

	/**
	 * Starts the step over for a fresh wizard.
	 * @param {*} detected The host's import_detected: [{id, path}], or anything
	 *   else when it could not look.
	 */
	function reset(detected) {
		_wanted = false;
		var found = {};
		(Array.isArray(detected) ? detected : []).forEach(function (entry) {
			if (entry && typeof entry.id === 'string') found[entry.id] = true;
		});
		_detected = HOTSTRING_IMPORT_SOURCES.sources.filter(function (source) {
			return found[source.id] === true;
		});
	}

	/**
	 * Fills a list with the names of catalogue rows.
	 * @param {string} id Element id of the list.
	 * @param {Array<{name: string}>} sources
	 */
	function _fillNames(id, sources) {
		var list = document.getElementById(id);
		list.innerHTML = '';
		sources.forEach(function (source) {
			var item = document.createElement('li');
			item.textContent = source.name;
			list.appendChild(item);
		});
	}

	/**
	 * Draws the step in the wizard's language.
	 * @param {function(string): string} t The wizard's translator.
	 * @param {boolean} hotstringsOff Whether an earlier answer leaves the
	 *   hotstrings off, which the imported ones would obey.
	 */
	function render(t, hotstringsOff) {
		var text = function (id, value) {
			document.getElementById(id).textContent = value;
		};
		var sources = HOTSTRING_IMPORT_SOURCES.sources;
		text('import-title', t('import.onboarding.title'));
		text('import-desc', t('import.onboarding.description'));
		text('import-detected-label', t('import.onboarding.detected'));
		document.getElementById('import-detected').classList.toggle('hidden', _detected.length === 0);
		_fillNames('import-detected-list', _detected);
		text(
			'import-supported-summary',
			t('import.onboarding.supported').split('{count}').join(String(sources.length))
		);
		_fillNames('import-supported-list', sources);
		text('import-question-label', t('import.onboarding.question'));
		text('import-yes-label', t('import.onboarding.yes'));
		text('import-no-label', t('import.onboarding.no'));
		document.getElementById('import-yes').checked = _wanted;
		document.getElementById('import-no').checked = !_wanted;
		var off = document.getElementById('import-hotstrings-off');
		off.textContent = hotstringsOff ? t('import.onboarding.hotstrings_off') : '';
		off.classList.toggle('hidden', !hotstringsOff);
		text('import-later', t('import.onboarding.later').split('{row}').join(t(MENU_ROW_KEY)));
	}

	/**
	 * Whether the host opens the import dialog once the setup is finished.
	 * @returns {boolean}
	 */
	function wanted() {
		return _wanted;
	}

	['import-yes', 'import-no'].forEach(function (id) {
		document.getElementById(id).addEventListener('change', function () {
			_wanted = document.getElementById('import-yes').checked;
		});
	});

	return Object.freeze({ STEP_ID: STEP_ID, reset: reset, render: render, wanted: wanted });
})();
