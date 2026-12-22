// _shared/ui/hotstring_editor/template_tools.js

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Template Tools
 * DESCRIPTION:
 * Joins the page (script.js) to three parts of the template language: the shortcut the
 * user presses to write a {key:...}, the « Transform text » functions, which go into the variable at the caret of the replacement
 * field (hotstring_template_transform.js), and the « Other results » box
 * (results_form.js). The functions here are called by script.js and call its
 * helpers; nothing runs when the file loads.
 * ==============================================================================
 */

/* exported trackTemplateCaret, transformAtCaret, refreshTransformSamples, resultsForm, resultRefusal, wireChordHelper */
/* global HOTSTRING_TEMPLATE_REGISTRY, HOTSTRING_TEMPLATE_TRANSFORM, HOTSTRING_RESULTS_FORM */
/* global templateEngine, templateModel, templateDescription, templatePendingReason, hostOs, _t */
/* global isTemplateMode, onTemplateToggle, refreshTemplateState, insertTemplateText, serializeEditor, setEditorContent */

'use strict';

let tplTransformCache = null;
let resultsFormCache = null;
// Where the caret last was in the replacement field: the panel takes the focus.
let tplCaret = null;
/** Follows the caret of the replacement field, for the functions of the panel. */
function trackTemplateCaret() {
	document.addEventListener('selectionchange', () => {
		const sel = window.getSelection();
		const ed = document.getElementById('e-out');
		if (!sel || !sel.rangeCount || !ed.contains(sel.focusNode)) return;
		tplCaret = { node: sel.focusNode, offset: sel.focusOffset };
		if (document.getElementById('tpl-panel').open) refreshTransformSamples();
	});
}

/** The « Transform text » functions over the same engine as the panel. */
function templateTransform() {
	if (!tplTransformCache)
		tplTransformCache = HOTSTRING_TEMPLATE_TRANSFORM.create(templateEngine(), templateModel());
	return tplTransformCache;
}

/** The text node the caret is in and its offset there, or null outside a text. */
function templateCaret() {
	const ed = document.getElementById('e-out');
	const inside = tplCaret && tplCaret.node.nodeType === 3 && ed.contains(tplCaret.node);
	return inside && isTemplateMode() ? tplCaret : null;
}

/** Adds a function to the variable at the caret, or says that one is needed. */
function transformAtCaret(entry) {
	const caret = templateCaret();
	const filter = HOTSTRING_TEMPLATE_REGISTRY.filters.find((known) => known.id === entry.id);
	const added =
		caret && templateTransform().add(caret.node.textContent, caret.offset, filter, hostOs());
	if (!added) {
		document.getElementById('tpl-count').textContent = _t('hotstring_template.transform_needs');
		return;
	}
	const range = document.createRange();
	range.setStart(caret.node, added.from);
	range.setEnd(caret.node, added.to);
	insertTemplateText(added.text, added.select[0], added.select[1], range);
}

/** The sample line of each function: what it gives on the variable at the caret. */
function refreshTransformSamples() {
	const caret = templateCaret();
	document.querySelectorAll('#tpl-groups [data-transform]').forEach((line) => {
		const filter = HOTSTRING_TEMPLATE_REGISTRY.filters.find(
			(known) => known.id === line.dataset.transform
		);
		const shown =
			caret && templateTransform().sample(caret.node.textContent, caret.offset, filter, hostOs());
		line.textContent = shown
			? _t('hotstring_template.preview_label') + ' ' + shown.before + ' → ' + shown.after
			: line.dataset.example;
	});
}

/** The box of the other results, built on first use. */
function resultsForm() {
	if (!resultsFormCache) {
		resultsFormCache = HOTSTRING_RESULTS_FORM.create({
			text: (key, n) => _t(key).replace('{n}', String(n)),
			max: HOTSTRING_TEMPLATE_REGISTRY.limits.results_max,
			first: () => serializeEditor(document.getElementById('e-out'), true),
			setFirst: (text) => {
				setEditorContent(document.getElementById('e-out'), text, true);
				refreshTemplateState();
			},
			refusal: resultRefusal,
			changed: onResultsChanged
		});
	}
	return resultsFormCache;
}

/** Several results are a template: the box is ticked for the user and stays so. */
function onResultsChanged(count) {
	const box = document.getElementById('cb-template');
	if (count > 0 && !box.checked) {
		box.checked = true;
		onTemplateToggle();
	}
	box.disabled = count > 0 || templatePendingReason() !== null;
	if (resultsFormCache)
		document.getElementById('desc-template').textContent = templateDescription(box.checked);
}

/** Why a text cannot be one of several results, in plain words, or null. */
function resultRefusal(text) {
	const alone = templateModel().validate(text, hostOs());
	if (!alone.ok) return templateModel().describeRefusal(alone, _t);
	// A category draw is a whole hotstring of its own.
	const { draw } = templateEngine().compile(text, { os: hostOs() });
	if (!draw) return null;
	const refusal = { reason: 'not_whole_output', pos: 1, name: draw.from };
	return templateModel().describeRefusal(refusal, _t);
}

/** Reads the shortcut the user presses and offers it as a `{key:...}` chord. */
function wireChordHelper() {
	const capture = document.getElementById('tpl-chord-capture');
	const out = document.getElementById('tpl-chord-out');
	const specific = document.getElementById('tpl-chord-specific');
	const portable = document.getElementById('tpl-chord-portable');
	const stop = () => {
		tplCapturing = false;
		capture.textContent = _t('hotstring_template.chord_capture');
		document.removeEventListener('keydown', onKey, true);
	};
	function onKey(event) {
		if (['Control', 'Shift', 'Alt', 'Meta', 'AltGraph'].includes(event.key)) return;
		event.preventDefault();
		event.stopPropagation();
		const held = event.ctrlKey || event.altKey || event.shiftKey || event.metaKey;
		if (event.key === 'Escape' && !held) {
			stop();
			return;
		}
		const chord = templateModel().chordOf(event, hostOs());
		if (!chord) {
			out.textContent = _t('hotstring_template.chord_unknown');
			return;
		}
		tplChord = chord;
		out.textContent =
			chord.specific + (chord.portable !== chord.specific ? ' (' + chord.portable + ')' : '');
		specific.disabled = false;
		portable.disabled = chord.portable === chord.specific;
		stop();
	}
	capture.addEventListener('click', () => {
		if (tplCapturing) {
			stop();
			return;
		}
		tplCapturing = true;
		capture.textContent = _t('hotstring_template.chord_waiting');
		document.addEventListener('keydown', onKey, true);
	});
	capture.addEventListener('blur', () => {
		if (tplCapturing) stop();
	});
	const insertChord = (text) => {
		const snippet = '{key:' + text + '}';
		insertTemplateText(snippet, snippet.length, snippet.length);
	};
	specific.addEventListener('click', () => tplChord && insertChord(tplChord.specific));
	portable.addEventListener('click', () => tplChord && insertChord(tplChord.portable));
}
