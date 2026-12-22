// _shared/ui/onboarding/import_step_view.js

/**
 * ==============================================================================
 * MODULE: Onboarding Import Step View
 * DESCRIPTION:
 * Draws the import step of the first-run wizard: its texts, the tools found on
 * this computer and the ones an import reads, and the answer. import_step.js
 * holds the state it draws.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_SOURCES */
// eslint-disable-next-line no-unused-vars
var OnboardingImportStepView = {
	/**
	 * Fills a list with the names of catalogue rows.
	 * @param {string} id Element id of the list.
	 * @param {Array<{name: string}>} sources
	 */
	fillNames: function (id, sources) {
		var list = document.getElementById(id);
		list.innerHTML = '';
		sources.forEach(function (source) {
			var item = document.createElement('li');
			item.textContent = source.name;
			list.appendChild(item);
		});
	},

	/**
	 * Draws the step in the wizard's language.
	 * @param {function(string): string} t The wizard's translator.
	 * @param {boolean} hotstringsOff Whether an earlier answer leaves the
	 *   hotstrings off, which the imported ones would obey.
	 * @param {Array<{name: string}>} detected The tools found on this computer.
	 * @param {boolean} wanted The answer.
	 */
	draw: function (t, hotstringsOff, detected, wanted) {
		var text = function (id, value) {
			document.getElementById(id).textContent = value;
		};
		// This app's own export is no other application.
		var sources = HOTSTRING_IMPORT_SOURCES.sources.filter(function (source) {
			return source.own !== true;
		});
		text('import-title', t('import.onboarding.title'));
		text('import-desc', t('import.onboarding.description'));
		text('import-detected-label', t('import.onboarding.detected'));
		document.getElementById('import-detected').classList.toggle('hidden', detected.length === 0);
		this.fillNames('import-detected-list', detected);
		text(
			'import-supported-summary',
			t('import.onboarding.supported').split('{count}').join(String(sources.length))
		);
		this.fillNames('import-supported-list', sources);
		text('import-question-label', t('import.onboarding.question'));
		text('import-yes-label', t('import.onboarding.yes'));
		text('import-no-label', t('import.onboarding.no'));
		document.getElementById('import-yes').checked = wanted;
		document.getElementById('import-no').checked = !wanted;
		var off = document.getElementById('import-hotstrings-off');
		off.textContent = hotstringsOff ? t('import.onboarding.hotstrings_off') : '';
		off.classList.toggle('hidden', !hotstringsOff);
		text(
			'import-later',
			t('import.onboarding.later').split('{row}').join(t('menu.hotstrings.import'))
		);
	}
};
