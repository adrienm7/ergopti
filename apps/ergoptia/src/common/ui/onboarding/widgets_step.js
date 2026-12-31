// common/ui/onboarding/widgets_step.js

/**
 * ==============================================================================
 * MODULE: Onboarding Widgets Step
 * DESCRIPTION:
 * The step of the first-run wizard that shows what the widgets of the desktop look
 * like, on Windows, macOS and Linux. It only asks: the host opens their gallery once
 * the setup is finished and the driver has restarted on the saved answers.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing is chosen at the start, and the gallery itself adds nothing: a widget
 *    comes to the desktop only when it is taken there.
 * 2. The picture is no image: the engine of the desktop drew the three widgets
 *    (_generated/widget_examples.js) and the painter of their gallery paints them, so
 *    they follow the language, the appearance and the theme.
 * ==============================================================================
 */

/* global WIDGET_EXAMPLES */
// eslint-disable-next-line no-unused-vars
var OnboardingWidgetsStep = (function () {
	'use strict';

	var STEP_ID = 'widgets';
	var DIGITS_APART = /(\d) (\d)/g;
	var FULL = 100;

	var DARK = window.matchMedia('(prefers-color-scheme: dark)');
	var CONTRAST = window.matchMedia('(prefers-contrast: more), (forced-colors: active)');

	var _wanted = false;
	var _t = null;

	var byId = function (id) {
		return document.getElementById(id);
	};

	/**
	 * A text of a drawing in the wizard's language.
	 * @param {string|{lead: string, key: string, values: Object<string, string>}} text
	 * @param {string} thousand What the language puts between two groups of digits.
	 * @returns {string}
	 */
	function said(text, thousand) {
		var apart = function (digits) {
			return digits.replace(DIGITS_APART, '$1' + thousand + '$2');
		};
		if (typeof text === 'string') return apart(text);
		return Object.keys(text.values).reduce(
			function (sentence, name) {
				return sentence.split('{' + name + '}').join(apart(text.values[name]));
			},
			text.lead + _t(text.key)
		);
	}

	/** Paints the three widgets; the picture is described as a whole. */
	function paint() {
		var look = CONTRAST.matches ? 'contrast' : DARK.matches ? 'dark' : 'light';
		var desk = byId('widgets-desk');
		// « 1 000 »: the language's thousand, of which only the separator is kept.
		var thousand = _t('widgets.thousand').replace(/\d/g, '');
		desk.innerHTML = '';
		desk.setAttribute('aria-label', _t('onboarding.widgets.example'));
		WIDGET_EXAMPLES.forEach(function (example) {
			var holder = document.createElement('figure');
			holder.className = 'desk-widget desk-' + example.name;
			holder.setAttribute('aria-hidden', 'true');
			desk.appendChild(holder);
			var shapes = example.drawing.shapes.map(function (shape) {
				return Object.assign({}, shape, { text: said(shape.text, thousand) });
			});
			window.paintWidget(
				holder,
				Object.assign({}, example.drawing, { shapes: shapes, said: '' }),
				example.colors[look],
				FULL
			);
		});
	}

	/** Shows the answer. */
	function answer() {
		byId('widgets-choose').setAttribute('aria-pressed', String(_wanted));
		byId('widgets-then').textContent = _wanted
			? _t('onboarding.widgets.chosen')
			: _t('onboarding.widgets.later').split('{row}').join(_t('menu.widgets.title'));
	}

	/** Starts the step over for a fresh wizard. */
	function reset() {
		_wanted = false;
	}

	/**
	 * Draws the step in the wizard's language.
	 * @param {function(string): string} t The wizard's translator.
	 */
	function render(t) {
		_t = t;
		byId('widgets-title').textContent = t('onboarding.widgets.title');
		byId('widgets-desc').textContent = t('onboarding.widgets.description');
		byId('widgets-choose').textContent = t('onboarding.widgets.choose');
		paint();
		answer();
	}

	/**
	 * Whether the host opens the gallery once the setup is finished.
	 * @returns {boolean}
	 */
	function wanted() {
		return _wanted;
	}

	byId('widgets-choose').addEventListener('click', function () {
		_wanted = !_wanted;
		answer();
	});
	[DARK, CONTRAST].forEach(function (query) {
		query.addEventListener('change', function () {
			if (_t) paint();
		});
	});

	return Object.freeze({ STEP_ID: STEP_ID, reset: reset, render: render, wanted: wanted });
})();
