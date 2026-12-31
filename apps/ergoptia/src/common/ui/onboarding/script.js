// common/ui/onboarding/script.js

/* global OnboardingControlExample, OnboardingImportStep, OnboardingPracticeStep, OnboardingWidgetsStep */

// =======================================
// =======================================
// ======= 1/ Constants and state ========
// =======================================
// =======================================

// Supported locales, replaced by the host's list (initData.locales) before the
// first render so the wizard and every tray language menu share one order.
var LOCALES = [
	{ code: 'en', flag: '🇬🇧', name: 'English' },
	{ code: 'fr', flag: '🇫🇷', name: 'Français' }
];

// Locale shown until the host names the current one.
var DEFAULT_LOCALE_CODE = 'en';

// The catalogue format this page renders; generated with the same number by
// tools/codegen/settings/codegen-onboarding-catalogue.cjs.
var CATALOGUE_SCHEMA_VERSION = 1;

// Steps that precede the configuration pages.
var STEP_LANGUAGE = 'language';
var STEP_CONFIG = 'config';

// The configuration page whose category switch gates every hotstring.
var HOTSTRINGS_PAGE = 'hotstrings';

// Radio value of the custom trigger-character row.
// The default trigger the driver resolved from its layout, "" when none was passed.
var _magicKeyDefault;
var CUSTOM_MAGIC_VALUE = '__custom__';

// Locale strings injected by the host (initData / applyStrings).
var _strings = {};

// Wizard state.
var _selectedLocale = DEFAULT_LOCALE_CODE;
var _platform = '';
// What the host can do beyond persisting answers: { gesture_registration, and any runtime
// capability a control names (true, or the locale key of the reason it is missing) }.
var _capabilities = null;
var _pages = [];
var _steps = [STEP_LANGUAGE, STEP_CONFIG];
var _stepIndex = 0;
var _configDir;
// Folder the native host commits to when the folder input is empty.
var _emptyConfigDir;
var _loadedDir;
var _requestedDir;
var _configPending;
var _current = {};
var _pageState = {};

// Metrics store path named by the consent text, resolved by the host for the
// folder chosen on the config step. Replies carrying an older request number
// belong to a folder the user has since changed and are dropped.
var _metricsPath;
var _metricsRequest = 0;

// Request number of the latest loadExistingConfig; older replies are dropped.
var _configRequest = 0;

// makeHostBridge probes WebView2 (Windows) first and returns synchronously.
var _post = makeHostBridge('hsOnboarding');

// ======================================
// ======================================
// ======= 2/ Labels ====================
// ======================================
// ======================================

/**
 * Returns the translated string for key, or the key itself when missing.
 * @param {string} key
 * @returns {string}
 */
function _t(key) {
	return _strings[key] || key;
}

/**
 * Resolves one catalogue label segment in the selected locale: a locale key, a
 * literal, a data-file translation, or a template filled with labels.
 * @param {{key?: string, text?: string, text_ref?: string, template?: string,
 *   args?: Array<Array<object>>}} segment
 * @returns {string}
 */
function _segment(segment) {
	if (typeof segment.key === 'string') return _t(segment.key);
	if (typeof segment.text === 'string') return segment.text;
	if (typeof segment.template === 'string') {
		return _format(_t(segment.template), segment.args.map(_label));
	}
	var translations = _catalogue().texts[segment.text_ref];
	return translations && translations[_selectedLocale]
		? translations[_selectedLocale]
		: segment.text_ref;
}

/**
 * Joins a catalogue label.
 * @param {Array<object>} segments
 * @returns {string}
 */
function _label(segments) {
	return segments.map(_segment).join('');
}

/**
 * What a checklist item shows: the trigger it binds and the action it imports,
 * or its one label when it imports no action. A key the user configured shows
 * only its name: the page keeps that setting, not the recommended action.
 * @param {object} item
 * @returns {{text: string}|{trigger: string, action: string}}
 */
function _itemParts(item) {
	var name = _label(item.label);
	if (_customised(item)) return { text: _format(_t('onboarding.checklist.customised'), [name]) };
	if (!item.value_label) return { text: name };
	return { trigger: name, action: _label(item.value_label) };
}

/**
 * Fills the {n} placeholders of a translated template literally.
 * @param {string} template
 * @param {Array<string|number>} values
 * @returns {string}
 */
function _format(template, values) {
	var out = template;
	values.forEach(function (value, index) {
		out = out.split('{' + (index + 1) + '}').join(String(value));
	});
	return out;
}

// ======================================
// ======================================
// ======= 3/ Catalogue model ===========
// ======================================
// ======================================

/**
 * The generated catalogue, refusing a missing or foreign-format one.
 * @returns {object}
 */
function _catalogue() {
	var catalogue = window.ONBOARDING_CATALOGUE;
	if (!catalogue || catalogue.schema_version !== CATALOGUE_SCHEMA_VERSION) {
		throw new Error('onboarding catalogue is missing or has an unsupported format');
	}
	return catalogue;
}

/**
 * Structural equality over configuration values.
 * @param {*} left
 * @param {*} right
 * @returns {boolean}
 */
function _sameValue(left, right) {
	return JSON.stringify(left) === JSON.stringify(right);
}

/**
 * The configuration value currently in force at a path.
 * @param {{path: string, default: *}} entry
 * @returns {*}
 */
function _currentValue(entry) {
	return Object.prototype.hasOwnProperty.call(_current, entry.path)
		? _current[entry.path]
		: entry.default;
}

/**
 * Whether an importable entry (item or file switch) is already on.
 * @param {{path: string, value: *, default: *}} entry
 * @returns {boolean}
 */
function _currentlyOn(entry) {
	if (entry.member) return _otherMembers(entry).length < _currentValue(entry).length;
	return _sameValue(_currentValue(entry), entry.value);
}

/** The list in force without the member a tick adds: they are the user's own. */
function _otherMembers(entry) {
	return [].concat(_currentValue(entry)).filter(function (member) {
		return member !== entry.member;
	});
}

/** What an item's tick writes: its value, or the list with or without its member. */
function _itemValue(item, wanted) {
	if (!item.member) return wanted ? item.value : item.default;
	return _otherMembers(item)
		.concat(wanted ? item.value : [])
		.sort();
}

/**
 * Whether an item may only be added and its key is already configured: a
 * tap-hold key set to its recommendation or customised by the user. The page
 * shows such a key as it is and never imports over it.
 * @param {object} item
 * @returns {boolean}
 */
function _locked(item) {
	return (
		item.customised_value !== undefined && Object.prototype.hasOwnProperty.call(_current, item.path)
	);
}

/**
 * Whether an item holds the user's own setting rather than the recommendation.
 * @param {object} item
 * @returns {boolean}
 */
function _customised(item) {
	return item.customised_value !== undefined && _current[item.path] === item.customised_value;
}

/**
 * Visits every checklist item of a group tree.
 * @param {Array<object>} groups
 * @param {function(object): void} visit
 */
function _eachItem(groups, visit) {
	groups.forEach(function (group) {
		(group.items || []).forEach(visit);
		_eachItem(group.groups || [], visit);
	});
}

/**
 * Visits every group that persists a switch of its own (a hotstring file).
 * @param {Array<object>} groups
 * @param {function(object): void} visit
 */
function _eachGate(groups, visit) {
	groups.forEach(function (group) {
		if (typeof group.path === 'string') visit(group);
		_eachGate(group.groups || [], visit);
	});
}

/**
 * Counts the checked and total items below a group.
 * @param {object} group
 * @param {object} state Page state.
 * @returns {{checked: number, total: number}}
 */
function _countItems(group, state) {
	var counts = { checked: 0, total: 0 };
	_eachItem([group], function (item) {
		counts.total += 1;
		if (state.checked[item.path]) counts.checked += 1;
	});
	return counts;
}

/**
 * Builds a page's answer from the configuration in force: the question starts
 * at the category switch's value (No when absent), or at the state its host
 * reports where no config.toml switch exists, and every item at whether it is
 * already imported.
 * @param {object} page
 * @returns {object}
 */
function _initialState(page) {
	var state = {
		checked: {},
		magic: null,
		custom: '',
		magicChanged: false
	};
	var configured = false;
	_eachItem(page.groups, function (item) {
		var on = _currentlyOn(item);
		state.checked[item.path] = on;
		if (on || _locked(item)) configured = true;
	});
	if (page.master) state.answer = _currentValue(page.master) === true;
	else if (page.state) state.answer = _currentValue(page.state) === true;
	else state.answer = configured;
	// An existing selection is shown as it is; only a page with nothing
	// configured yet receives the recommendation when its question turns to Yes.
	state.prefilled = configured;
	if (page.magic_key && Object.prototype.hasOwnProperty.call(_current, page.magic_key.path)) {
		state.magic = _current[page.magic_key.path];
	}
	// Persistent controls start at the values in force, never at a
	// recommendation: a new installation emulates nothing and reorders nothing.
	state.controls = {};
	(page.controls || []).forEach(function (control) {
		state.controls[control.id] = _controlValueInForce(control);
	});
	return state;
}

/**
 * The choice of a control whose writes all hold in the configuration in force,
 * or null when none does (a registry layout chosen in the layout manager).
 * @param {object} control
 * @returns {*}
 */
function _controlValueInForce(control) {
	if (!control.available) return null;
	for (var i = 0; i < control.choices.length; i++) {
		var choice = control.choices[i];
		var holds = choice.writes.every(function (write) {
			return _sameValue(_currentValue(write), write.value);
		});
		if (holds) return choice.value;
	}
	return null;
}

/**
 * The choice record of a control for a value, or null.
 * @param {object} control
 * @param {*} value
 * @returns {object|null}
 */
function _controlChoice(control, value) {
	for (var i = 0; i < control.choices.length; i++) {
		if (_sameValue(control.choices[i].value, value)) return control.choices[i];
	}
	return null;
}

/** Rebuilds every page's state from the configuration in force. */
function _resetStates() {
	_pageState = {};
	_pages.forEach(function (page) {
		_pageState[page.id] = _initialState(page);
	});
}

/**
 * Sets a page's answer, applying the recommendation the first time it turns Yes.
 * @param {object} page
 * @param {boolean} answer
 */
function _setAnswer(page, answer) {
	var state = _pageState[page.id];
	state.answer = answer;
	if (answer && !state.prefilled) {
		// Nothing is locked here: a locked item counts as configured, hence prefilled.
		_eachItem(page.groups, function (item) {
			state.checked[item.path] = item.recommended === true;
		});
		state.prefilled = true;
	}
}

/**
 * Whether a page asks its question: a category switch or something to import.
 * @param {object} page
 * @returns {boolean}
 */
function _asks(page) {
	return !!page.master || page.groups.length > 0;
}

/**
 * The trigger character a page proposes when the configuration names none: the
 * default the driver resolved from its layout (common/hotstrings/data/magic_key.json:
 * ù on AZERTY, ; on QWERTY, ★ elsewhere), which the host passes as
 * magic_key_default. The page never guesses it from a layout name.
 * @param {object} choice The page's magic_key descriptor.
 * @returns {string}
 */
function _contextMagicKey(choice) {
	return _magicKeyDefault || choice.recommended;
}

/**
 * The trigger character currently chosen on a page, or "" for an empty custom entry.
 * @param {object} page
 * @returns {string}
 */
function _magicValue(page) {
	var state = _pageState[page.id];
	if (state.magic === CUSTOM_MAGIC_VALUE) return state.custom.trim();
	if (typeof state.magic === 'string') return state.magic;
	return _contextMagicKey(page.magic_key);
}

/**
 * The value a page's sub-switch takes from the answers, or null when they leave
 * it alone. It follows only what the answers change against the values in
 * force: off when the answer turns a category switch in force from Yes to No,
 * as that switch once turned those items off, and on when the answer imports
 * one of its items that was not on. Ordinary pages leave a first No and a Yes
 * importing nothing new unwritten. An independent sub-switch (the catalogue
 * says so: Linux ordered pairs) is its own master: every No disables it,
 * including a first run or an already-off category master. A Yes importing
 * nothing preserves the tray choice.
 * @param {object} page
 * @param {object} state Page state.
 * @returns {boolean|null}
 */
function _subSwitchValue(page, state) {
	// An independent sub-switch is its own master: No also covers a first run
	// and existing items while the category master is already off.
	if (!state.answer)
		return page.sub_switch.independent || _currentValue(page.master) === true ? false : null;
	var governed = {};
	page.sub_switch.items.forEach(function (itemPath) {
		governed[itemPath] = true;
	});
	var newlyImported = false;
	_eachItem(page.groups, function (item) {
		if (governed[item.path] && state.checked[item.path] === true && !_currentlyOn(item)) {
			newlyImported = true;
		}
	});
	return newlyImported ? true : null;
}

/**
 * The manifest paths and values the answers change. The category switch is
 * always explicit; items are written only where the answer differs from the
 * configuration in force, so a value set elsewhere is never overwritten by a
 * checklist the user left alone.
 * @returns {Array<{path: string, value: *}>}
 */
function _operations() {
	var operations = [];
	_pages.forEach(function (page) {
		var state = _pageState[page.id];
		if (page.master) operations.push({ path: page.master.path, value: state.answer });
		if (page.sub_switch) {
			var subSwitch = _subSwitchValue(page, state);
			if (subSwitch !== null) operations.push({ path: page.sub_switch.path, value: subSwitch });
		}
		if (!state.answer) return;
		// A control writes only the paths its choice changes against the values
		// in force; a control left as it was writes nothing.
		(page.controls || []).forEach(function (control) {
			var choice = _controlState(control).available
				? _controlChoice(control, state.controls[control.id])
				: null;
			if (!choice) return;
			choice.writes.forEach(function (write) {
				if (!_sameValue(_currentValue(write), write.value)) {
					operations.push({ path: write.path, value: write.value });
				}
			});
		});
		_eachItem(page.groups, function (item) {
			var wanted = state.checked[item.path] === true;
			if (wanted !== _currentlyOn(item)) {
				operations.push({ path: item.path, value: _itemValue(item, wanted) });
			}
		});
		_eachGate(page.groups, function (gate) {
			var wanted = _countItems(gate, state).checked > 0;
			if (wanted !== _currentlyOn(gate)) {
				operations.push({ path: gate.path, value: wanted ? gate.value : gate.default });
			}
		});
		// An outdated stored value is preserved until the trigger itself is
		// edited, and an untouched choice stays sparse: the driver's layout
		// default then applies, as the page proposed it.
		if (page.magic_key && state.magicChanged) {
			var chosen = _magicValue(page);
			if (chosen !== _currentValue(page.magic_key)) {
				operations.push({ path: page.magic_key.path, value: chosen });
			}
		}
	});
	return operations;
}

// ======================================
// ======================================
// ======= 4/ Step navigation ===========
// ======================================
// ======================================

/**
 * The configuration page shown at a step index, or null.
 * @param {number} index
 * @returns {object|null}
 */
function _pageAt(index) {
	var id = _steps[index];
	for (var i = 0; i < _pages.length; i++) {
		if (_pages[i].id === id) return _pages[i];
	}
	return null;
}

/**
 * Whether the answers leave the hotstrings off, imported ones included. A
 * platform without a category switch (Linux) never does.
 * @returns {boolean}
 */
function _hotstringsOff() {
	return _pages.some(function (page) {
		return page.id === HOTSTRINGS_PAGE && !!page.master && !_pageState[page.id].answer;
	});
}

/**
 * Draws one dot per step, marking the done and active ones. The bar is a
 * progress bar for assistive technology: « Step 3 of 8 », where the dots
 * alone told it nothing.
 */
function _renderStepBar() {
	var bar = document.getElementById('step-bar');
	bar.innerHTML = '';
	bar.setAttribute('role', 'progressbar');
	// A progress bar needs a name of its own (WCAG 4.1.2): the wizard's.
	bar.setAttribute('aria-label', _t('onboarding.window_title'));
	bar.setAttribute('aria-valuemin', '1');
	bar.setAttribute('aria-valuemax', String(_steps.length));
	bar.setAttribute('aria-valuenow', String(_stepIndex + 1));
	bar.setAttribute(
		'aria-valuetext',
		_t('onboarding.step_progress')
			.replace('{1}', String(_stepIndex + 1))
			.replace('{2}', String(_steps.length))
	);
	_steps.forEach(function (_id, index) {
		var dot = document.createElement('li');
		dot.className = 'step-dot';
		dot.setAttribute('aria-hidden', 'true');
		if (index < _stepIndex) dot.classList.add('done');
		else if (index === _stepIndex) dot.classList.add('active');
		bar.appendChild(dot);
	});
}

/**
 * Shows or clears the refusal of a custom trigger character, in words beside
 * the red edge (WCAG 1.4.1, 3.3.1).
 * @param {HTMLInputElement} input
 * @param {number} maxCharacters
 * @param {boolean} invalid
 */
function _setMagicInvalid(input, maxCharacters, invalid) {
	var message = document.getElementById('page-magic-error');
	input.classList.toggle('invalid', invalid);
	if (invalid) {
		message.textContent = _t('onboarding.magic_key.invalid').replace('{1}', String(maxCharacters));
		input.setAttribute('aria-invalid', 'true');
		input.setAttribute('aria-describedby', 'page-magic-error');
	} else {
		message.textContent = '';
		input.removeAttribute('aria-invalid');
		input.removeAttribute('aria-describedby');
	}
	message.classList.toggle('hidden', !invalid);
}

/**
 * The configuration page whose magic key the practice step types.
 * @returns {object}
 */
function _practisedPage() {
	return _pages.filter(function (page) {
		return page.id === OnboardingPracticeStep.pageId();
	})[0];
}

/**
 * The steps the answers ask for. The practice step closes the flow, and only
 * when they turn its hotstring on: it is the last one, so its coming and going
 * moves no other step.
 */
function _refreshSteps() {
	_steps = [STEP_LANGUAGE, STEP_CONFIG].concat(
		_pages.map(function (page) {
			return page.id;
		}),
		// Every platform shows the widgets and asks the import offer, whatever its pages.
		OnboardingWidgetsStep.STEP_ID,
		OnboardingImportStep.STEP_ID,
		OnboardingPracticeStep.offered(_pageState) ? [OnboardingPracticeStep.STEP_ID] : []
	);
}

/** Shows the current step and its footer buttons. */
function _render() {
	_refreshSteps();
	var step = _steps[_stepIndex];
	document.getElementById('step-language').classList.toggle('hidden', step !== STEP_LANGUAGE);
	document.getElementById('step-config').classList.toggle('hidden', step !== STEP_CONFIG);
	var page = _pageAt(_stepIndex);
	document.getElementById('step-page').classList.toggle('hidden', !page);
	var showing = step === OnboardingWidgetsStep.STEP_ID;
	document.getElementById('step-widgets').classList.toggle('hidden', !showing);
	var importing = step === OnboardingImportStep.STEP_ID;
	document.getElementById('step-import').classList.toggle('hidden', !importing);
	var practising = step === OnboardingPracticeStep.STEP_ID;
	document.getElementById('step-practice').classList.toggle('hidden', !practising);
	if (step === STEP_LANGUAGE) _renderLanguage();
	else if (step === STEP_CONFIG) _renderConfig();
	else if (showing) OnboardingWidgetsStep.render(_t);
	else if (importing) OnboardingImportStep.render(_t, _hotstringsOff());
	else if (practising) OnboardingPracticeStep.render(_t, _magicValue(_practisedPage()));
	else _renderPage(page);
	_renderStepBar();
	var back = document.getElementById('btn-back');
	back.textContent = _t('onboarding.back');
	back.classList.toggle('hidden', _stepIndex === 0);
	var last = _stepIndex === _steps.length - 1;
	var next = document.getElementById('btn-next');
	next.disabled = _configPending && !!page;
	next.textContent = _t(
		next.disabled ? 'common.loading' : last ? 'onboarding.finish' : 'onboarding.next'
	);
	document.title = _t('onboarding.welcome.title');
}

/**
 * Moves to a step.
 * @param {number} index
 */
function _go(index) {
	_stepIndex = index;
	_render();
	var scroller = document.getElementById('step-scroll');
	if (scroller) scroller.scrollTop = 0;
}

// ======================================
// ======================================
// ======= 5/ Step renderers ============
// ======================================
// ======================================

/** Builds the language list and pre-selects the current locale. */
function _renderLanguage() {
	var list = document.getElementById('lang-list');
	list.innerHTML = '';
	LOCALES.forEach(function (loc) {
		// A button the keyboard reaches and a screen reader names as pressed or
		// not: the rows were plain blocks only a pointer could choose (WCAG 2.1.1).
		var row = document.createElement('button');
		row.type = 'button';
		row.className = 'lang-item' + (loc.code === _selectedLocale ? ' selected' : '');
		row.setAttribute('aria-pressed', loc.code === _selectedLocale ? 'true' : 'false');
		row.dataset.code = loc.code;

		var flag = document.createElement('span');
		flag.className = 'lang-flag';
		// The flag only decorates the language's name, which is read.
		flag.setAttribute('aria-hidden', 'true');
		// Windows has no flag-emoji font, so its host injects a flag_url.
		if (loc.flag_url) {
			var flagImg = document.createElement('img');
			flagImg.className = 'lang-flag-img';
			flagImg.src = loc.flag_url;
			flagImg.alt = '';
			flag.appendChild(flagImg);
		} else {
			flag.textContent = loc.flag;
		}

		var name = document.createElement('span');
		name.className = 'lang-name';
		name.textContent = loc.name;

		row.appendChild(flag);
		row.appendChild(name);
		row.addEventListener('click', function () {
			_selectedLocale = loc.code;
			_renderLanguage();
			// The host answers with applyStrings for the previewed locale.
			_post({ action: 'previewLocale', locale: loc.code });
		});
		list.appendChild(row);
	});
	var selected = list.querySelector('.lang-item.selected');
	if (selected) selected.scrollIntoView({ block: 'nearest' });
	// The step's name is its heading, as on every later step: the window title
	// already names the product and the wizard.
	document.getElementById('language-title').textContent = _t('onboarding.welcome.heading');
	_renderReading();
}

// The reading choices offered above the languages, by a11y_prefs.js name;
// each list is #reading-<name>, labelled by #reading-<name>-label.
var READING_CHOICES = ['font', 'spacing'];

/**
 * Fills the reading choices above the languages: each list offers the values
 * of a11y_prefs.js and shows the window's current one (its host's seed).
 */
function _renderReading() {
	var prefs = window.ErgoptiA11yPrefs;
	var current = prefs.read();
	READING_CHOICES.forEach(function (name) {
		var key = 'menu.configuration.reading_' + name;
		var select = document.getElementById('reading-' + name);
		document.getElementById('reading-' + name + '-label').textContent = _t(key);
		select.innerHTML = '';
		prefs.PREFERENCES[name].values.forEach(function (value) {
			var option = document.createElement('option');
			option.value = value;
			option.textContent = _t(key + '.' + value);
			select.appendChild(option);
		});
		select.value = current[name] || prefs.PREFERENCES[name].values[0];
	});
}

/**
 * Applies a reading choice to this window at once and asks the host to save
 * it as the Configuration menu does; the host then pushes it to every open
 * window, this one included (with the font inlined where the page has no
 * address to link it from).
 * @param {string} name The a11y_prefs.js name of the choice.
 * @param {string} value The chosen value.
 */
function _chooseReading(name, value) {
	var prefs = window.ErgoptiA11yPrefs;
	var choices = prefs.read();
	choices[name] = value;
	prefs.receiveHost(choices);
	_post({ action: 'setReadingPreference', name: name, value: value });
}

/** Refreshes the configuration-folder step from the answers. */
function _renderConfig() {
	document.getElementById('config-title').textContent = _t('dialog.config_folder.title');
	document.getElementById('config-desc').textContent = _t('dialog.config_folder.label');
	document.getElementById('config-hint').textContent = _t('onboarding.config_folder.hint')
		.split('{1}')
		.join(_emptyConfigDir);
	document.getElementById('config-browse').textContent = _t('common.browse');
	var input = document.getElementById('config-input');
	input.value = _configDir;
	input.placeholder = _emptyConfigDir;
}

/**
 * Shows a text block, or hides it when there is nothing to say.
 * @param {string} id Element id.
 * @param {string} text
 */
function _showText(id, text) {
	var el = document.getElementById(id);
	el.textContent = text;
	el.classList.toggle('hidden', text === '');
}

/**
 * Renders one configuration page.
 * @param {object} page
 */
function _renderPage(page) {
	var state = _pageState[page.id];
	document.getElementById('page-title').textContent = _t(page.title_key);
	document.getElementById('page-desc').textContent = _t(page.description_key);
	_showText(
		'page-consent',
		page.consent ? _t('dialog.metrics.enable_warning').split('{1}').join(_metricsPath) : ''
	);
	_showText(
		'page-hotstrings-off',
		page.hotstrings_off_key && _hotstringsOff() ? _t(page.hotstrings_off_key) : ''
	);
	_showText('page-hint', page.hint_key ? _t(page.hint_key) : '');
	_showText('page-note', page.note_key ? _t(page.note_key) : '');

	var asks = _asks(page);
	document.getElementById('page-question').classList.toggle('hidden', !asks);
	document.getElementById('page-question-label').textContent = _t(page.question_key);
	document.getElementById('page-yes-label').textContent = _t('onboarding.yes');
	document.getElementById('page-no-label').textContent = _t('onboarding.no');
	document.getElementById('page-yes').checked = state.answer;
	document.getElementById('page-no').checked = !state.answer;

	_renderRegister(page, state);
	OnboardingControlExample.followLocale(page, state, _selectedLocale, _current);
	_renderControls(page, state);
	_renderMagicKey(page, state);
	_renderChecklist(page, state);
}

/**
 * Whether a control can be changed now: the catalogue offers it on this platform and, when
 * it names a runtime capability, the host holds it. A host that cannot says why with the
 * locale key it gives; the control's own reason is the fallback.
 * @param {object} control
 * @returns {{available: boolean, reason_key: string|undefined}}
 */
function _controlState(control) {
	if (!control.available) return { available: false, reason_key: control.reason_key };
	if (control.capability) {
		var held = _capabilities[control.capability];
		if (held !== true) {
			return {
				available: false,
				reason_key: typeof held === 'string' && held !== '' ? held : control.reason_key
			};
		}
	}
	return { available: true, reason_key: undefined };
}

/**
 * Renders the page's persistent controls. A change redraws this box alone:
 * nothing reloads, and every value is kept across Yes/No, navigation and a
 * language preview. A control this platform lacks is drawn greyed with why;
 * the others follow the question, as the checklist does.
 * @param {object} page
 * @param {object} state
 */
function _renderControls(page, state) {
	var box = document.getElementById('page-controls');
	var controls = page.controls || [];
	box.classList.toggle('hidden', controls.length === 0);
	box.innerHTML = '';
	controls.forEach(function (control) {
		// A fieldset: the control's choices are one group, named by its legend.
		// A lone checkbox or list is no group: its label names it, in a plain block.
		var group = document.createElement(control.kind === 'choice' ? 'fieldset' : 'div');
		group.className = 'control-group';
		group.dataset.control = control.id;
		var availability = _controlState(control);
		var disabled = !availability.available || !state.answer;
		if (control.kind === 'language') {
			OnboardingControlExample.addList(group, _t(control.label_key), control, state, disabled);
		} else if (control.kind === 'check') {
			group.appendChild(
				_checkRow(
					{ text: _t(control.label_key) },
					state.controls[control.id] === true,
					false,
					disabled,
					function (checked) {
						state.controls[control.id] = checked;
						_renderControls(page, state);
					}
				)
			);
		} else {
			var label = document.createElement('legend');
			label.className = 'question-label';
			label.textContent = _t(control.label_key);
			group.appendChild(label);
			control.choices.forEach(function (choice) {
				var row = document.createElement('label');
				row.className = 'radio-card';
				var radio = document.createElement('input');
				radio.type = 'radio';
				radio.name = 'control-' + control.id;
				radio.value = String(choice.value);
				radio.checked = _sameValue(state.controls[control.id], choice.value);
				radio.disabled = disabled;
				radio.addEventListener('change', function () {
					if (!radio.checked) return;
					state.controls[control.id] = choice.value;
					_renderControls(page, state);
				});
				var text = document.createElement('span');
				text.className = 'radio-label';
				text.textContent = _t(choice.label_key);
				row.appendChild(radio);
				row.appendChild(text);
				group.appendChild(row);
			});
		}
		if (!availability.available) {
			var reason = document.createElement('p');
			reason.className = 'hint';
			reason.textContent = _t(availability.reason_key);
			group.appendChild(reason);
		}
		box.appendChild(group);
	});
	OnboardingControlExample.draw(_t, page, state);
}

/**
 * Shows the gesture-registration panel on the gestures page when the answer is
 * Yes and the host registers gestures with the system (Windows).
 * @param {object} page
 * @param {object} state
 */
function _renderRegister(page, state) {
	var panel = document.getElementById('page-register');
	var shown = _capabilities.gesture_registration && page.id === 'gestures' && state.answer;
	panel.classList.toggle('hidden', !shown);
	if (!shown) return;
	document.getElementById('register-section').textContent = _t(
		'onboarding.gestures.register_section'
	);
	document.getElementById('register-auto').textContent = _t('onboarding.gestures.register_auto');
	document.getElementById('register-auto-hint').textContent = _t(
		'onboarding.gestures.register_auto_hint'
	);
	document.getElementById('register-manual').textContent = _t(
		'onboarding.gestures.register_manual'
	);
	document.getElementById('register-manual-hint').textContent = _t(
		'onboarding.gestures.register_manual_hint'
	);
}

/**
 * Renders the trigger-character choice of a page that declares one.
 * @param {object} page
 * @param {object} state
 */
function _renderMagicKey(page, state) {
	var box = document.getElementById('page-magic');
	var choice = page.magic_key;
	box.classList.toggle('hidden', !choice || !state.answer);
	if (!choice || !state.answer) return;
	document.getElementById('page-magic-label').textContent = _t(choice.label_key);
	document.getElementById('page-magic-hint').textContent = _t(choice.hint_key);
	var container = document.getElementById('page-magic-options');
	container.innerHTML = '';
	var chosen = _magicValue(page);
	var isPreset =
		state.magic !== CUSTOM_MAGIC_VALUE &&
		choice.options.some(function (option) {
			return option.value === chosen;
		});
	choice.options.forEach(function (option) {
		container.appendChild(
			_magicRow(page, option.value, _t(option.label_key), isPreset && chosen === option.value)
		);
	});
	var custom = _magicRow(page, CUSTOM_MAGIC_VALUE, _t(choice.custom_label_key), !isPreset);
	var input = document.createElement('input');
	input.type = 'text';
	input.className = 'magic-input';
	// The field sits in the custom row's <label>, which names its radio: it
	// takes the row's visible words as its own name (WCAG 2.5.3, 3.3.2).
	var rowLabel = custom.querySelector('.radio-label');
	rowLabel.id = 'magic-custom-label';
	input.setAttribute('aria-labelledby', rowLabel.id);
	// maxlength counts UTF-16 code units; one accepted Unicode scalar may need two.
	input.maxLength = choice.max_characters * 2;
	input.value = isPreset
		? state.custom
		: state.magic === CUSTOM_MAGIC_VALUE
			? state.custom
			: chosen;
	input.disabled = isPreset;
	input.addEventListener('input', function () {
		state.magicChanged = true;
		state.magic = CUSTOM_MAGIC_VALUE;
		state.custom = input.value;
		_setMagicInvalid(input, choice.max_characters, false);
	});
	custom.appendChild(input);
	container.appendChild(custom);
}

/**
 * One radio row of the trigger-character choice.
 * @param {object} page
 * @param {string} value
 * @param {string} text
 * @param {boolean} checked
 * @returns {object} The row element.
 */
function _magicRow(page, value, text, checked) {
	var state = _pageState[page.id];
	var row = document.createElement('label');
	row.className = 'radio-card';
	var radio = document.createElement('input');
	radio.type = 'radio';
	radio.name = 'magic';
	radio.value = value;
	radio.checked = checked;
	radio.addEventListener('change', function () {
		if (!radio.checked) return;
		state.magicChanged = true;
		if (value === CUSTOM_MAGIC_VALUE && state.magic !== CUSTOM_MAGIC_VALUE) {
			state.custom = state.custom || _magicValue(page);
		}
		state.magic = value;
		_renderMagicKey(page, state);
	});
	var label = document.createElement('span');
	label.className = 'radio-label';
	label.textContent = text;
	row.appendChild(radio);
	row.appendChild(label);
	return row;
}

/**
 * Renders the collapsible checklist: disabled and unchecked while the answer is
 * No, the retained selection when it is Yes.
 * @param {object} page
 * @param {object} state
 */
function _renderChecklist(page, state) {
	var details = document.getElementById('page-checklist');
	details.classList.toggle('hidden', page.groups.length === 0);
	if (page.groups.length === 0) return;
	var counts = { checked: 0, total: 0 };
	page.groups.forEach(function (group) {
		var groupCounts = _countItems(group, state);
		counts.checked += groupCounts.checked;
		counts.total += groupCounts.total;
	});
	document.getElementById('page-checklist-summary').textContent = _format(
		_t('onboarding.checklist.summary'),
		[state.answer ? counts.checked : 0, counts.total]
	);
	_showText('page-checklist-inactive', state.answer ? '' : _t('onboarding.checklist.inactive'));
	var body = document.getElementById('page-checklist-body');
	body.innerHTML = '';
	page.groups.forEach(function (group) {
		body.appendChild(_groupNode(page, group, state, 0));
	});
}

/**
 * A group of the checklist: a header whose checkbox selects every item below
 * it, then its items and sub-groups.
 * @param {object} page
 * @param {object} group
 * @param {object} state
 * @param {number} depth
 * @returns {object} The group element.
 */
function _groupNode(page, group, state, depth) {
	// A group: the boxes belong together, named by its header's text. Its
	// header is a checkbox of its own, not a legend, so the name is ARIA's; a
	// group without a label is a plain block.
	var node = document.createElement('div');
	node.className = 'checklist-group depth-' + depth;
	if (group.label) {
		node.setAttribute('role', 'group');
		node.setAttribute('aria-label', _label(group.label));
		var counts = _countItems(group, state);
		var header = _checkRow(
			{ text: _label(group.label) },
			state.answer && counts.checked === counts.total && counts.total > 0,
			state.answer && counts.checked > 0 && counts.checked < counts.total,
			!state.answer,
			function (checked) {
				_eachItem([group], function (item) {
					if (!_locked(item)) state.checked[item.path] = checked;
				});
				_renderChecklist(page, state);
			}
		);
		header.classList.add('checklist-group-header');
		node.appendChild(header);
	}
	(group.items || []).forEach(function (item) {
		node.appendChild(
			_checkRow(
				_itemParts(item),
				state.answer && state.checked[item.path] === true,
				false,
				!state.answer || _locked(item),
				function (checked) {
					state.checked[item.path] = checked;
					_renderChecklist(page, state);
				}
			)
		);
	});
	(group.groups || []).forEach(function (child) {
		node.appendChild(_groupNode(page, child, state, depth + 1));
	});
	return node;
}

/**
 * One checkbox row. A trigger and its action are drawn apart, around the
 * catalogue's separator, so an arrow inside either label never reads as it.
 * @param {{text: string}|{trigger: string, action: string}} parts
 * @param {boolean} checked
 * @param {boolean} mixed
 * @param {boolean} disabled
 * @param {function(boolean): void} onChange
 * @returns {object} The row element.
 */
function _checkRow(parts, checked, mixed, disabled, onChange) {
	var row = document.createElement('label');
	row.className = 'check-row';
	var box = document.createElement('input');
	box.type = 'checkbox';
	box.checked = checked;
	box.indeterminate = mixed;
	box.disabled = disabled;
	box.addEventListener('change', function () {
		onChange(box.checked);
	});
	var label = document.createElement('span');
	label.className = 'check-label';
	if (typeof parts.text === 'string') {
		label.textContent = parts.text;
	} else {
		// What the user types, then what it does.
		label.appendChild(_textElement('kbd', 'item-trigger', parts.trigger));
		// Spaces inside the separator keep a line break possible on each side.
		label.appendChild(
			_textElement('b', 'value-separator', ' ' + _catalogue().value_separator + ' ')
		);
		label.appendChild(_textElement('samp', 'item-action', parts.action));
	}
	row.appendChild(box);
	row.appendChild(label);
	return row;
}

/**
 * An element showing a text literally.
 * @param {string} tag
 * @param {string} className
 * @param {string} text
 * @returns {object} The element.
 */
function _textElement(tag, className, text) {
	var element = document.createElement(tag);
	element.className = className;
	element.textContent = text;
	return element;
}

// ======================================
// ======================================
// ======= 6/ Host bridge ===============
// ======================================
// ======================================

/**
 * Called by the host with the strings of a locale, either as a flat map (the
 * initData path) or as a {locale, strings} envelope. A stale envelope from a
 * rapid language switch is discarded.
 * @param {Object} payload
 */
window.applyStrings = function (payload) {
	var strings;
	if (payload && typeof payload.strings === 'object' && typeof payload.locale === 'string') {
		if (payload.locale !== _selectedLocale) return;
		strings = payload.strings;
		// The previewed language lays the wizard out in its own direction (PCK-22).
		window.setPageLocale(payload.locale);
	} else {
		strings = payload || {};
	}
	_strings = strings;
	if (_platform !== '') _render();
	document.title = _t('onboarding.welcome.title');
};

/**
 * Called by the host once the page is ready.
 * @param {{locale: string, strings: Object, locales: Array, platform: string,
 *   capabilities: {gesture_registration: boolean},
 *   default_config_dir: string, config_dir: string, empty_config_dir: string, current: Object,
 *   metrics_path: string, system_layout?: string,
 *   import_detected?: Array<{id: string, path: string}>}} data
 */
window.initData = function (data) {
	var catalogue = _catalogue();
	var platform = catalogue.platforms[data.platform];
	if (!platform) throw new Error('onboarding host names an unknown platform: ' + data.platform);
	if (typeof data.empty_config_dir !== 'string' || data.empty_config_dir.trim() === '') {
		throw new Error('onboarding host must name the configuration folder used for an empty input');
	}
	if (!data.capabilities || typeof data.capabilities.gesture_registration !== 'boolean') {
		throw new Error('onboarding host must state its gesture_registration capability');
	}
	// Any other capability is a runtime answer for a control: true, or the reason it is missing.
	_capabilities = Object.assign({}, data.capabilities);
	_platform = data.platform;
	_pages = platform.pages;
	OnboardingWidgetsStep.reset();
	OnboardingImportStep.reset(data.import_detected);
	OnboardingPracticeStep.reset(platform.practice);
	if (typeof data.locale === 'string') {
		_selectedLocale = data.locale;
		window.setPageLocale(data.locale);
	}
	if (Array.isArray(data.locales) && data.locales.length > 0) LOCALES = data.locales;
	window.DEFAULT_CONFIG_DIR = data.default_config_dir || '';
	_magicKeyDefault = typeof data.magic_key_default === 'string' ? data.magic_key_default : '';
	_configDir = typeof data.config_dir === 'string' ? data.config_dir : '';
	_emptyConfigDir = data.empty_config_dir;
	_loadedDir = _configDir;
	_configPending = false;
	_current = data.current && typeof data.current === 'object' ? data.current : {};
	_metricsPath = typeof data.metrics_path === 'string' ? data.metrics_path : '';
	_resetStates();
	_strings = data.strings || {};
	_go(0);
};

/**
 * Called by the host after the native folder picker resolves.
 * @param {string} path
 */
window.setConfigDir = function (path) {
	if (typeof path !== 'string' || path === '') return;
	_configDir = path;
	var input = document.getElementById('config-input');
	if (input) input.value = path;
	// Answered after Next: go back, so Next reads this folder before any write.
	if (_capabilities && _stepIndex > _steps.indexOf(STEP_CONFIG)) _go(_steps.indexOf(STEP_CONFIG));
};

/**
 * Called by the host in reply to resolveMetricsPath.
 * @param {{request: number, path: string}} payload
 */
window.setMetricsPath = function (payload) {
	if (!payload || typeof payload.path !== 'string') return;
	if (payload.request !== _metricsRequest) return;
	_metricsPath = payload.path;
	if (_pageAt(_stepIndex)) _render();
};

/**
 * Called by the host with the configuration found in the folder chosen on the
 * config step: every page restarts from those values.
 * @param {{request: number, values: Object}} payload
 */
window.applyCurrentValues = function (payload) {
	if (
		!payload ||
		typeof payload.values !== 'object' ||
		payload.values === null ||
		Array.isArray(payload.values)
	)
		return;
	if (!_configPending || payload.request !== _configRequest || _configDir !== _requestedDir) return;
	_loadedDir = _requestedDir;
	_configPending = false;
	_current = payload.values;
	_resetStates();
	if (_pageAt(_stepIndex)) _render();
};

/**
 * Called by the host when the Windows touchpad registration finishes.
 * @param {boolean} ok
 */
window.setGestureRegisterStatus = function (ok) {
	var el = document.getElementById('register-status');
	el.textContent = _t(
		ok ? 'onboarding.gestures.register_success' : 'onboarding.gestures.register_failed'
	);
	el.classList.remove('hidden');
	el.classList.toggle('register-ok', !!ok);
	el.classList.toggle('register-err', !ok);
};

// ======================================
// ======================================
// ======= 7/ Event wiring ==============
// ======================================
// ======================================

/** Reads an absolute Unix path literally: trailing spaces are valid names. */
function _configInputValue() {
	var value = document.getElementById('config-input').value || '';
	if (_capabilities.literal_absolute_paths === true && value.charAt(0) === '/') return value;
	return value.trim();
}

/** Leaves the config step: the folder's configuration and metrics store. */
function _leaveConfig() {
	_configDir = _configInputValue();
	if (_configPending || _configDir !== _loadedDir) {
		// A requested folder is not an admitted configuration. Retire prior
		// values and choices now, and allow the config step to retry the same
		// folder when the host could not read it or no reply arrived.
		_requestedDir = _configDir;
		_configPending = true;
		_current = {};
		_resetStates();
		_configRequest += 1;
		_post({ action: 'loadExistingConfig', config_dir: _configDir, request: _configRequest });
	}
	_metricsRequest += 1;
	_post({ action: 'resolveMetricsPath', config_dir: _configDir, request: _metricsRequest });
}

/**
 * Refuses to leave a page whose custom trigger character is empty.
 * @param {object|null} page
 * @returns {boolean} Whether the page can be left.
 */
function _pageComplete(page) {
	if (!page || !page.magic_key || !_pageState[page.id].answer) return true;
	if (
		!_pageState[page.id].magicChanged &&
		Object.prototype.hasOwnProperty.call(_current, page.magic_key.path)
	)
		return true;
	var value = _magicValue(page);
	var scalars = Array.from(value);
	if (
		scalars.length > 0 &&
		scalars.length <= page.magic_key.max_characters &&
		scalars.every(function (scalar) {
			var cp = scalar.codePointAt(0);
			return cp > 0x1f && !(cp >= 0x7f && cp <= 0x9f) && !(cp >= 0xd800 && cp <= 0xdfff);
		})
	)
		return true;
	var input = document.getElementById('page-magic-options').querySelector('.magic-input');
	if (input) {
		_setMagicInvalid(input, page.magic_key.max_characters, true);
		input.focus();
	}
	return false;
}

document.getElementById('btn-next').addEventListener('click', function () {
	// Before initData there are no pages yet: the steps cannot be computed
	if (!_capabilities) return;
	var step = _steps[_stepIndex];
	if (_configPending && _pageAt(_stepIndex)) return;
	if (step === STEP_LANGUAGE) {
		_post({ action: 'localeSelected', locale: _selectedLocale });
	} else if (step === STEP_CONFIG) {
		_leaveConfig();
	} else if (!_pageComplete(_pageAt(_stepIndex))) {
		return;
	}
	if (_stepIndex < _steps.length - 1) {
		_go(_stepIndex + 1);
		return;
	}
	_post({
		action: 'finish',
		answers: {
			locale: _selectedLocale,
			config_dir: _configDir,
			operations: _operations(),
			import_now: OnboardingImportStep.wanted(),
			widgets_now: OnboardingWidgetsStep.wanted()
		}
	});
});

document.getElementById('btn-back').addEventListener('click', function () {
	if (_steps[_stepIndex] === STEP_CONFIG) {
		_configDir = _configInputValue();
	}
	if (_stepIndex > 0) _go(_stepIndex - 1);
});

document.getElementById('config-input').addEventListener('input', function () {
	// A delayed locale preview can re-render this step before navigation.
	// Keep raw edits in the page state; leaving the step owns their admission.
	_configDir = document.getElementById('config-input').value;
});

document.getElementById('config-browse').addEventListener('click', function () {
	_post({ action: 'pickConfigDir', current: document.getElementById('config-input').value || '' });
});

['page-yes', 'page-no'].forEach(function (id) {
	document.getElementById(id).addEventListener('change', function () {
		var page = _pageAt(_stepIndex);
		if (!page) return;
		_setAnswer(page, document.getElementById('page-yes').checked);
		_renderPage(page);
	});
});

READING_CHOICES.forEach(function (name) {
	var select = document.getElementById('reading-' + name);
	select.addEventListener('change', function () {
		_chooseReading(name, select.value);
	});
});

document.getElementById('register-auto').addEventListener('click', function () {
	_post({ action: 'registerGesturesAuto' });
});
document.getElementById('register-manual').addEventListener('click', function () {
	_post({ action: 'registerGesturesManual' });
});

// Signal the host once the DOM the initData render targets exists.
if (document.readyState === 'loading') {
	document.addEventListener('DOMContentLoaded', function () {
		_post({ action: 'ready' });
	});
} else {
	_post({ action: 'ready' });
}
