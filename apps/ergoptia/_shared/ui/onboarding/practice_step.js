// _shared/ui/onboarding/practice_step.js

/**
 * ==============================================================================
 * MODULE: Onboarding Practice Step
 * DESCRIPTION:
 * The step that closes the first-run wizard on Windows, macOS and Linux when the
 * answers turn the hotstrings on: the user types one shipped hotstring and sees
 * it become its text.
 *
 * FEATURES & RATIONALE:
 * 1. A rehearsal, and said so: the answers take effect once the wizard has
 *    finished, so the page expands the trigger itself. On a later run the
 *    driver may already do it: a field holding the text counts the same.
 * 2. Never in the way: it asks nothing, saves nothing and the Finish button
 *    stays as it is, so finishing at once skips it.
 * 3. The magic key may be missing from the keyboard until a layout is
 *    emulated: a button types it, which also serves whoever cannot reach it.
 * 4. The hotstring comes from the catalogue ([onboarding.practice] of the
 *    manifest): it is one the setup really turns on.
 * practice_step_view.js draws it.
 * ==============================================================================
 */

/* global OnboardingPracticeStepView */
// eslint-disable-next-line no-unused-vars
var OnboardingPracticeStep = (function () {
	'use strict';

	var STEP_ID = 'practice';

	var _exercise = null;
	var _typed = '';
	var _magicKey = '';
	var _done = false;

	var _field = document.getElementById('practice-input');

	/**
	 * Starts the exercise over.
	 * @param {string} magicKey The chosen character, typed for the marker.
	 */
	function restart(magicKey) {
		_magicKey = magicKey;
		_typed = _exercise.trigger.split(_exercise.marker).join(magicKey);
		_done = false;
		_field.value = '';
	}

	/** Expands the trigger at the end of the field, as the application will. */
	function check() {
		if (_field.value.slice(-_typed.length) === _typed) {
			_field.value = _field.value.slice(0, -_typed.length) + _exercise.output;
		}
		_done = _field.value.slice(-_exercise.output.length) === _exercise.output;
		OnboardingPracticeStepView.drawResult(_done, _typed, _exercise.output);
	}

	/**
	 * Takes the platform's exercise, for a fresh wizard.
	 * @param {{page: string, path: string, trigger: string, marker: string, output: string}} exercise
	 */
	function reset(exercise) {
		_exercise = exercise;
		restart(exercise.marker);
	}

	/**
	 * Whether the answers turn the practised hotstring on.
	 * @param {Object<string, {answer: boolean, checked: Object}>} states Page states by id.
	 * @returns {boolean}
	 */
	function offered(states) {
		var state = states[_exercise.page];
		return state.answer && state.checked[_exercise.path] === true;
	}

	/**
	 * Draws the step in the wizard's language.
	 * @param {function(string): string} t The wizard's translator.
	 * @param {string} magicKey The magic key chosen on the hotstrings page.
	 */
	function render(t, magicKey) {
		if (magicKey !== _magicKey) restart(magicKey);
		OnboardingPracticeStepView.draw(t, _typed, _magicKey, _exercise.output);
		OnboardingPracticeStepView.drawResult(_done, _typed, _exercise.output);
	}

	_field.addEventListener('input', check);
	document.getElementById('practice-insert').addEventListener('click', function () {
		_field.value += _magicKey;
		check();
		_field.focus();
	});

	return Object.freeze({
		STEP_ID: STEP_ID,
		reset: reset,
		offered: offered,
		// The page whose magic key the exercise types.
		pageId: function () {
			return _exercise.page;
		},
		render: render
	});
})();
