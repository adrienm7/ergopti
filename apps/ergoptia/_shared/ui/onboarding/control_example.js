// _shared/ui/onboarding/control_example.js

/**
 * ==============================================================================
 * MODULE: Onboarding Control Example
 * DESCRIPTION:
 * Shows what the chosen value of a page's control makes of a typed text, on the
 * first-run wizard of Windows, macOS and Linux: a text as typed, then its
 * result. The typography page offers its feature that way.
 *
 * FEATURES & RATIONALE:
 * 1. The example shows whatever the answer: it is what the answer is about.
 * 2. A language control is a list of every interface language. It starts from
 *    the wizard's until its setting is configured or the user chooses; a feature
 *    already on keeps the value in force.
 * 3. The texts come from the feature's own data, through the generated
 *    catalogue, and the feature's tests type them.
 * ==============================================================================
 */

// eslint-disable-next-line no-unused-vars
var OnboardingControlExample = {
	/**
	 * Whether a control's setting, or the feature it belongs to, is configured.
	 * @param {object} page
	 * @param {object} control
	 * @param {Object<string, *>} current The configuration in force.
	 * @returns {boolean}
	 */
	configured: function (page, control, current) {
		if (page.master && current[page.master.path] === true) return true;
		return control.choices[0].writes.some(function (write) {
			return Object.prototype.hasOwnProperty.call(current, write.path);
		});
	},

	/**
	 * Starts the page's language controls from the wizard's language, again
	 * after a language change, until the user chooses.
	 * @param {object} page
	 * @param {object} state Page state; `followed` holds the values set here.
	 * @param {string} locale The selected locale code.
	 * @param {Object<string, *>} current The configuration in force.
	 */
	followLocale: function (page, state, locale, current) {
		var self = this;
		(page.controls || []).forEach(function (control) {
			if (control.kind !== 'language' || self.configured(page, control, current)) return;
			state.followed = state.followed || {};
			var last = state.followed[control.id];
			if (last !== undefined && state.controls[control.id] !== last) return;
			state.followed[control.id] = locale;
			state.controls[control.id] = locale;
		});
	},

	/**
	 * Adds the list of a language control: the languages under their own names.
	 * @param {HTMLElement} group
	 * @param {string} text The label.
	 * @param {object} control
	 * @param {object} state Page state.
	 * @param {boolean} disabled
	 */
	addList: function (group, text, control, state, disabled) {
		var list = document.createElement('select');
		list.id = 'control-' + control.id;
		list.disabled = disabled;
		control.choices.forEach(function (choice) {
			var option = document.createElement('option');
			option.value = choice.value;
			option.textContent = choice.name;
			list.appendChild(option);
		});
		list.value = state.controls[control.id];
		var self = this;
		// Only the example is redrawn: the list keeps the focus while arrows walk it.
		list.addEventListener('change', function () {
			state.controls[control.id] = list.value;
			self.draw(self.translator, self.page, state);
		});
		var label = document.createElement('label');
		label.className = 'question-label';
		label.htmlFor = list.id;
		label.textContent = text;
		group.classList.add('language-list');
		group.appendChild(label);
		group.appendChild(list);
	},

	/**
	 * Adds one labelled text to the example.
	 * @param {HTMLElement} box
	 * @param {string} label
	 * @param {string} text
	 * @param {string} language The language of the text.
	 */
	addText: function (box, label, text, language) {
		var term = document.createElement('dt');
		term.textContent = label;
		var detail = document.createElement('dd');
		// The text keeps its own direction and stays under its label (Arabic, Hebrew).
		var typed = document.createElement('bdi');
		typed.setAttribute('lang', language);
		typed.textContent = text;
		detail.appendChild(typed);
		box.appendChild(term);
		box.appendChild(detail);
	},

	/**
	 * Draws the example of the page's control that has one, or hides the box.
	 * @param {function(string): string} t The wizard's translator.
	 * @param {object} page
	 * @param {object} state
	 */
	draw: function (t, page, state) {
		this.translator = t;
		this.page = page;
		var box = document.getElementById('page-example');
		box.innerHTML = '';
		var self = this;
		(page.controls || []).forEach(function (control) {
			if (!control.example_labels) return;
			// A stored value outside the choices has no example to show.
			var chosen = control.choices.filter(function (choice) {
				return choice.value === state.controls[control.id];
			})[0];
			if (!chosen) return;
			self.addText(box, t(control.example_labels.typed_key), chosen.example.typed, chosen.value);
			self.addText(box, t(control.example_labels.shown_key), chosen.example.shown, chosen.value);
		});
		box.classList.toggle('hidden', box.children.length === 0);
	}
};
