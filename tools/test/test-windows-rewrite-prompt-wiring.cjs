// tools/test/test-windows-rewrite-prompt-wiring.cjs

/**
 * ==============================================================================
 * MODULE: Windows Rewrite Prompt and Prompt Action Wiring Gate
 * DESCRIPTION:
 * The rewrite prompt and the "AI prediction with a chosen prompt" action reach
 * the Windows driver through AutoHotkey ports and wiring that only the AHK suite
 * can execute, and that suite runs on Windows CI only. This gate checks, from
 * the sources, what can be checked anywhere:
 *
 * 1. The two ports (ai/engine/prediction/rewrite.ahk, ai/engine/prediction/prompt_action.ahk) are
 *    #Included by the driver and by the AHK suite, rewrite.ahk before the parser
 *    that calls it, and their tests are registered in run_all.ahk and replay the
 *    shared corpora.
 * 2. The driver's built-in profile order is exactly the id list of
 *    _shared/ai/data/profiles.json, since the llm_predict_<id> actions and
 *    the menu are built from it.
 * 3. The parser port carries the rewrite mode of the shared parser and refuses
 *    erasures without the exact deleted text and span; accepting erases in one SendInput
 *    batch as the text, for both the direct and the clipboard sender.
 * 4. The action picker host sends what the page's prompt editor needs.
 * 5. The tone ladder port (ai/engine/prediction/tone.ahk) and its actions
 *    (ai/engine/prediction/tone_action.ahk) are included before the gesture actions
 *    registered from them, and their test replays the shared tone corpus.
 * 6. The screen reading port (ai/engine/prediction/vision.ahk) and its actions
 *    (ai/engine/prediction/vision_action.ahk) are included the same way, their test
 *    replays the shared vision corpus, the llm_vision parameter kind is
 *    validated, prompted and sent to the picker, and the capture and request
 *    seams they run through exist.
 * 7. Live mode (ai/engine/prediction/live.ahk) is included by the prediction
 *    engine, its action is registered, the automatic trigger and the hotstring
 *    chain arm its override and pausing ends it; the duplicate menu is retired.
 * 8. "Why this error?" (llm_screen_error) is a screen action drafting
 *    vision.json's error_answers; the selection translation port
 *    (ai/engine/prediction/translate.ahk) and its action (translate_action.ahk) are
 *    included after the screen actions whose sender they share, their test
 *    replays the shared translate corpus, the llm_language kind is validated,
 *    prompted and sent to the picker, and an accepted translation is selected
 *    again by the bridge's completion.
 * 9. The AI agent's port (ai/engine/agent/agent.ahk), its connectors and its
 *    actions are included after the translation and before the gesture actions
 *    registered from them, its test replays the shared agent corpus, the
 *    bridge feeds the typing to its automatic mode and runs an accepted
 *    candidate's own handler instead of typing, the tray builds its top-level
 *    submenu, its settings ride the AI menu's persistence, every COM and
 *    process call goes through the adapters and a mail is never sent.
 * 10. The remote formats port (ai/engine/api/remote_formats.ahk: Backboard and
 *    TypeSafe's decisions) is included before the remote API layer that calls
 *    it, its test replays the shared remote formats corpus, and System 1 has
 *    its Jev transport next to the chat one.
 *
 * ROOT CAUSE ENCODED:
 * A module that no runner includes, or a list restated by hand, fails silently
 * on the platform where nobody can run the suite before CI does.
 * ==============================================================================
 */

'use strict';

require('../lib/drivers/config-key-source-view.cjs').install(); // driver source may name a generated constant
const fs = require('fs');
const path = require('path');
const { appPath } = require('../lib/paths.cjs');
const { testPath, windowsSuite } = require('../lib/drivers/driver-tests.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const WIN = appPath('windows');

const errors = [];
let checks = 0;
const check = (ok, message) => {
	checks += 1;
	if (!ok) errors.push(message);
};

const read = (rel) => fs.readFileSync(path.join(WIN, rel), 'utf8').replace(/^﻿/, '');

/**
 * Returns the ordered #Include targets of an AHK source.
 * @param {string} source AHK source text.
 * @returns {string[]} Include paths as written, forward slashes.
 */
const includesOf = (source) =>
	[...source.matchAll(/^#Include\s+(\S+)\s*$/gm)].map((m) => m[1].replace(/\\/g, '/'));

/**
 * Returns the body of an AHK function, including continued argument lists.
 * @param {string} source AHK source text.
 * @param {string} name Function name.
 * @returns {string} Body text, "" when absent.
 */
const bodyOf = (source, name) => {
	const start = source.search(
		new RegExp('^PLACEHOLDER\\([\\s\\S]*?\\)\\s*\\{\\s*$'.replace('PLACEHOLDER', name), 'm')
	);
	if (start < 0) return '';
	const end = source.indexOf('\n}', start);
	return end < 0 ? '' : source.slice(start, end);
};

// 1. Includes, order and test registration. The entry loads the AI action
// catalogue through ai/catalogue.ahk and the AI runtime through ai/graph.ahk:
// their includes take their place, spelled from the entry's folder.
const NESTED_GRAPHS = new Set(['ai/catalogue.ahk', 'ai/graph.ahk']);
const entry = includesOf(read('Ergoptia.ahk')).flatMap((target) =>
	NESTED_GRAPHS.has(target)
		? includesOf(read(target)).map((nested) => path.posix.normalize(path.posix.join('ai', nested)))
		: [target]
);
check(
	entry.includes('ai/engine/bridge.ahk'),
	'Ergoptia.ahk must include the AI runtime through ai/graph.ahk'
);
const runAll = includesOf(windowsSuite());
const bench = includesOf(read('tests/bench_parity_process_prediction.ahk'));
const position = (list, target) => list.indexOf(target);

for (const [label, list, prefix] of [
	['Ergoptia.ahk', entry, ''],
	['tests/run_all.ahk', runAll, '../']
]) {
	const rewrite = position(list, `${prefix}ai/engine/prediction/rewrite.ahk`);
	const action = position(list, `${prefix}ai/engine/prediction/prompt_action.ahk`);
	check(rewrite >= 0, `${label} must #Include ai/engine/prediction/rewrite.ahk`);
	check(action >= 0, `${label} must #Include ai/engine/prediction/prompt_action.ahk`);
	check(
		rewrite >= 0 && rewrite < position(list, `${prefix}ai/engine/api/parser.ahk`),
		`${label} must include rewrite.ahk before parser.ahk, whose rewrite record calls it`
	);
	check(
		rewrite >= 0 && rewrite < position(list, `${prefix}ai/engine/prediction/engine.ahk`),
		`${label} must include rewrite.ahk before the prediction engine`
	);
	const validation = position(list, `${prefix}ai/engine/api/option_validation.ahk`);
	const gestures = position(list, `${prefix}gestures/engine/init.ahk`);
	check(
		validation >= 0 && gestures > validation,
		`${label} must include option_validation.ahk (LLM_PROFILE_BUILTIN_ORDER) before the gesture actions registered from it`
	);
	const tone = position(list, `${prefix}ai/engine/prediction/tone.ahk`);
	const toneAction = position(list, `${prefix}ai/engine/prediction/tone_action.ahk`);
	check(
		tone >= 0 && toneAction > tone && gestures > toneAction,
		`${label} must include tone.ahk, then tone_action.ahk, before the gesture actions registered from them`
	);
	const vision = position(list, `${prefix}ai/engine/prediction/vision.ahk`);
	const visionAction = position(list, `${prefix}ai/engine/prediction/vision_action.ahk`);
	check(
		vision >= 0 && visionAction > vision && gestures > visionAction,
		`${label} must include vision.ahk, then vision_action.ahk, before the gesture actions registered from them`
	);
	const translate = position(list, `${prefix}ai/engine/prediction/translate.ahk`);
	const translateAction = position(list, `${prefix}ai/engine/prediction/translate_action.ahk`);
	check(
		translate > vision &&
			translateAction > translate &&
			translateAction > visionAction &&
			gestures > translateAction,
		`${label} must include translate.ahk after vision.ahk, then translate_action.ahk after vision_action.ahk and before the gesture actions`
	);
	const remoteFormats = position(list, `${prefix}ai/engine/api/remote_formats.ahk`);
	check(
		remoteFormats >= 0 && remoteFormats < position(list, `${prefix}ai/engine/api/remote.ahk`),
		`${label} must include remote_formats.ahk before api_remote.ahk, which builds its requests with it`
	);
	const agent = position(list, `${prefix}ai/engine/agent/agent.ahk`);
	const agentConnectors = position(list, `${prefix}ai/engine/agent/connectors.ahk`);
	const agentAction = position(list, `${prefix}ai/engine/agent/action.ahk`);
	check(
		agent > translateAction &&
			agentConnectors > agent &&
			agentAction > agentConnectors &&
			gestures > agentAction,
		`${label} must include agent.ahk, agent_connectors.ahk, then agent_action.ahk after the translation and before the gesture actions`
	);
}
check(
	includesOf(read('ai/ui/menu/_index.ahk')).includes('agent.ahk') &&
		runAll.includes('../ai/ui/menu/agent.ahk'),
	'the AI agent submenu must be included by the AI menu index and by the AHK suite'
);
check(
	position(bench, '../ai/engine/prediction/rewrite.ahk') >= 0 &&
		position(bench, '../ai/engine/prediction/rewrite.ahk') <
			position(bench, '../ai/engine/api/parser.ahk'),
	'the parity bench must include rewrite.ahk before parser.ahk'
);

const TESTS = {
	'unit/ai/actions/test_rewrite.ahk': 'rewrite_vectors.json',
	'unit/ai/actions/test_prompt_action.ahk': 'llm_prompt_vectors.json',
	'unit/ai/prediction/test_prompt_prediction.ahk': 'llm_prompt_prediction',
	'unit/ai/prediction/test_parser.ahk': 'process_prediction_vectors.json',
	'unit/ai/actions/test_tone.ahk': 'tone_vectors.json',
	'unit/ai/actions/test_vision.ahk': 'vision_vectors.json',
	'unit/ai/actions/test_translate.ahk': 'translate_vectors.json',
	'unit/ai/actions/test_agent.ahk': 'agent_vectors.json',
	'unit/ai/api/test_remote_formats.ahk': 'remote_formats_vectors.json',
	'unit/ai/prediction/test_live_mode.ahk': 'llm_live_prompt_toggle'
};
for (const [test, needle] of Object.entries(TESTS)) {
	check(runAll.includes(test), `tests/run_all.ahk must #Include ${test}`);
	check(
		fs.readFileSync(testPath('windows/tests', test), 'utf8').includes(needle),
		`tests/${test} must exercise ${needle}`
	);
}

// 2. The built-in order is the shared registry's id list.
const profileIds = JSON.parse(
	fs.readFileSync(appPath('_shared', 'ai', 'data', 'profiles.json'), 'utf8')
).map((profile) => profile.id);
const validation = read('ai/engine/api/option_validation.ahk');
const orderBlock =
	(validation.match(/global LLM_PROFILE_BUILTIN_ORDER := \[([\s\S]*?)\]/) || [])[1] || '';
const order = [...orderBlock.matchAll(/"([^"]+)"/g)].map((m) => m[1]);
check(
	JSON.stringify(order) === JSON.stringify(profileIds),
	`LLM_PROFILE_BUILTIN_ORDER ${JSON.stringify(order)} must equal the profiles.json ids ${JSON.stringify(profileIds)}`
);
const actions = read('gestures/engine/actions.ahk');
check(
	/for _PresetProfileId in LLM_PROFILE_BUILTIN_ORDER \{/.test(actions) &&
		actions.includes('GESTURE_ACTIONS["llm_predict_" . _PresetProfileId]'),
	'the llm_predict_<id> actions must be registered from LLM_PROFILE_BUILTIN_ORDER'
);
check(
	actions.includes('"llm_prompt_prediction", {'),
	'llm_prompt_prediction must be a registered action'
);
check(
	/for _ToneActionId, _ToneStep in LLM_ToneActions\(\) \{/.test(actions),
	'the llm_tone_* actions must be registered from LLM_ToneActions'
);
const toneActions = read('ai/engine/prediction/tone.ahk');
for (const id of [
	'llm_tone_more_formal',
	'llm_tone_more_familiar',
	'llm_tone_more_formal_cycle',
	'llm_tone_more_familiar_cycle'
]) {
	check(toneActions.includes(`"${id}", {`), `LLM_ToneActions must declare ${id}`);
}
const menuProfiles = read('ai/ui/menu/profiles.ahk');
check(
	!/for id in \["raw"/.test(menuProfiles) && !/Map\("raw", true/.test(menuProfiles),
	'the profile menu must list the built-ins from LLM_PROFILE_BUILTIN_ORDER, not a hand-written copy'
);

// 3. Parser rewrite mode and the erase step.
const parser = read('ai/engine/api/parser.ahk');
const impl = bodyOf(parser, '_LLM_Parser_ProcessPredictionImpl');
check(impl !== '', 'parser.ahk must define _LLM_Parser_ProcessPredictionImpl');
for (const [needle, why] of [
	['is_rewrite := InStr(block, "REWRITE:", true) > 0', 'detects a rewrite from the normalised tag'],
	[
		'ops.InsertAt(1, Map("type", "del", "t1", kept_tokens.Pop()))',
		"keeps a rewrite's leading deletions"
	],
	['if (first_change_idx = -1 and is_rewrite)', 'offers nothing for an unchanged rewrite'],
	[
		'max_allowed_dels := is_rewrite ? StrLen(orig_context)',
		"bounds a rewrite's erasure by its span"
	],
	['if (only_equals and !is_rewrite)', 'skips the orphaned-gray guard for a rewrite'],
	['_LLM_Parser_ErasingRecord(', 'records the exact text a correction or rewrite erases']
]) {
	check(impl.includes(needle), `_LLM_Parser_ProcessPredictionImpl ${why}: ${needle}`);
}
check(
	bodyOf(parser, '_LLM_Parser_CleanModelOutput').includes('"i)\\[REWRITE\\]"'),
	'the output cleaner must normalise the bracketed rewrite tag'
);
const injectable = bodyOf(parser, '_LLM_Parser_IsPhysicallyInjectable');
const namedErasure =
	/if \(pred\.Get\("deleted_text", ""\) != "" and pred\.Get\("span", ""\) != ""\)\s+return true/;
check(
	namedErasure.test(injectable) && injectable.includes('return false'),
	'an erase-bearing prediction must name both its exact deleted text and original span'
);
for (const field of ['deleted_text', 'span']) {
	check(
		!namedErasure.test(injectable.replace(`pred.Get("${field}", "") != ""`, 'true')),
		`erasure admission must reject a missing ${field} guard`
	);
}
const erasingRecord = bodyOf(parser, '_LLM_Parser_ErasingRecord');
for (const field of [
	'"deleted_text", DeletedText',
	'"span", Span',
	'"deletes", LLM_Rewrite_CodepointLength(DeletedText)'
]) {
	check(erasingRecord.includes(field), `the parser must record the exact erasure: ${field}`);
}

const sender = read('platform/input/text_sender.ahk');
check(
	bodyOf(sender, 'TextSend').includes('_AHK_SendBatch.Bind(ErasePrefix . "{Text}" . Text)'),
	'the direct sender must send the erasure and the text as one SendInput batch'
);
check(
	bodyOf(sender, '_TextSendClipboard').includes(
		'_AHK_SendBatch.Bind(_TextSenderErasePrefix(Opts) . "^v")'
	),
	'the clipboard sender must send the erasure and the paste as one SendInput batch'
);
const bridge = read('ai/engine/bridge.ahk');
check(
	bodyOf(bridge, '_LLM_Bridge_InjectionOptions').includes('"erase_before", Transaction.Deletes'),
	'the accept transaction must hand its erasure to the sender'
);
check(
	bodyOf(bridge, '_LLM_Bridge_CommitInjectedText').includes(
		'_LLM_Bridge_ApplyBufferEdit(StrLen(Transaction.DeletedText), Transaction.Text)'
	),
	'the buffer must mirror the erasure and the insert in the output transaction'
);

// 4. The picker host feeds the page's prompt editor.
const picker = read('shortcuts/ui/action_picker_webview.ahk');
for (const field of [
	'promptChoices',
	'defaultCount',
	'editCurrentLabel',
	'promptLabel',
	'countLabel',
	'countDefault'
]) {
	check(picker.includes(`"${field}"`), `the Windows action picker host must send ${field}`);
}
check(
	picker.includes('_ActPickWeb_Kv("llm_prompt"'),
	'the picker host must send the llm_prompt prompt and refusal'
);
check(
	/Parameter := \(Kind != ""\)/.test(picker),
	'every parameterized action must carry its kind and value'
);

// 6. Screen reading: actions, parameter kind, picker payload and seams.
check(
	/for _VisionActionId, _VisionKind in LLM_VisionActions\(\) \{/.test(actions),
	'the llm_screen_* actions must be registered from LLM_VisionActions'
);
const visionActions = read('ai/engine/prediction/vision_action.ahk');
const visionCatalogue = read('ai/engine/prediction/vision.ahk');
for (const id of ['llm_screen_region', 'llm_screen_full']) {
	check(visionCatalogue.includes(`"${id}", "`), `LLM_VisionActions must declare ${id}`);
}
const gestureConfig = read('gestures/engine/config.ahk');
for (const [needle, why] of [
	['if (Spec = "llm_vision") {', 'validates the llm_vision kind'],
	['t("dialog.gestures.param_err_llm_vision")', "refuses with the kind's error text"],
	['case "llm_vision":', 'prompts for the llm_vision kind'],
	['LLM_Vision_BackendChoicesText()', 'lists the vision backends in the prompt']
]) {
	check(gestureConfig.includes(needle), `gestures/engine/config.ahk ${why}: ${needle}`);
}
for (const field of [
	'visionChoices',
	'visionProviderLabel',
	'visionModelLabel',
	'visionModelDefault',
	'visionModelRequired',
	'defaultModel'
]) {
	check(picker.includes(`"${field}"`), `the Windows action picker host must send ${field}`);
}
check(
	picker.includes('_ActPickWeb_Kv("llm_vision"'),
	'the picker host must send the llm_vision prompt and refusal'
);
const remote = read('ai/engine/api/remote.ahk');
check(
	bodyOf(remote, 'LLM_RemotePostBody_Async').includes(
		'_LLMRemote_DispatchCurl(req_id, Resolved, Url, Payload'
	),
	'a caller-written remote body must go through the curl transport'
);
const streaming = read('ai/engine/api_ollama/ollama_streaming.ahk');
check(
	bodyOf(streaming, '_LLM_Ollama_DispatchAsync').includes('job.Get("payload", "")'),
	'the local dispatcher must send a caller-written chat body as it is'
);
check(
	/^LLM_OllamaChat_Async\(payload, on_success, on_fail, CurrentFn := 0\) \{$/m.test(streaming) &&
		bodyOf(streaming, 'LLM_OllamaChat_Async').includes('false, "", payload, CurrentFn)'),
	'the local server must retain the caller-written chat body and requester admission'
);
const screenshots = read('gestures/adapters/screenshots.ahk');
// The GDI and GDI+ calls live at the native boundary, beside the owner.
const screenCapture = read('platform/system/screen_capture.ahk');
check(
	bodyOf(screenCapture, '_GestureScreenshotCaptureScreenGdip').includes(
		'_GestureScreenshotGdipWrite(&Image, Stage, Encoder, MaxEdge)'
	) &&
		bodyOf(screenCapture, '_GestureScreenshotCaptureClipboardImage').includes(
			'_GestureScreenshotGdipWrite(&Image, Stage, GESTURE_SCREENSHOT_PNG_ENCODER, MaxEdge)'
		),
	'both in-process captures must shrink the image to the requested longest edge'
);
check(
	bodyOf(screenshots, 'GestureRegionCaptureFinish').includes(
		'_GestureRegionNotify(State.Get("callback", 0)'
	),
	'a region capture must report its end to the owner that asked for it'
);

// 7. Live mode: one owner, the automatic trigger's override, pause and menu.
check(
	includesOf(read('ai/engine/prediction/engine.ahk')).includes('live.ahk'),
	'the prediction engine must include live.ahk, the owner of live mode'
);
check(
	actions.includes('"llm_live_prompt_toggle", {') &&
		bodyOf(actions, 'GestureLivePromptToggle').includes('LLM_Menu_ToggleLiveMode('),
	'llm_live_prompt_toggle must be a registered action running the live toggle'
);
const keystrokes = read('ai/engine/prediction/keystats.ahk');
// StartTimer's signature spans two lines, which bodyOf does not follow.
const bodyFrom = (source, name) => {
	const start = source.search(new RegExp(`^${name}\\(`, 'm'));
	const end = start < 0 ? -1 : source.indexOf('\n}', start);
	return end < 0 ? '' : source.slice(start, end);
};
for (const name of ['LLM_Engine_OnKeystroke', 'LLM_Engine_StartTimer']) {
	const body = bodyFrom(keystrokes, name);
	check(
		body.includes('LLM_Engine_LiveOverride()') && body.includes('_LLM_Engine_PlanInput('),
		`${name} must arm live mode's override and take its delay from the request plan`
	);
}
// The request plan owns the delay, so live mode's debounce reaches it here.
check(
	bodyFrom(keystrokes, '_LLM_Engine_PlanInput').includes(
		'"live_debounce_ms", LLM_Engine_LiveIsActive() ? LLM_Live_Config()["debounce_ms"] : false'
	),
	"the request plan must receive live mode's debounce while live mode is on"
);
check(
	bodyOf(read('core/lifecycle/engine/lifecycle.ahk'), 'Ergopti_OnSuspendEnter').includes(
		'"llm-live-mode"'
	),
	'pausing must turn live mode off'
);
const menuSettings = read('ai/ui/menu/settings.ahk');
// Judged by the retired id across the whole AI menu, not by one dispatch
// spelling: the declared groups left the row dispatch for a builder map.
const menuMain = read('ai/ui/menu/menu_main.ahk');
check(
	bodyOf(menuMain, '_LLM_Menu_GroupBuilders') !== '' && !menuMain.includes('llm_live_mode'),
	'the genuine AI menu must not reintroduce a duplicate live selector'
);
for (const name of [
	'LLM_Menu_BuildLiveModeMenu',
	'_LLM_Menu_LiveModeRows',
	'_LLM_Menu_MakeLiveModeHandler'
]) {
	check(
		bodyOf(menuSettings, name) === '',
		`the unreachable live menu provider ${name} must be retired`
	);
}
const liveStart = bodyOf(menuSettings, 'LLM_Menu_StartLiveMode');
const liveStop = bodyOf(menuSettings, 'LLM_Menu_StopLiveMode');
check(
	liveStart !== '' &&
		liveStart.includes('LLM_Menu_ManualPredictionRefusal(') &&
		liveStart.includes('LLM_Engine_LiveStart(') &&
		liveStart.includes('return false'),
	'the retained shortcut start must still validate admission before its actual engine owner'
);
check(
	liveStop !== '' &&
		liveStop.includes('if !LLM_Engine_LiveStop(') &&
		liveStop.indexOf('return false') < liveStop.indexOf('_LLM_Menu_ShowNotice('),
	'the retained stop must preserve an inactive engine refusal before any success notice'
);
check(
	bodyOf(
		read('hotstrings/engine/matcher/dispatch.ahk'),
		'_HSE_MirrorCanonicalEffectToLlm'
	).includes('LLM_Bridge_ReissueLiveAfterExpansion()'),
	'a hotstring expansion must re-issue the live request on the expanded text'
);

// 8. "Why this error?" and the selection translation.
check(
	visionCatalogue.includes('"llm_screen_error", "region"') &&
		bodyOf(visionCatalogue, 'LLM_Vision_AnswersKey').includes('"error_answers"'),
	'llm_screen_error must be a region screen action drafting error_answers'
);
check(
	bodyOf(actions, 'GestureScreenVision').includes('LLM_Vision_AnswersKey(ActionId)'),
	'every screen action must run its own answer list'
);
check(
	bodyOf(visionActions, '_LLM_Vision_NextAnswer').includes('Flow["prompts"]') &&
		!visionActions.includes('Config["answers"]'),
	'the screen flow must draft the answer list it was started with, never a fixed one'
);
check(
	bodyOf(read('ai/engine/prediction/vision.ahk'), '_LLM_Vision_ValidateConfig').includes(
		'"error_answers"'
	),
	'vision.json must be refused without its error answers'
);
check(
	actions.includes('"llm_translate_selection", {') &&
		bodyOf(actions, 'GestureTranslateSelection').includes('LLM_Translate_Trigger('),
	'llm_translate_selection must be a registered action running the translation'
);
const translateAction = read('ai/engine/prediction/translate_action.ahk');
check(
	bodyOf(translateAction, 'LLM_Translate_Trigger').includes('LLM_Menu_ManualPredictionRefusal(') &&
		bodyOf(translateAction, 'LLM_Translate_Trigger').includes('LLM_SelectionReader()'),
	'the translation must apply the manual-prediction refusals and read the selection like the tone ladder'
);
check(
	bodyOf(translateAction, '_LLM_Translate_OnSelection').includes('LLM_Vision_SendText('),
	"the translation must ask through the screen answers' sender"
);
check(
	bodyOf(translateAction, '_LLM_Translate_Show').includes('SelectAfterAccept: true'),
	'the translation candidate must ask to stay selected once accepted'
);
check(
	bodyOf(bridge, '_LLM_Bridge_OnInjectComplete').includes(
		'_LLM_Bridge_SelectAcceptedText(Transaction)'
	) && bodyOf(bridge, '_LLM_Bridge_SelectAcceptedText').includes('TextSelectBack('),
	'a successful acceptance must select again a slot that asks for it'
);
for (const [needle, why] of [
	['if (Spec = "llm_language") {', 'validates the llm_language kind'],
	['t("dialog.gestures.param_err_llm_language")', "refuses with the kind's error text"],
	['case "llm_language":', 'prompts for the llm_language kind'],
	['LLM_Translate_Config()["max_language_bytes"]', 'declares the free-language input limit']
]) {
	check(gestureConfig.includes(needle), `gestures/engine/config.ahk ${why}: ${needle}`);
}
/** Receives the nonempty native language candidate path, never an optional empty helper. */
function languageInputWiring(source) {
	const prompt = bodyOf(source, 'GesturePromptActionParameter');
	if (prompt === '') return false;
	const input = prompt.indexOf('Result := Ui_InputBox(Prompt, Title, Size, Existing)');
	const cancel = prompt.indexOf('if (Result.Result != "OK")');
	const blank = prompt.indexOf('if (Spec == "llm_language" && Value == "")');
	const validate = prompt.indexOf(
		'if GestureValidateActionParameter(ActionName, Value, &ErrorText)'
	);
	const candidate = prompt.indexOf(
		'"key", GestureActionParameterKey(BindingId, ActionName)',
		validate
	);
	return (
		input >= 0 &&
		cancel > input &&
		blank > cancel &&
		validate > blank &&
		candidate > validate &&
		/if \(Result\.Result != "OK"\)\s+return false/.test(prompt) &&
		/if \(Spec == "llm_language" && Value == ""\)\s+return false/.test(prompt) &&
		!prompt.includes('LLM_Translate_ChoicesText()')
	);
}
check(
	languageInputWiring(gestureConfig),
	'the native language InputBox must refuse cancel/blank and build only a validated per-binding candidate'
);
for (const [needle, label] of [
	['if (Result.Result != "OK")', 'cancel'],
	['if (Spec == "llm_language" && Value == "")', 'blank'],
	['if GestureValidateActionParameter(ActionName, Value, &ErrorText)', 'typed validation'],
	['"key", GestureActionParameterKey(BindingId, ActionName)', 'binding identity']
]) {
	const prompt = bodyOf(gestureConfig, 'GesturePromptActionParameter');
	check(
		prompt !== '' &&
			prompt.includes(needle) &&
			!languageInputWiring(gestureConfig.replaceAll(needle, 'REMOVED_REQUIRED_BOUNDARY')),
		`the native input guard must detect omission of ${label}`
	);
}
check(
	!languageInputWiring(''),
	'a missing native language owner can never satisfy the input guard'
);
for (const field of ['languageChoices', 'languageLabel']) {
	check(picker.includes(`"${field}"`), `the Windows action picker host must send ${field}`);
}
check(
	picker.includes('_ActPickWeb_Kv("llm_language"') &&
		bodyOf(picker, '_ActPickWeb_LanguageChoicesJson').includes('LLM_Translate_ShippedChoices()'),
	'the picker host must send the llm_language prompt, refusal and the shipped choices'
);

// 9. The AI agent.
for (const id of ['llm_agent_selection', 'llm_agent_command', 'llm_agent_auto_toggle']) {
	check(actions.includes(`"${id}", {`), `${id} must be a registered gesture action`);
}
const agentPort = read('ai/engine/agent/agent.ahk');
const agentAction = read('ai/engine/agent/action.ahk');
const agentConnectors = read('ai/engine/agent/connectors.ahk');
const agentMenu = read('ai/ui/menu/agent.ahk');
for (const name of [
	'LLM_Agent_System1Prompt',
	'LLM_Agent_System2Prompt',
	'LLM_Agent_ResolveModel',
	'LLM_Agent_ParseSystem1',
	'LLM_Agent_ParseJev',
	'LLM_Agent_JevQuestions',
	'LLM_Agent_ParseActions',
	'LLM_Agent_Label',
	'LLM_Agent_Ics',
	'LLM_Agent_Mailto',
	'LLM_Agent_Learn'
]) {
	check(bodyOf(agentPort, name) !== '', `agent.ahk must port ${name}`);
}
const typingBodies = Object.fromEntries(
	[
		'LLM_Bridge_OnChar',
		'LLM_Bridge_OnBackspace',
		'_LLM_Bridge_NotifyChar',
		'LLM_Bridge_FeedCharForPrefix',
		'_LLM_Bridge_SchedulePrefixObserver',
		'_LLM_Bridge_RunPrefixObserver'
	].map((name) => [name, bodyOf(bridge, name)])
);
for (const [name, body] of Object.entries(typingBodies)) {
	check(body !== '', `the typing observer's declared owner ${name} must exist`);
}
check(
	bridge.includes('Handler := _LLM_Bridge_AcceptedSlotHandler(Transaction)') &&
		bodyOf(bridge, '_LLM_Bridge_AcceptedSlotHandler').includes('"OnAccept"'),
	'an accepted candidate with its own handler must run it instead of typing'
);
check(
	bodyOf(agentAction, '_LLM_Agent_Show').includes('OnAccept: _LLM_Agent_Accept.Bind(Flow, Action)'),
	'each agent candidate must carry its own accept handler'
);
check(
	bodyOf(agentAction, '_LLM_Agent_ManualRefusal').includes('LLM_Menu_ManualPredictionRefusal(') &&
		bodyOf(agentAction, 'LLM_Agent_TriggerSelection').includes('LLM_SelectionReader()'),
	'the agent must apply the manual-prediction refusals and read the selection like the tone ladder'
);
check(
	(agentAction.match(/_LLM_Agent_Chat\(/g) || []).length === 3 &&
		bodyOf(agentAction, 'LLM_Agent_System1Request').includes('_LLM_Agent_Chat(') &&
		bodyOf(agentAction, 'LLM_Agent_System2Request').includes('_LLM_Agent_Chat('),
	"System 1 and System 2 must each have one transport function, the only callers of the agent's chat sender"
);
check(
	bodyOf(agentAction, '_LLM_Agent_OnPause').includes('_LLM_Agent_Auto["triaged"].Has(Sentence)') &&
		bodyOf(agentAction, '_LLM_Agent_OnPause').includes('LLM_Engine_LiveIsActive()') &&
		bodyOf(agentAction, '_LLM_Agent_OnPause').includes('_LLM_Agent_FieldIsSecure()') &&
		bodyOf(agentAction, '_LLM_Agent_FieldIsSecure').includes('SFD_IsSecureField()'),
	'the automatic mode must skip a triaged sentence, live mode and secure fields'
);
check(
	bodyOf(agentAction, 'LLM_Agent_System1Request').includes('_LLM_Agent_Decide(') &&
		bodyOf(agentAction, '_LLM_Agent_Decide').includes('LLM_RemoteDecisions_Async(') &&
		bodyOf(agentAction, '_LLM_Agent_Decide').includes('LLM_RemoteBackboard_Async('),
	'System 1 must ask Jev through a decisions provider or Backboard next to its chat transport'
);
check(
	bodyOf(agentAction, '_LLM_Agent_LearningState').includes('ST_Get') &&
		bodyOf(agentAction, '_LLM_Agent_SaveLearning').includes('ST_Set'),
	'the learned thresholds must live in the local state store, not config.toml'
);
for (const [source, label] of [
	[agentAction, 'agent_action.ahk'],
	[agentConnectors, 'agent_connectors.ahk'],
	[agentMenu, 'menu_agent.ahk']
]) {
	check(
		!/\bComObject\(|\bRun\(|\bRunWait\(|\bFileOpen\(|\bFileAppend\(|\bFileDelete\(|\bDllCall\(/.test(
			source
		),
		`${label} must reach COM, processes and files through an adapters/ folder`
	);
}
check(
	!/\.Send\(/.test(agentConnectors) &&
		bodyOf(agentConnectors, '_LLM_AgentConnector_Mail').includes('Item.Display()'),
	'a mail must only ever be displayed as a draft, never sent'
);
check(
	read('menu/ui/builder/menu_init.ahk').includes('"agent",           _MI_StageAgent') &&
		bodyOf(agentMenu, 'LLM_Agent_MenuBuild').includes('MenuRenderer_Build("agent_menu"'),
	'the tray must build the top-level agent row from the manifest agent_menu'
);
check(
	bodyOf(read('ai/ui/menu/persist.ahk'), '_LLM_Menu_SyncToFeatures').includes(
		'LLM_AGENT_SETTING_KEYS'
	) &&
		bodyOf(read('ai/ui/menu/persist.ahk'), 'LLM_Menu_BuildSavedOpts').includes(
			'LLM_AGENT_SETTING_KEYS'
		),
	'the agent settings must ride the AI menu persistence both ways'
);

// 11. Manual requester currency is distinct from prediction/backend readiness.
/**
 * Bind the actual settings and screenshot callbacks to their original scope.
 * These are source controls; native AHK execution remains required.
 * @param {string} agent - Production agent action source.
 * @param {string} vision - Production screenshot action source.
 * @returns {void}
 */
function validateManualRequester(agent, vision) {
	const assert = require('node:assert/strict');
	const committed = bodyOf(agent, '_LLM_Agent_ApplyCommitted');
	assert.match(
		committed,
		/\(Key == "agent_system2" \|\| Key == "agent_mode"\) && Candidate\[Key\] != Previous\s+_LLM_Agent_Generation \+= 1/
	);
	assert.ok(committed.indexOf('_LLM_Agent_Generation += 1') < committed.indexOf('LoggerDebug('));
	const commit = bodyOf(agent, 'LLM_Agent_CommitSetting');
	assert.match(commit, /Previous := LLM_Agent_Setting\(Key\)/);
	assert.match(commit, /_LLM_Agent_ApplyCommitted\.Bind\(Key, Previous\)/);
	assert.match(commit, /if !\(Committed is Integer\) \|\| Committed != true\s+return false/);
	assert.ok(
		!bodyOf(agent, '_LLM_Agent_RenderIsCurrent').includes('"enabled"'),
		'Agent actions remain independent of prediction enablement.'
	);
	assert.match(
		bodyOf(agent, '_LLM_Agent_Notify'),
		/if !_LLM_Agent_IsCurrent\(Flow\) \|\| A_IsSuspended\s+return/
	);
	const trigger = bodyOf(vision, 'LLM_Vision_Trigger');
	const capture = trigger.indexOf('AuxGeneration := LLM_AuxGeneration()');
	assert.ok(
		capture >= 0 && capture < trigger.indexOf('Enabled := _LLM_Menu.Get('),
		'Capture original epoch before native/readiness getters.'
	);
	// The capture starts in _LLM_Vision_BeginCapture, either at once or once a
	// token-exchange provider's access token arrived; both paths keep the
	// trigger's original epoch.
	assert.match(
		trigger,
		/return _LLM_Vision_BeginCapture\(Kind, Parsed, Model, Config, AnswersKey, Target, AuxGeneration\)/
	);
	assert.match(trigger, /_LLM_Vision_OnAccess\.Bind\(_LLM_Vision_Generation, AuxGeneration,/);
	assert.match(
		bodyOf(vision, '_LLM_Vision_OnAccess'),
		/if !_LLM_Vision_RenderIsCurrent\(Waiting, AuxGeneration\)/
	);
	const begin = bodyOf(vision, '_LLM_Vision_BeginCapture');
	assert.match(
		begin,
		/if !_LLM_Vision_RequestScopeCurrent\(AuxGeneration\)\s+return false\s+_LLM_Vision_Generation \+= 1/
	);
	assert.match(
		begin,
		/Requester := _LLM_Vision_RenderIsCurrent\.Bind\(_LLM_Vision_Generation, AuxGeneration\)/
	);
	assert.match(begin, /"requester_current", Requester/);
	const current = bodyOf(vision, '_LLM_Vision_IsCurrent');
	assert.match(current, /Current := Flow\.Get\("requester_current", 0\)/);
	assert.match(current, /Result := Current\.Call\(\)/);
	assert.match(current, /Result is Integer && Result == true/);
	assert.match(
		bodyOf(vision, '_LLM_Vision_RenderIsCurrent'),
		/&& _LLM_Vision_RequestScopeCurrent\(AuxGeneration\)\) \? true : false/
	);
	const scope = bodyOf(vision, '_LLM_Vision_RequestScopeCurrent');
	assert.match(scope, /AuxGeneration == LLM_AuxGeneration\(\) && !A_IsSuspended/);
	assert.match(scope, /_LLM_Menu is Map && _LLM_Menu\.Get\("enabled", false\) == true/);
	for (const name of ['_LLM_Vision_OnReadFail', '_LLM_Vision_OnAnswerFail']) {
		const callback = bodyOf(vision, name);
		assert.match(callback, /if !_LLM_Vision_IsCurrent\(Flow\)\s+return/);
		assert.match(callback, /LLM_LocalModelOffer\(Failure, false, Flow\["requester_current"\]\)/);
	}
	const show = bodyOf(vision, '_LLM_Vision_Show');
	assert.match(show, /if !_LLM_Vision_IsCurrent\(Flow\)\s+return/);
	assert.match(show, /"render_guard", Flow\["requester_current"\]/);
	assert.match(show, /if _LLM_Vision_IsCurrent\(Flow\)\s+LLM_Tooltip_Show\(/);
	assert.match(
		bodyOf(vision, '_LLM_Vision_NextAnswer'),
		/if !_LLM_Vision_IsCurrent\(Flow\)\s+return/
	);
	assert.match(
		bodyOf(vision, '_LLM_Vision_NotifyCurrent'),
		/if _LLM_Vision_IsCurrent\(Flow\)\s+return _LLM_Menu_ShowManualPredictionNotice\(Key\)/
	);
	assert.match(
		bodyOf(vision, 'LLM_Vision_SendText'),
		/Transport := _LLM_Engine_Port\("http"\)\s+if !_LLM_Vision_CallbackCurrent\(CurrentFn\)\s+return false\s+Transport\.Post\(/
	);
	assert.match(
		bodyOf(vision, '_LLM_Vision_Send'),
		/_LLM_Vision_CancelEngine\(\)\s+if !_LLM_Vision_CallbackCurrent\(CurrentFn\)\s+return false/
	);
}
validateManualRequester(agentAction, visionActions);
const manualRequesterInverses = [
	['agent', 'Candidate[Key] != Previous', 'false'],
	[
		'agent',
		'(Key == "agent_system2" || Key == "agent_mode") && Candidate[Key] != Previous\n\t\t_LLM_Agent_Generation += 1',
		'(Key == "agent_system2" || Key == "agent_mode") && Candidate[Key] != Previous\n\t\t_LLM_Agent_Generation += 0'
	],
	[
		'agent',
		'_LLM_Agent_ApplyCommitted.Bind(Key, Previous)',
		'_LLM_Agent_ApplyCommitted.Bind(Key, Normalized)'
	],
	['agent', 'if !(Committed is Integer) || Committed != true', 'if !Committed'],
	[
		'agent',
		'if !_LLM_Agent_IsCurrent(Flow) || A_IsSuspended\n\t\treturn',
		'if A_IsSuspended\n\t\treturn'
	],
	['vision', 'AuxGeneration := LLM_AuxGeneration()', 'AuxGeneration := 0'],
	[
		'vision',
		'if !_LLM_Vision_RequestScopeCurrent(AuxGeneration)\n\t\treturn false',
		'if false\n\t\treturn false'
	],
	[
		'vision',
		'_LLM_Vision_RenderIsCurrent.Bind(_LLM_Vision_Generation, AuxGeneration)',
		'_LLM_Vision_RenderIsCurrent.Bind(_LLM_Vision_Generation, LLM_AuxGeneration())'
	],
	['vision', '"requester_current", Requester', '"requester_current", (*) => true'],
	['vision', 'Result is Integer && Result == true', 'Result == true'],
	[
		'vision',
		'&& _LLM_Vision_RequestScopeCurrent(AuxGeneration)) ? true : false',
		'&& true) ? true : false'
	],
	['vision', 'AuxGeneration == LLM_AuxGeneration() && !A_IsSuspended', 'true && !A_IsSuspended'],
	['vision', '_LLM_Menu.Get("enabled", false) == true', 'true'],
	[
		'vision',
		'LLM_LocalModelOffer(Failure, false, Flow["requester_current"])',
		'LLM_LocalModelOffer(Failure, false, _LLM_Vision_RenderIsCurrent.Bind(Flow["generation"]))'
	],
	['vision', '"render_guard", Flow["requester_current"]', '"render_guard", (*) => true'],
	[
		'vision',
		'if _LLM_Vision_IsCurrent(Flow)\n\t\tLLM_Tooltip_Show(',
		'if true\n\t\tLLM_Tooltip_Show('
	],
	[
		'vision',
		'if _LLM_Vision_IsCurrent(Flow)\n\t\treturn _LLM_Menu_ShowManualPredictionNotice(Key)',
		'if true\n\t\treturn _LLM_Menu_ShowManualPredictionNotice(Key)'
	],
	[
		'vision',
		'Transport := _LLM_Engine_Port("http")\n\t\tif !_LLM_Vision_CallbackCurrent(CurrentFn)',
		'Transport := _LLM_Engine_Port("http")\n\t\tif false'
	],
	[
		'vision',
		'_LLM_Vision_CancelEngine()\n\tif !_LLM_Vision_CallbackCurrent(CurrentFn)',
		'_LLM_Vision_CancelEngine()\n\tif false'
	]
];
for (const [owner, original, replacement] of manualRequesterInverses) {
	const assert = require('node:assert/strict');
	const source = owner === 'agent' ? agentAction : visionActions;
	const changed = source.replace(original, replacement);
	assert.notEqual(changed, source, 'Manual requester inverse must change its actual seam.');
	assert.throws(() =>
		validateManualRequester(
			owner === 'agent' ? changed : agentAction,
			owner === 'vision' ? changed : visionActions
		)
	);
}
console.log(
	'Manual requester source currency: 19 causal source inverses passed; 25 added AHK cases UNRUN.'
);

// The picker must bind both retained arguments before the actual candidate callback.
function validateAgentPickerTail(actionSource, menuSource, transactionSource) {
	const assert = require('node:assert/strict');
	const declaration = actionSource.match(/^_LLM_Agent_ApplyCommitted\(([^\n]*)\) \{/m);
	assert.ok(declaration, 'Actual shared agent live tail must exist.');
	assert.deepEqual(
		declaration[1].split(',').map((value) => value.trim()),
		['Key', 'Previous', 'Candidate']
	);
	const save = menuSource.match(/^LLM_Agent_OnAppPickerSave\([^\n]*\) \{\n([\s\S]*?)\n\}/m);
	assert.ok(save, 'Actual application-picker save must exist.');
	assert.match(save[1], /_LLM_Agent_ApplyCommitted\.Bind\("agent_disabled_apps", Previous\)/);
	assert.match(save[1], /Previous := LLM_Agent_Setting\("agent_disabled_apps"\)/);
	// The save routes through the injected commit port when one is installed and the
	// native transaction otherwise; both must feed the same refusal check below.
	assert.match(save[1], /Committed := _LLM_Agent_CommitFn\.Call\(/);
	assert.match(save[1], /Committed := LLM_Menu_CommitMutation\(/);
	assert.match(save[1], /if !\(Committed is Integer\) \|\| Committed != true/);
	const tail = transactionSource.indexOf('try Applied := ApplyFn.Call(CandidateMenu)');
	const durable = transactionSource.indexOf('if !ConfigCommitBorrowedUpdates(');
	assert.ok(
		durable >= 0 && tail > durable,
		'Actual durable transaction supplies exactly the final candidate.'
	);
}
const pickerTransactions = read('ai/ui/menu/transactions.ahk');
validateAgentPickerTail(agentAction, agentMenu, pickerTransactions);
for (const [original, replacement] of [
	[
		'_LLM_Agent_ApplyCommitted.Bind("agent_disabled_apps", Previous)',
		'_LLM_Agent_ApplyCommitted.Bind("agent_disabled_apps")'
	],
	['if !(Committed is Integer) || Committed != true', 'if !Committed'],
	['Previous := LLM_Agent_Setting("agent_disabled_apps")', 'Previous := 0']
]) {
	const assert = require('node:assert/strict');
	const changed = agentMenu.replace(original, replacement);
	assert.notEqual(changed, agentMenu, 'Picker inverse must withdraw its real production seam.');
	assert.throws(() => validateAgentPickerTail(agentAction, changed, pickerTransactions));
}
console.log(
	'Agent app-picker callback: PASS (3 causal source inverses; authored native AHK cases UNRUN).'
);

if (errors.length > 0) {
	console.error('\x1b[31m[ERROR] Windows rewrite prompt wiring:\x1b[0m');
	for (const e of errors) console.error('    - ' + e);
	process.exit(1);
}
console.log(
	`\x1b[32m[OK] Windows rewrite prompt and prompt action wiring (${checks} checks).\x1b[0m`
);
