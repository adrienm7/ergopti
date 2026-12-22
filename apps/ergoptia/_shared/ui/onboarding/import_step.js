// _shared/ui/onboarding/import_step.js

/**
 * ==============================================================================
 * MODULE: Onboarding Import Step
 * DESCRIPTION:
 * The step after the configuration pages of the first-run wizard on Windows,
 * macOS and Linux, before the practice one when there is one: it offers to
 * bring the snippets and key remaps of another application over. It only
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

/* global HOTSTRING_IMPORT_SOURCES, OnboardingImportStepView */
// eslint-disable-next-line no-unused-vars
var OnboardingImportStep = (function () {
	'use strict';

	var STEP_ID = 'import';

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
	 * Draws the step in the wizard's language.
	 * @param {function(string): string} t The wizard's translator.
	 * @param {boolean} hotstringsOff Whether an earlier answer leaves the
	 *   hotstrings off, which the imported ones would obey.
	 */
	function render(t, hotstringsOff) {
		OnboardingImportStepView.draw(t, hotstringsOff, _detected, _wanted);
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
