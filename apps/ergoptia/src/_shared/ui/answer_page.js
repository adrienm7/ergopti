// _shared/ui/answer_page.js

// ==============================================================================
// MODULE: Answer Page
// DESCRIPTION:
// Drives the frame of the windows that answer a question per tab: one view on
// screen at a time, the buttons that lead to it, the search over every measure
// of the page, and the coloured block that opens a view.
//
// FEATURES & RATIONALE:
// 1. The page says what a view holds; this file never names one. A button with
//    data-view shows the element view_<name>, and the steps of its tab.
// 2. The page has one answer block, which wears the hue of the view on screen.
//    It is written only when its words or its width changed: a dashboard
//    refreshes twice a second.
// 3. The search reads the headings and labels already on the page, in the
//    interface language, so a new measure is found without being listed.
//
// Classic script, WebView2 87 and macOS 11. Needs dom_utils.js.
// ==============================================================================

var AnswerPage = (function () {
	'use strict';

	var DRAWING_HEIGHT = 180;
	// The letters of an all-large block are this much wider (answer_page.css).
	var LARGE_LETTERS = 1.45;
	var MAX_RESULTS = 12;
	var NARROW = 660;

	/** Text without case or accents, for the search. */
	function plain(text) {
		return text
			.normalize('NFD')
			.replace(/[\u0300-\u036f]/g, '')
			.toLowerCase()
			.trim();
	}

	/** A view's name: view_<name>, a prefix before it or not. */
	function nameOf(view) {
		return view.id.slice(view.id.indexOf('view_') + 5);
	}

	function all(root, selector) {
		return Array.prototype.slice.call(root.querySelectorAll(selector));
	}

	/** The views by name; a page without one, or a button to none, is refused. */
	function viewsByName(views, buttons) {
		if (!views.length || !buttons.length) throw new Error('answer_page.js: the page has no view');
		var byName = {};
		views.forEach(function (view) {
			byName[nameOf(view)] = view;
		});
		buttons.forEach(function (button) {
			if (!byName[button.dataset.view])
				throw new Error('answer_page.js: no view ' + button.dataset.view);
		});
		return byName;
	}

	/**
	 * Takes over a page's views.
	 * @param {object} options
	 * @param {function(string, object): (object|null)} options.answer - Gives a
	 *     view's {title, note?, figure?, from?, unit?, draw?} for {width, height,
	 *     letters}; `draw(size)` returns markup.
	 * @param {function(string): void} [options.onShow] - Told once a view is on screen.
	 * @param {Element} [options.root] - The page, in a window of two.
	 * @param {string} [options.measures] - What the search finds; none, no search.
	 * @param {function(number): string} options.found - Says how many were found.
	 * @returns {{show: function(string): void, refresh: function(): void, current: function(): string}}
	 */
	function wire(options) {
		var root = options.root || document;
		var views = all(root, '[id*="view_"]');
		var buttons = all(root, 'button[data-view]');
		var steps = all(root, '[data-steps-of]');
		var block = root.querySelector('.answer');
		if (!block) throw new Error('answer_page.js: the page has no answer block');
		var byName = viewsByName(views, buttons);
		var shown = nameOf(root.querySelector('[id*="view_"]:not([hidden])'));
		var written = '';

		function mark() {
			var tab = byName[shown].dataset.tab;
			buttons.forEach(function (button) {
				var here = button.dataset.tabOf
					? button.dataset.tabOf === tab
					: button.dataset.view === shown;
				if (here) button.setAttribute('aria-current', 'page');
				else button.removeAttribute('aria-current');
			});
			steps.forEach(function (step) {
				step.hidden = step.dataset.stepsOf !== tab;
			});
			block.className = 'answer ' + /subject-[a-z]+/.exec(byName[shown].className)[0];
		}

		/** Writes the answer block of the view on screen, when it changed. */
		function refresh() {
			var width = Math.round(block.clientWidth - 48);
			if (width <= 0) return;
			block.classList.toggle('is-narrow', width < NARROW);
			var size = sizeOf(block, width);
			var answer = options.answer(shown, size);
			if (!answer) return;
			var markup = answer.draw ? answer.draw(size) : '';
			var state = [answer.title, answer.note, answer.figure, answer.unit, markup].join('\u0000');
			if (written === state) return;
			written = state;
			writeAnswer(block, answer, markup);
		}

		/** Shows one view under its answer. */
		function show(name) {
			if (!byName[name]) throw new Error('answer_page.js: no view ' + name);
			shown = name;
			views.forEach(function (view) {
				view.hidden = view !== byName[name];
			});
			mark();
			refresh();
			if (options.onShow) options.onShow(name);
			var scroller = byName[name].parentElement;
			if (scroller) scroller.scrollTop = 0;
		}

		buttons.forEach(function (button) {
			button.addEventListener('click', function () {
				show(button.dataset.view);
			});
		});
		window.addEventListener('resize', refresh);

		wireFilters(root);
		if (options.measures) wireSearch(root, byName, show, options);
		mark();
		return {
			show: show,
			refresh: refresh,
			current: function () {
				return shown;
			}
		};
	}

	/** A drawing's room; readers may space letters. */
	function sizeOf(block, width) {
		var spacing = parseFloat(getComputedStyle(block).letterSpacing) || 0;
		var letters = block.classList.contains('subject-orange') ? LARGE_LETTERS : 1;
		return {
			width: width,
			height: DRAWING_HEIGHT,
			letters: letters + spacing / AnswerDrawing.LETTER
		};
	}

	/** Writes an answer into its block; an open table of values stays open. */
	function writeAnswer(block, answer, markup) {
		block.querySelector('.answer-title').textContent = answer.title;
		block.querySelector('.answer-note').textContent = answer.note || '';
		var figure = block.querySelector('.answer-figure');
		figure.hidden = !answer.figure;
		figure.dataset.figureOf = answer.from || '';
		figure.querySelector('strong').textContent = answer.figure || '';
		figure.lastElementChild.textContent = answer.unit || '';
		var drawing = block.querySelector('.answer-drawing');
		var open = drawing.querySelector('details[open]') !== null;
		drawing.innerHTML = markup;
		var table = drawing.querySelector('details');
		if (open && table) table.open = true;
	}

	/** The measures whose words hold every word asked for. */
	function matches(byName, selector, query) {
		var words = plain(query).split(/\s+/).filter(Boolean);
		if (!words.length) return [];
		var seen = {};
		var found = [];
		Object.keys(byName).forEach(function (name) {
			byName[name].querySelectorAll(selector).forEach(function (element) {
				var own = element.cloneNode(true);
				own.querySelectorAll('button').forEach(function (button) {
					button.remove();
				});
				var text = own.textContent.replace(/\s+/g, ' ').trim();
				var help = element.closest('[title]');
				var searched = plain(text + ' ' + (help ? help.title : ''));
				var fits = words.every(function (word) {
					return searched.indexOf(word) !== -1;
				});
				if (!text || !fits || seen[name + text]) return;
				seen[name + text] = true;
				found.push({ view: name, text: text, element: element });
			});
		});
		return found.slice(0, MAX_RESULTS);
	}

	/** A narrow window keeps the filters folded (answer_page.css). */
	function wireFilters(root) {
		var toggle = root.querySelector('.page-filters-toggle');
		toggle.addEventListener('click', function () {
			toggle.setAttribute('aria-expanded', toggle.getAttribute('aria-expanded') !== 'true');
		});
	}

	function wireSearch(root, byName, show, options) {
		var input = root.querySelector('.page-search input');
		var list = root.querySelector('.page-search ul');
		var status = root.querySelector('.page-search output');
		if (!input || !list || !status) throw new Error('answer_page.js: the page has no search');
		var field = input.parentElement;

		function close() {
			list.hidden = true;
			list.textContent = '';
			status.textContent = '';
		}

		input.addEventListener('input', function () {
			var found = matches(byName, options.measures, input.value);
			list.textContent = '';
			found.forEach(function (measure) {
				var item = document.createElement('li');
				var button = document.createElement('button');
				var place = document.createElement('small');
				var step = root.querySelector('.page-steps button[data-view="' + measure.view + '"]');
				button.type = 'button';
				button.textContent = measure.text;
				place.textContent = step ? step.textContent : '';
				button.appendChild(place);
				button.addEventListener('click', function () {
					show(measure.view);
					close();
					input.value = '';
					measure.element.tabIndex = -1;
					measure.element.focus();
					measure.element.scrollIntoView({ block: 'center' });
				});
				item.appendChild(button);
				list.appendChild(item);
			});
			list.hidden = !found.length;
			status.textContent = plain(input.value) ? options.found(found.length) : '';
		});

		field.addEventListener('keydown', function (event) {
			var choices = all(list, 'button');
			var at = choices.indexOf(document.activeElement);
			if (event.key === 'Escape' && !list.hidden) {
				event.stopPropagation();
				input.value = '';
				close();
				input.focus();
			} else if (event.key === 'ArrowDown' && at + 1 < choices.length) {
				event.preventDefault();
				choices[at + 1].focus();
			} else if (event.key === 'ArrowUp' && at >= 0) {
				event.preventDefault();
				(at ? choices[at - 1] : input).focus();
			} else if (event.key === 'Enter' && document.activeElement === input) {
				event.preventDefault();
				if (choices.length) choices[0].click();
			}
		});
		document.addEventListener('click', function (event) {
			if (!field.contains(event.target)) close();
		});
	}

	return { wire: wire };
})();
