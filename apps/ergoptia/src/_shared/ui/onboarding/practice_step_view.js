// _shared/ui/onboarding/practice_step_view.js

/**
 * ==============================================================================
 * MODULE: Onboarding Practice Step View
 * DESCRIPTION:
 * Draws the practice step of the first-run wizard: its texts and the result.
 * practice_step.js holds the exercise and its state.
 * ==============================================================================
 */

// eslint-disable-next-line no-unused-vars
var OnboardingPracticeStepView = {
	// Unicode isolates: a Latin trigger keeps its order inside a right-to-left sentence.
	ISOLATE_START: '\u2068',
	ISOLATE_END: '\u2069',

	translate: null,

	/**
	 * Writes a translated text whose placeholders are isolated values.
	 * @param {string} id Element id.
	 * @param {string} key Locale key.
	 * @param {Array<string>} values
	 */
	put: function (id, key, values) {
		var view = this;
		document.getElementById(id).textContent = values.reduce(function (filled, value, index) {
			return filled
				.split('{' + (index + 1) + '}')
				.join(view.ISOLATE_START + value + view.ISOLATE_END);
		}, this.translate(key));
	},

	/**
	 * Draws the step in the wizard's language.
	 * @param {function(string): string} t The wizard's translator.
	 * @param {string} typed What the user types.
	 * @param {string} magicKey The character the button types.
	 * @param {string} output What it becomes.
	 */
	draw: function (t, typed, magicKey, output) {
		this.translate = t;
		this.put('practice-title', 'onboarding.practice.title', []);
		this.put('practice-desc', 'onboarding.practice.description', [typed, output]);
		this.put('practice-label', 'onboarding.practice.field', []);
		this.put('practice-insert', 'onboarding.practice.insert', [magicKey]);
		this.put('practice-note', 'onboarding.practice.note', []);
	},

	/**
	 * Says the result, or clears it.
	 * @param {boolean} done
	 * @param {string} typed
	 * @param {string} output
	 */
	drawResult: function (done, typed, output) {
		if (done) this.put('practice-result', 'onboarding.practice.success', [typed, output]);
		else document.getElementById('practice-result').textContent = '';
	}
};
