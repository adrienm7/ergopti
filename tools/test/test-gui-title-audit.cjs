// tools/test/test-gui-title-audit.cjs

/**
 * Exercises the title guard through its real CLI in private fixture repositories.
 * The mutations cover raw windows, branded wrapper inputs and translated titles.
 */
'use strict';
const { LOCALE_COUNT } = require('../lib/text/locale-set.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { spawnSync } = require('node:child_process');
const titles = require('../codegen/menu/codegen-window-titles.cjs');
const audit = path.resolve(__dirname, '../lint/audit-gui-titles.cjs');
const { isBranded, productNames } = require('../lint/audit-gui-titles.cjs');
const products = require('../lib/product/products.cjs');
const { fillCatalogue } = products;
const PRODUCT_NAMES = productNames();
const repository = path.resolve(__dirname, '../..');
const sharedManifest = JSON.parse(fs.readFileSync(path.join(repository, titles.SOURCE), 'utf8'));
const localeDirectory = repoPaths.abs('i18n', 'data/locales');
const localeNames = fs.readdirSync(localeDirectory).filter((name) => name.endsWith('.json'));
assert.equal(
	localeNames.length,
	LOCALE_COUNT,
	'every shipped locale participates in the title policy'
);
/**
 * Lists every locale key that names a native caption: each declared app and
 * presentation title, and every key spelled as a window or dialog title.
 * @param {object} manifest - The shared UI manifest.
 * @param {object} strings - One locale's strings.
 * @returns {string[]} Caption keys, each one fed to a brand-adding composer.
 */
function captionKeys(manifest, strings) {
	const keys = new Set();
	for (const entry of Object.values(manifest.apps)) {
		keys.add(entry.title_key);
		for (const variant of Object.values(entry.presentations || {})) keys.add(variant.title_key);
	}
	for (const entry of Object.values(manifest.native_presentations || {})) keys.add(entry.title_key);
	for (const key of Object.keys(strings))
		if (/(?:^|[._])(?:window|dialog)_title$/.test(key)) keys.add(key);
	return [...keys];
}
/**
 * Rejects a caption translation that already carries the product prefix.
 * @param {object} manifest - The shared UI manifest.
 * @param {Object<string, object>} locales - Strings by locale file name.
 * @returns {string[]} One "locale: key" entry per branded caption.
 */
function brandedCaptions(manifest, locales) {
	const found = [];
	for (const [locale, raw] of Object.entries(locales)) {
		// A caption names the product through {@app}: judge it as the driver shows it.
		const strings = fillCatalogue(raw);
		for (const key of captionKeys(manifest, strings))
			if (typeof strings[key] === 'string' && isBranded(strings[key], PRODUCT_NAMES))
				found.push(`${locale}: ${key}`);
	}
	return found;
}
const shippedLocales = Object.fromEntries(
	localeNames.map((locale) => [
		locale,
		fillCatalogue(JSON.parse(fs.readFileSync(path.join(localeDirectory, locale), 'utf8')))
	])
);
assert.deepEqual(
	brandedCaptions(sharedManifest, shippedLocales),
	[],
	'(window-title-brand-once) caption translations stay brandless: the composer adds the brand'
);
// (window-title-product-name) « Ergopti Lab » is the product name the
// maintainer chose for the layout editor window: admitted exactly, never as a
// prefix or with the composed brand in front of it.
assert.deepEqual(PRODUCT_NAMES, ['Ergopti Lab']);
assert.equal(isBranded('Ergopti Lab', PRODUCT_NAMES), false, 'the exact product name is a caption');
for (const value of [
	'Ergopti Lab 2',
	'Ergoptia — Ergopti Lab',
	'Ergopti',
	'Ergoptia',
	' Ergopti Lab'
])
	assert.equal(isBranded(value, PRODUCT_NAMES), true, `${value} still carries the brand`);
assert.equal(isBranded('Ergopti Lab', []), true, 'only a declared product name is admitted');
// The three composers show a product name as the whole title, and still brand
// every other caption.
{
	const generated = titles.render(
		{ prefix: 'Ergoptia', separator: ' — ', product_names: ['Ergopti Studio'] },
		{}
	);
	assert.match(generated.lua, /local PRODUCT_NAMES = \{ \["Ergopti Studio"\] = true, \}/);
	assert.match(generated.lua, /if PRODUCT_NAMES\[label\] then return label end/);
	assert.match(generated.ahk, /ProductNames := Map\("Ergopti Studio", true\)/);
	assert.match(generated.ahk, /if ProductNames\.Has\(Label\)\s+return Label/);
	assert.match(generated.swift, /let productNames: Set<String> = \["Ergopti Studio"\]/);
	assert.match(generated.swift, /if productNames\.contains\(label\) \{ return label \}/);
	assert.throws(
		() => titles.render({ prefix: 'P', separator: ' — ', product_names: [''] }, {}),
		TypeError
	);
	assert.throws(
		() => titles.render({ prefix: 'P', separator: ' — ', product_names: 'x' }, {}),
		TypeError
	);
}
// The scan sees the original doubled dialog caption and a branded app title.
for (const [key, value] of [
	['menu.llm.api_dialog_title', 'Ergoptia — API endpoint'],
	['dialog.unused_keys.title', 'Ergoptia — Réglages inutilisés'],
	['menu.paths.window_title', 'Ergopti — Paths'],
	['layout_editor.title', 'Ergopti Lab — Comparer'],
	// The catalogues name the product through a placeholder since 4a927c93b7.
	['menu.paths.window_title', '{@app} — Paths']
]) {
	const mutant = { 'fr.json': { ...shippedLocales['fr.json'], [key]: value } };
	assert.deepEqual(brandedCaptions(sharedManifest, mutant), [`fr.json: ${key}`]);
}
for (const locale of localeNames) {
	const strings = shippedLocales[locale];
	for (const [app, entry] of Object.entries(sharedManifest.apps)) {
		assert.equal(
			typeof strings[entry.title_key],
			'string',
			`${locale}: ${app} has its title translation`
		);
		assert.equal(
			isBranded(strings[entry.title_key], PRODUCT_NAMES),
			false,
			`${locale}: ${app} passes a bare title to the shared policy`
		);
	}
}
/** Verifies the real folder owner remains reachable without native calls in infra. */
function assertFolderAdapterOwnership(sources) {
	const code = (name) => sources[name].replace(/^\s*;.*$/gm, '');
	assert.match(
		code('adapter'),
		/class\s+_Ui_FolderNative\s*\{/,
		'the adapter owns the native ABI class'
	);
	assert.doesNotMatch(
		code('infra'),
		/class\s+_Ui_FolderNative\s*\{/,
		'infra cannot duplicate the native ABI class'
	);
	assert.doesNotMatch(
		code('infra'),
		/\b(?:DllCall|CallbackCreate|CallbackFree)\s*\(/,
		'native calls belong to the adapter rather than folder orchestration'
	);
	for (const method of [
		'SHBrowseForFolderW',
		'GetWindowThreadProcessId',
		'SetWindowTextW',
		'CoTaskMemFree'
	])
		assert.ok(
			code('adapter').includes(method),
			`the adapter retains the actual ${method} primitive`
		);
	assert.match(
		code('infra'),
		/Native\s*:=\s*_Ui_FolderNative\b/,
		'the actual folder owner uses the native adapter'
	);
	assert.match(
		code('infra'),
		/^#Include %A_LineFile%\\\.\.\\\.\.\\adapters\\native_folder_picker\.ahk$/m,
		'the folder owner includes its adapter for both production and private children'
	);
	assert.match(
		code('dialogs'),
		/^#Include %A_LineFile%\\\.\.\\native_folder_picker\.ahk$/m,
		'the caption delegate includes the actual folder orchestration'
	);
	assert.match(
		code('entry'),
		/^#Include core\/ui\/engine\/native_dialogs\.ahk$/m,
		'the production entry reaches the same caption owner'
	);
	assert.match(
		code('runner'),
		/^#Include \.\.\/core\/ui\/engine\/native_dialogs\.ahk$/m,
		'the headless runner reaches the same caption owner'
	);
}
const folderOwnerSources = Object.fromEntries(
	Object.entries({
		adapter: 'core/ui/adapters/native_folder_picker.ahk',
		infra: 'core/ui/engine/native_folder_picker.ahk',
		dialogs: 'core/ui/engine/native_dialogs.ahk',
		entry: 'Ergoptia.ahk',
		runner: 'tests/run_all.ahk'
	}).map(([name, relative]) => [
		name,
		fs.readFileSync(repoPaths.abs('ergoptia.windows', relative), 'utf8').replace(/^\uFEFF/, '')
	])
);
assertFolderAdapterOwnership(folderOwnerSources);
const folderMutations = [
	{
		...folderOwnerSources,
		infra: folderOwnerSources.infra + '\nDllCall("Shell32\\SHBrowseForFolderW")\n'
	},
	{ ...folderOwnerSources, infra: folderOwnerSources.infra + '\nCallbackCreate(Callback)\n' },
	{ ...folderOwnerSources, infra: folderOwnerSources.infra + '\nclass _Ui_FolderNative {}\n' },
	{
		...folderOwnerSources,
		infra: folderOwnerSources.infra.replace(/^#Include.*native_folder_picker\.ahk$/m, '')
	},
	{
		...folderOwnerSources,
		entry: folderOwnerSources.entry.replace(/^#Include core\/ui\/engine\/native_dialogs\.ahk$/m, '')
	},
	{
		...folderOwnerSources,
		runner: folderOwnerSources.runner.replace(
			/^#Include \.\.\/core\/ui\/engine\/native_dialogs\.ahk$/m,
			''
		)
	}
];
for (const mutant of folderMutations)
	assert.throws(
		() => assertFolderAdapterOwnership(mutant),
		assert.AssertionError,
		'native ownership and both real include graphs must reject each independent bypass'
	);
console.log(
	`Native folder adapter provenance mutations: ${folderMutations.length}/${folderMutations.length} passed.`
);

/** Rejects UI family coupling which can hide real folder ABI failures. */
function assertNativePolicyFamilyIsolation(source) {
	const body = (name) => {
		const found = source.match(new RegExp(`^${name}\\([^\\n]*\\) \\{\\n([\\s\\S]*?)^\\}`, 'm'));
		assert.ok(found && found[1].trim(), `${name} has a nonempty actual native case body`);
		return found[1];
	};
	const families = [
		[
			'dialogs',
			'_NDT_ActualNativeCaptionsAndResults',
			'_NDT_CheckDialogPolicy',
			'_NDT_ProbeSource'
		],
		[
			'file_picker',
			'_NDT_ActualNativeFilePickerCaptionsAndResults',
			'_NDT_CheckFilePickerPolicy',
			'_NDT_FilePickerProbeSource'
		],
		[
			'folder_picker',
			'_NDT_ActualNativeFolderPickerCaptionsAndResults',
			'_NDT_CheckFolderPickerPolicy',
			'_NDT_FolderPickerProbeSource'
		]
	];
	for (const [family, wrapper, handler, probe] of families) {
		assert.match(
			source,
			new RegExp(`^Test\\("[^"\\n]+\\(shared-window-titles\\)"[,]\\s*${wrapper}\\)`, 'm'),
			`${family} registers an independent case with the actual test runner`
		);
		assert.equal(
			body(wrapper).trim(),
			`_NDT_RunPolicyFamily("${family}", ${handler})`,
			`${family} cannot depend on another native UI family completing`
		);
		const checks = body(handler);
		assert.ok(
			checks.includes(`${probe}(Artifact, Owner)`),
			`${family} invokes its real native child`
		);
		assert.ok(
			checks.includes('_NDT_RunChild(A_AhkPath,'),
			`${family} checks owned native process completion`
		);
		for (const [, otherWrapper, otherHandler, otherProbe] of families) {
			if (otherHandler === handler) continue;
			for (const unrelated of [otherWrapper, otherHandler, otherProbe])
				assert.equal(
					checks.includes(`${unrelated}(`),
					false,
					`${family} cannot invoke ${unrelated}`
				);
		}
	}
	const ownership = body('_NDT_RunPolicyFamily');
	for (const invariant of [
		'"\\ergopti_native_" . Family',
		'Cases := _NDT_PolicyCases()',
		'generator.main(target)',
		'Owner := _NDT_NativeDialogOwner()',
		'CheckPolicy.Call(Index, Spec, Fixture, Artifact, Owner, Ownership)',
		'if Ownership.CanRetire',
		'DirDelete(Root, true)'
	])
		assert.ok(ownership.includes(invariant), `each family retains ${invariant}`);
	assert.match(
		ownership,
		/for Index, Spec in Cases \{[\s\S]*CheckPolicy\.Call/,
		'every family checks all independently generated policy cases'
	);
	const policies = body('_NDT_PolicyCases');
	assert.equal(
		(policies.match(/Expected:/g) || []).length,
		5,
		'each native family retains all five independent policy variants'
	);
	const picker = body('_NDT_FilePickerProbeSource');
	const baseline =
		'_NFPBaseline := FileSelect(35, _NFPOwnedFile, "Owned native baseline", "Owned files (*.txt)")';
	assert.ok(
		picker.includes(baseline),
		'the independent baseline calls the actual builtin directly with the exact filter'
	);
	assert.doesNotMatch(
		picker,
		/_NFPBaseline\s*:=\s*Ui_FileSelect\s*\(/,
		'the public delegate cannot answer its own baseline'
	);
	assert.ok(
		picker.indexOf(baseline) < picker.indexOf('_NFPSelected := Ui_FileSelect('),
		'the native baseline is observed before the delegate'
	);
	assert.ok(
		picker.includes('Type(_NFPBaseline) . "|" . _NFPBaseline'),
		'the direct baseline preserves native cancellation and result type'
	);
	const pickerChecks = body('_NDT_CheckFilePickerPolicy');
	for (const receipt of ['filter', 'types']) {
		const comparison = new RegExp(
			'AssertEqual\\(FileRead\\(PickerRoot \\. "\\\\baseline\\.' +
				receipt +
				'", "UTF-8"\\),\\s*FileRead\\(PickerRoot \\. "\\\\" \\. Kind \\. "\\.' +
				receipt +
				'", "UTF-8"\\)'
		);
		assert.match(
			pickerChecks,
			comparison,
			'each complete native receipt is compared exactly against the independent baseline'
		);
	}
	assert.ok(
		pickerChecks.includes('"items=2,truncated=0,selected=1|"'),
		'the actual direct baseline requires two filters and the first selection'
	);
	assert.ok(
		pickerChecks.includes('"String|", FileRead(PickerRoot . "\\baseline.result"'),
		'the direct native baseline must acknowledge cancellation'
	);
	assert.ok(
		body('_NDT_CheckFolderPickerPolicy').includes('"retired", FileRead('),
		'the independent folder case retains actual HWND retirement assertions'
	);
}
// The native dialog tests are split by concern; read them as one corpus.
const nativePolicySource = [
	'test_native_dialog_titles.ahk',
	'test_native_file_filter_behavior.ahk',
	'test_native_folder_orchestration.ahk',
	'test_native_file_filter_diagnostics.ahk'
]
	.map((file) =>
		fs.readFileSync(repoPaths.abs('ergoptia.windows', 'tests/unit/core/ui/windows', file), 'utf8')
	)
	.join('\n');
assertNativePolicyFamilyIsolation(nativePolicySource);
for (const original of [
	'AssertEqual(FileRead(PickerRoot . "\\baseline.filter", "UTF-8"),',
	'AssertEqual(FileRead(PickerRoot . "\\baseline.types", "UTF-8"),'
]) {
	const mutant = nativePolicySource.replace(original, original.replace('baseline', 'selected'));
	assert.notEqual(
		mutant,
		nativePolicySource,
		'each baseline mutation changes its actual comparison'
	);
	assert.throws(
		() => assertNativePolicyFamilyIsolation(mutant),
		assert.AssertionError,
		'a delegate cannot supply its own expected native receipt'
	);
}
/** Guards statement separators separately from escaped child string contents. */
function assertNativeProbeStatementSeparators(source) {
	const body = source.match(/^_NDT_FilePickerProbeSource\([^\n]*\) \{\n([\s\S]*?)^\}/m);
	assert.ok(body && body[1].trim(), 'the actual file-picker source producer is present');
	const statements = body[1].split('\n').filter((line) => line.includes('PickerTypeReceipt .= '));
	assert.equal(statements.length, 2, 'both bounded native type-label receipts participate');
	for (const statement of statements) {
		assert.match(
			statement,
			/' \. "`n"$/,
			'generated native statements end with physical LF rather than literal backtick-n'
		);
		assert.ok(
			statement.includes('"``r", "\\r"') && statement.includes('"``n", "\\n"'),
			'captured text escapes CR/LF inside the native string literal independently'
		);
	}
	return statements;
}
const nativeReceiptStatements = assertNativeProbeStatementSeparators(nativePolicySource);
for (const statement of nativeReceiptStatements) {
	const mutant = nativePolicySource.replace(statement, statement.replace(/"`n"$/, '"``n"'));
	assert.notEqual(
		mutant,
		nativePolicySource,
		'each separator mutation targets one actual producer'
	);
	assert.throws(
		() => assertNativeProbeStatementSeparators(mutant),
		assert.AssertionError,
		'each original invalid native statement separator is independently rejected'
	);
}
console.log('Native file-picker statement separator mutations: 2/2 passed.');

/** Guards actual native shell-view proof and its independent no-filter control. */
function assertNativeFileFilterBehavior(source) {
	const body = (name) => {
		const found = source.match(new RegExp(`^${name}\\([^\\n]*\\) \\{\\n([\\s\\S]*?)^\\}`, 'm'));
		assert.ok(found && found[1].trim(), `${name} participates in the native behavioral proof`);
		return found[1];
	};
	assert.match(
		source,
		/^Test\("native file filter:[^"\n]+\(shared-window-titles\)"[,]\s*_NDT_ActualNativeFileFilterBehavior\)/m,
		'genuine filter behavior registers independently of the original friendly-label case'
	);
	assert.equal(
		body('_NDT_ActualNativeFileFilterBehavior').trim(),
		'_NDT_RunPolicyFamily("file_filter_behavior", _NDT_CheckFileFilterBehaviorPolicy)',
		'the behavioral family retains all five real generated caption policies'
	);
	assert.ok(
		source.indexOf('Test("native file filter:') > source.indexOf('Test("native file picker:'),
		'the original exact label failure cannot prevent the independent behavioral case running'
	);
	const checks = body('_NDT_CheckFileFilterBehaviorPolicy');
	for (const invariant of [
		'_NDT_FileFilterObserverSource(_NDT_FileFilterUiaOwner())',
		'_NDT_FileFilterBehaviorProbeSource(Artifact, Owner, FilterObserver)',
		'for FilterKind in ["selected", "cancelled"]',
		'FileRead(FilterRoot . "\\" . FilterKind . ".observer.behavior", "UTF-8")',
		'FileRead(FilterRoot . "\\" . FilterKind . ".retirement", "UTF-8")',
		'"Array|0"',
		'"\\selected.result"',
		'if Index != 5',
		'_NDT_MutateDelegatedFilter(FilterSource, "")',
		'_NDT_MutateDelegatedFilter(FilterSource, "Changed label (*.txt)")',
		'["/ErrorStdOut", LabelMutationHarness, LabelMutationRoot], Ownership, 2, FilterBudgets.ChildMs)',
		'"Owned BIN visible under the restricted file filter", _NDT_RunChild(A_AhkPath,',
		'["/ErrorStdOut", MutationHarness, MutationRoot], Ownership, 2, FilterBudgets.ChildMs)'
	])
		assert.ok(checks.includes(invariant), `the real positive/control cases retain ${invariant}`);
	assert.ok(
		checks.indexOf('if Index != 5') > checks.indexOf('"Array|0"'),
		'all positive policies and modal assertions precede the no-filter control'
	);
	const mutation = body('_NDT_MutateDelegatedFilter');
	for (const invariant of [
		'for NativeOptions in ["35", \'"M35"\']',
		"Boundary := 'Ui_FileSelect('",
		"Changed := 'Ui_FileSelect('",
		'StrReplace(ProbeSource, Boundary, Changed, , &Mutations)',
		'AssertEqual(1, Mutations',
		'return ProbeSource'
	])
		assert.ok(
			mutation.includes(invariant),
			'filter controls mutate only each exact public delegate call'
		);
	assert.doesNotMatch(
		mutation,
		/(?<!Ui_)\bFileSelect\(/,
		'filter controls cannot corrupt the independent builtin baseline'
	);
	const observer = body('_NDT_FileFilterObserverSource');
	for (const invariant of [
		'ObserverProcess == DllCall("GetCurrentProcessId", "UInt")',
		'UIA.ElementFromHandle(ObserverView, , false)',
		'UIA.ConnectionTimeout := ObserverUiaTimeoutMs',
		'UIA.TransactionTimeout := ObserverUiaTimeoutMs',
		'ObserverElement.ProcessId != ObserverProcess',
		'StrSplit(FileRead(ObserverArgs[8], "UTF-8"), "|")',
		'ObserverItems[1] != ObserverExpectedItems[1] || ObserverItems[2] != ObserverExpectedItems[2]',
		'"shell32\\SHCreateItemFromParsingName"',
		'ComCall(5, ObserverItem, "UInt", 0, "Ptr*", &ObserverDisplay)',
		'return ObserverName == ObserverTypedName ? [ObserverName] : [ObserverName, ObserverTypedName]',
		'OwnerItems := _NFO_Census(OwnerElement)',
		'ObserverRestoredItems := _NFO_Census(ObserverElement)',
		'return OwnerElement.FindElements([{Type: "ListItem"}, {Type: "DataItem"}])',
		'catch OSError as OwnerQueryFailure {',
		'if (OwnerQueryFailure.Number & 0xFFFFFFFF) != 0x80131505',
		'throw OwnerQueryFailure',
		'ObserverInitialItems := 0',
		'_NFO_Visible(OwnerItems, OwnerNames, OwnerProcess) {',
		'for OwnerCandidate in OwnerItems {',
		'if OwnerCandidate.Name == OwnerName',
		'OwnerMatches.Push(OwnerCandidate)',
		'if OwnerMatches.Length > 1',
		'OwnerMatch.ProcessId != OwnerProcess',
		'if !OwnerMatch.IsOffscreen',
		'WinGetPID("ahk_id " . OwnerHandle) != OwnerProcess',
		'DllCall("GetDlgCtrlID", "Ptr", OwnerView, "Int") != 1121',
		'DllCall("GetDlgCtrlID", "Ptr", OwnerType, "Int") != 1136',
		'ControlChooseIndex(2, ObserverType)',
		'ControlChooseIndex(1, ObserverType)',
		'((A_TickCount - ObserverStarted) & 0xFFFFFFFF) >= ObserverWaitMs',
		'txt-visible|bin-hidden|all-files-bin-visible|restored-txt-visible|restored-bin-hidden|separate-client|owner-fenced',
		'ObserverErrorText := ObserverFailure.Message',
		'if ObserverFailure is OSError {',
		'ObserverErrorPhase := "not-started"',
		'SubStr(FileRead(A_Args[1] . ".phase", "UTF-8"), 1, 128)',
		'} catch as PhaseFailure {',
		'PhaseFailure is OSError ? PhaseFailure.Number : Type(PhaseFailure)',
		'SubStr(ObserverFailure.What, 1, 128)',
		'ObserverFailure.Line',
		'FileAppend(ObserverErrorText, A_Args[1] . ".failure", "UTF-8-RAW")'
	])
		assert.ok(observer.includes(invariant), `the separate native client retains ${invariant}`);
	// Each settling poll owns one fresh census; exact names and custody are
	// checked locally so provider traversal is not repeated for every spelling.
	// One census owner traverses the shell view; a UIA provider timeout there
	// is an empty census polled again, any other native failure stays primary.
	assert.equal(
		(observer.match(/\.FindElements\(/g) || []).length,
		1,
		'only the one census owner traverses the shell view'
	);
	assert.equal(
		(observer.match(/:= _NFO_Census\((?:Owner|Observer)Element\)/g) || []).length,
		2,
		'only the initial/all-files poll and restored-filter poll take a census'
	);
	assert.ok(
		observer.includes(
			'_NFO_Visible(ObserverRestoredItems, ObserverTxtNames, ObserverProcess) && !_NFO_Visible(ObserverRestoredItems, ObserverBinNames, ObserverProcess)'
		),
		'both restored-filter predicates consume the same fresh census'
	);
	for (const phase of [
		'entry',
		'com',
		'shell-items',
		'uia-provider',
		'restricted-txt',
		'restricted-bin',
		'all-files',
		'restored',
		'complete'
	])
		assert.ok(
			observer.includes(`_NFO_Phase("${phase}", ObserverPhaseStarted)`),
			`the owned observer retains its exact ${phase} progress receipt`
		);
	assert.ok(
		observer.includes('ObserverPhaseFile.Write(ObserverPhaseToken . "|elapsed_ms="'),
		'phase receipts contain only fixed stage tokens and elapsed milliseconds'
	);
	assert.equal(
		observer.includes('InStr('),
		false,
		'no loose filename substring can prove file visibility'
	);
	assert.equal(
		observer.includes('GetChildren('),
		false,
		'the client never dumps unrelated view children'
	);
	const capture = body('_NDT_FileFilterCaptureSource');
	for (const invariant of [
		'DllCall("GetDlgCtrlID", "Ptr", PickerViewCandidate, "Int") == 1121',
		'DllCall("IsChild", "Ptr", Hwnd, "Ptr", PickerShellView)',
		'_NFPRoot . "\\baseline.filter", _NFPViewWaitMs, _NFPUiaTimeoutMs]',
		'PickerObserverHandle := ComObject("WScript.Shell").Exec(PickerObserverCommand)',
		'SubStr(FileRead(PickerObserverReceipt . ".phase", "UTF-8"), 1, 128)',
		'PickerObserverHandle.StdOut.ReadAll()',
		'PickerObserverHandle.StdErr.ReadAll()',
		'if PickerObserverErrors != ""',
		'PickerObserverHandle.Terminate()',
		'((A_TickCount - PickerObserverStarted) & 0xFFFFFFFF) < _NFPObserverBudgetMs',
		'if PickerObserverExit != 0',
		'PickerObserverOutput != "owned-filter-observed" || PickerObserverFailure != ""',
		'FileRead(PickerObserverReceipt . ".ack", "UTF-8") != "owned-filter-observed"'
	])
		assert.ok(capture.includes(invariant), `the modal owner retains ${invariant}`);
	assert.equal(
		capture.includes('GetDlgItem'),
		false,
		'the real shell view is found among owned descendants'
	);
	const probe = body('_NDT_FileFilterBehaviorProbeSource');
	for (const invariant of [
		'BehaviorSource := _NDT_FilePickerProbeSource(Artifact, Owner)',
		'DirCreate(_NFPRoot . "\\items")',
		'"\\items\\visible-filter-owned.txt"',
		'"\\items\\hidden-filter-owned.bin"',
		'if _NFPMode != "baseline" {',
		'_NDT_FileFilterCaptureSource()',
		'AssertEqual(1, ObserverBoundaries',
		'DllCall("IsWindow", "Ptr", _NFPLastHwnd)',
		'AssertEqual(1, RetirementBoundaries'
	])
		assert.ok(probe.includes(invariant), `the actual native producer retains ${invariant}`);
	assert.match(
		source,
		/^_NDT_RunChild\([^\n]*TimeoutMs := TEST_NATIVE_SETTLE_TIMEOUT_MS\) \{/m,
		'unrelated native families keep the bound of the suite'
	);
	assert.match(
		body('_NDT_RunChild'),
		/TickElapsed\(Started\) < TimeoutMs/,
		'the owned process enforces its selected bound'
	);
	const budgets = body('_NDT_FileFilterBudgets');
	for (const invariant of [
		'UiaTimeoutMs := TEST_NATIVE_SETTLE_TIMEOUT_MS // 4',
		'ViewWaitMs := TEST_NATIVE_SETTLE_TIMEOUT_MS',
		'ShellSpellings := 2',
		'VisibleCalls := ShellSpellings * 3',
		'AbsentCalls := ShellSpellings',
		'TransitionCalls := VisibleCalls * 2 + VisibleCalls + AbsentCalls',
		'SetupCalls := 2',
		'ObserverMs := 3 * ViewWaitMs + (TransitionCalls + AbsentCalls + SetupCalls) * UiaTimeoutMs',
		'ChildMs: TEST_NATIVE_SETTLE_TIMEOUT_MS + 2 * ObserverMs'
	])
		assert.ok(
			budgets.includes(invariant),
			'the process bounds derive from the native query and transition bounds'
		);
	for (const index of [1, 2])
		assert.ok(
			observer.includes(
				'ControlChooseIndex(' +
					index +
					', ObserverType)\' . "`n"\n\t\t. \'ObserverStarted := A_TickCount'
			),
			'each native filter transition starts its own settling interval'
		);
	for (const invariant of [
		'ObserverWaitMs := Integer(ObserverArgs[9])',
		'ObserverUiaTimeoutMs := Integer(ObserverArgs[10])'
	])
		assert.ok(
			observer.includes(invariant),
			'the native client receives its canonical bounds through actual arguments'
		);
	for (const field of ['ObserverMs', 'ViewWaitMs', 'UiaTimeoutMs'])
		assert.ok(
			probe.includes('FilterBudgets.' + field),
			'the picker consumes every canonical native budget'
		);
	assert.ok(
		checks.includes(
			'["/ErrorStdOut", FilterHarness, FilterRoot], Ownership, 0, FilterBudgets.ChildMs)'
		),
		'the genuine child uses the bound for both real observers'
	);
}
assertNativeFileFilterBehavior(nativePolicySource);
const nativeBehaviorMutations = [
	nativePolicySource.replace(
		'UiaTimeoutMs := TEST_NATIVE_SETTLE_TIMEOUT_MS // 4',
		'UiaTimeoutMs := 1000'
	),
	nativePolicySource.replace('ViewWaitMs := TEST_NATIVE_SETTLE_TIMEOUT_MS', 'ViewWaitMs := 8000'),
	nativePolicySource.replace('ObserverMs := 3 * ViewWaitMs', 'ObserverMs := 30 * ViewWaitMs'),
	nativePolicySource.replace(
		'ObserverWaitMs := Integer(ObserverArgs[9])',
		'ObserverWaitMs := 8000'
	),
	nativePolicySource.replace(
		/^Test\("native file filter:[^"\n]+\(shared-window-titles\)"[,]\s*_NDT_ActualNativeFileFilterBehavior\)/m,
		(registration) => registration.replace(/^Test\(/, 'DisabledCase(')
	),
	nativePolicySource.replace(
		'OwnerCandidate.Name == OwnerName',
		'InStr(OwnerCandidate.Name, OwnerName)'
	),
	nativePolicySource.replace('OwnerCandidate.Name == OwnerName', 'OwnerCandidate.Name = OwnerName'),
	nativePolicySource.replace('if OwnerMatches.Length > 1', 'if OwnerMatches.Length > 2'),
	nativePolicySource.replace(
		'OwnerMatch.ProcessId != OwnerProcess',
		'OwnerMatch.ProcessId == OwnerProcess'
	),
	nativePolicySource.replace('if !OwnerMatch.IsOffscreen', 'if OwnerMatch.IsOffscreen'),
	nativePolicySource.replace(
		'ObserverInitialItems := 0',
		'ObserverInitialItems := ObserverRestoredItems'
	),
	nativePolicySource.replace(
		'ObserverRestoredItems := _NFO_Census(ObserverElement)',
		'ObserverRestoredItems := ObserverInitialItems'
	),
	nativePolicySource.replace(
		'if (OwnerQueryFailure.Number & 0xFFFFFFFF) != 0x80131505',
		'if false'
	),
	nativePolicySource.replace('throw OwnerQueryFailure', 'return []'),
	nativePolicySource.replace(
		'OwnerMatches := []',
		'OwnerMatches := OwnerElement.FindElements([{Type: "ListItem"}, {Type: "DataItem"}])'
	),
	nativePolicySource.replace(
		'ControlChooseIndex(2, ObserverType)',
		'ControlChooseIndex(1, ObserverType)'
	),
	nativePolicySource.replace('ObserverProcess == DllCall("GetCurrentProcessId", "UInt")', 'false'),
	nativePolicySource.replace('if Index != 5', 'if Index != 1'),
	nativePolicySource.replace(
		'_NFO_Phase("uia-provider", ObserverPhaseStarted)',
		'_NFO_Phase("skipped", ObserverPhaseStarted)'
	),
	nativePolicySource.replace(
		'SubStr(FileRead(PickerObserverReceipt . ".phase", "UTF-8"), 1, 128)',
		'"phase skipped"'
	),
	nativePolicySource.replace(
		'((A_TickCount - PickerObserverStarted) & 0xFFFFFFFF) < _NFPObserverBudgetMs',
		'((A_TickCount - PickerObserverStarted) & 0xFFFFFFFF) < 10000'
	),
	nativePolicySource.replace('if PickerObserverErrors != ""', 'if false'),
	nativePolicySource.replace('PickerObserverHandle.Terminate()', 'PickerObserverHandle.Status'),
	nativePolicySource.replace(
		'Ownership, 2, FilterBudgets.ChildMs),\n\t\t"removing the real native filter',
		'Ownership, 0, FilterBudgets.ChildMs),\n\t\t"removing the real native filter'
	)
];
for (const mutant of nativeBehaviorMutations) {
	assert.notEqual(
		mutant,
		nativePolicySource,
		'each native behavior mutation targets an actual owner'
	);
	assert.throws(() => assertNativeFileFilterBehavior(mutant), assert.AssertionError);
}
console.log(
	`Native file-filter behavior mutations: ${nativeBehaviorMutations.length}/${nativeBehaviorMutations.length} passed.`
);

for (const [before, after, guard] of [
	[
		'_NFPBaseline := FileSelect(',
		'_NFPBaseline := Ui_FileSelect(',
		assertNativePolicyFamilyIsolation
	],
	[
		'_NFPBaseline := FileSelect(35, _NFPOwnedFile, "Owned native baseline", "Owned files (*.txt)")',
		'_NFPBaseline := FileSelect(35, _NFPOwnedFile, "Owned native baseline", "Wrong files (*.txt)")',
		assertNativePolicyFamilyIsolation
	],
	[
		'StrSplit(FileRead(ObserverArgs[8], "UTF-8"), "|")',
		'StrSplit(FileRead(ObserverArgs[7], "UTF-8"), "|")',
		assertNativeFileFilterBehavior
	],
	[
		'ObserverItems[1] != ObserverExpectedItems[1]',
		'ObserverItems[1] != ObserverItems[1]',
		assertNativeFileFilterBehavior
	],
	["Boundary := 'Ui_FileSelect('", "Boundary := 'FileSelect('", assertNativeFileFilterBehavior],
	[
		'_NDT_MutateDelegatedFilter(FilterSource, "")',
		'_NDT_MutateDelegatedFilter(FilterSource, "Owned files (*.txt)")',
		assertNativeFileFilterBehavior
	],
	['if _NFPMode != "baseline" {', 'if true {', assertNativeFileFilterBehavior]
]) {
	const mutant = nativePolicySource.replace(before, after);
	assert.notEqual(
		mutant,
		nativePolicySource,
		'each independent baseline mutation targets a real source boundary'
	);
	assert.throws(
		() => guard(mutant),
		assert.AssertionError,
		'native baseline ownership and exact observations reject each bypass'
	);
}
console.log('Native independent file baseline mutations: 7/7 passed.');

// Each diagnostic withdrawal must refuse the actual generated observer source;
// the original semantic message is retained before optional native facts.
const nativeFailureDiagnosticMutations = [
	['ObserverErrorText := ObserverFailure.Message', 'ObserverErrorText := ""'],
	['if ObserverFailure is OSError {', 'if false {'],
	['SubStr(FileRead(A_Args[1] . ".phase", "UTF-8"), 1, 128)', '"phase omitted"'],
	['} catch as PhaseFailure {', '} catch {'],
	['PhaseFailure is OSError ? PhaseFailure.Number : Type(PhaseFailure)', '0'],
	['SubStr(ObserverFailure.What, 1, 128)', '"what omitted"'],
	['ObserverFailure.Line', '0'],
	[
		'FileAppend(ObserverErrorText, A_Args[1] . ".failure", "UTF-8-RAW")',
		'FileAppend(ObserverFailure.Message, A_Args[1] . ".failure", "UTF-8-RAW")'
	]
];
for (const [before, after] of nativeFailureDiagnosticMutations) {
	const mutant = nativePolicySource.replace(before, after);
	assert.notEqual(mutant, nativePolicySource, 'Each diagnostic withdrawal targets actual source.');
	assert.throws(() => assertNativeFileFilterBehavior(mutant), assert.AssertionError);
}
console.log(
	`Native failure diagnostic mutations: ${nativeFailureDiagnosticMutations.length}/${nativeFailureDiagnosticMutations.length} passed.`
);

const nativePolicyMutations = [
	nativePolicySource.replace(
		/Test\("native folder picker:[\s\S]*?_NDT_ActualNativeFolderPickerCaptionsAndResults\)/,
		''
	),
	nativePolicySource.replace(
		'_NDT_RunPolicyFamily("folder_picker", _NDT_CheckFolderPickerPolicy)',
		'_NDT_RunPolicyFamily("folder_picker", _NDT_CheckFilePickerPolicy)'
	),
	nativePolicySource.replace(
		'FileAppend(_NDT_FolderPickerProbeSource(Artifact, Owner)',
		'FileAppend(_NDT_FilePickerProbeSource(Artifact, Owner)'
	),
	nativePolicySource.replace(
		'CheckPolicy.Call(Index, Spec, Fixture, Artifact, Owner, Ownership)',
		'_NDT_CheckFilePickerPolicy(Index, Spec, Fixture, Artifact, Owner, Ownership)'
	),
	nativePolicySource.replace('generator.main(target)', 'generator.skipped(target)'),
	nativePolicySource.replaceAll(
		'if Ownership.CanRetire\n\t\t\tDirDelete(Root, true)',
		'if true\n\t\t\tDirDelete(Root, true)'
	),
	nativePolicySource.replace(
		'AssertEqual(FileRead(PickerRoot . "\\baseline.filter", "UTF-8"),',
		'AssertEqual(FileRead(PickerRoot . "\\selected.filter", "UTF-8"),'
	)
];
for (const mutant of nativePolicyMutations) {
	assert.notEqual(
		mutant,
		nativePolicySource,
		'each independent family mutation changes actual source'
	);
	assert.throws(
		() => assertNativePolicyFamilyIsolation(mutant),
		assert.AssertionError,
		'native UI families reject missing registration, coupling and weakened receipts'
	);
}
console.log(
	`Native UI policy family isolation mutations: ${nativePolicyMutations.length}/${nativePolicyMutations.length} passed.`
);

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-title-audit-'));
const sourcePath = (platform) =>
	`${repoPaths.expand('{ergoptia}')}/src/${platform}/ui/error_dialog/init.${platform === 'windows' ? 'ahk' : 'lua'}`;
function put(relative, content) {
	const target = path.join(root, relative);
	fs.mkdirSync(path.dirname(target), { recursive: true });
	fs.writeFileSync(target, content);
}
const cases = [
	[
		'windows',
		'FileSelect(33, Root, "Tools", "Owned files (*.txt)")',
		1,
		'raw native file picker cannot bypass policy'
	],
	[
		'windows',
		'FileSelect("M33", Root, "Ergoptia — Tools")',
		1,
		'prebranded file picker still bypasses policy'
	],
	[
		'windows',
		'Ui_FileSelect(33, "ErgoptiPlus path", "Tools", "ErgoptiPlus files (*.txt)")',
		0,
		'only the third file picker argument is a caption'
	],
	[
		'windows',
		'Ui_FileSelect(33, Root, "Ergoptia — Tools")',
		1,
		'file picker caption cannot be branded twice'
	],
	[
		'windows',
		'Ui_FileSelect(33, Root, t("editor.personal_info.window_title"))',
		1,
		'translated file picker caption cannot retain stale branding'
	],
	['windows', 'Ui_FileSelect(33, Root)', 0, 'omitted file picker caption belongs to shared policy'],
	[
		'windows',
		'Ui_FileSelect(Options := "", RootDir := "", Title := "", Filter := "") {\nreturn FileSelect(Options, RootDir, WindowTitle(Title), Filter)\n}',
		0,
		'actual file picker delegate owns the third argument',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_FileSelect(Options, RootDir, Title, Filter) {\nreturn FileSelect(Options, RootDir, Title, Filter)\n}',
		1,
		'file picker owner cannot drop policy',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_FileSelect(Options, RootDir, Title, Filter) {\nreturn FileSelect(Options, WindowTitle(Title), Title, Filter)\n}',
		1,
		'file picker policy on the root path does not own the caption',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Other(Options, RootDir, Title, Filter) {\nreturn FileSelect(Options, RootDir, WindowTitle(Title), Filter)\n}',
		1,
		'another file picker function cannot duplicate the native owner',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	['windows', 'MsgBox("Body", "Tools")', 1, 'raw message box has no caption owner'],
	[
		'windows',
		'MsgBox("Body", "Ergoptia — Tools")',
		1,
		'prebranded message box still bypasses policy'
	],
	[
		'windows',
		'MsgBox("Body", DynamicTitle, "YesNo")',
		1,
		'dynamic message box cannot bypass policy'
	],
	[
		'windows',
		'MsgBox(Body := "Body", DynamicTitle, "YesNo")',
		1,
		'argument assignment cannot disguise a raw native call as a definition'
	],
	[
		'windows',
		'if MsgBox("Body", "Tools", "YesNo") {\nreturn\n}',
		1,
		'conditional raw call is not a function declaration'
	],
	[
		'windows',
		'InputBox("Body", "Tools", "Password", "Secret")',
		1,
		'raw native input bypass is blocking'
	],
	[
		'windows',
		'Ui_MsgBox("ErgoptiPlus appears in this body", "Tools", "Icon!")',
		0,
		'only caption arguments are branded'
	],
	[
		'windows',
		'Ui_MsgBox("Body", "Ergoptia — Tools")',
		1,
		'message caption cannot be branded twice'
	],
	[
		'windows',
		'if Ui_MsgBox("Body", "Ergoptia — Tools", "YesNo") {\nreturn\n}',
		1,
		'conditional wrapper caption is still checked'
	],
	[
		'windows',
		'Ui_InputBox("Body", t("editor.personal_info.window_title"))',
		1,
		'one translated prebranded input caption is blocking'
	],
	[
		'windows',
		'Title := "Ergoptia — Tools"\nUi_InputBox("Body", Title)',
		1,
		'input caption aliases cannot bypass double-prefix guard'
	],
	[
		'windows',
		'Ui_MsgBox("Body")\nUi_InputBox("Body", "")',
		0,
		'empty captions belong to shared product policy'
	],
	[
		'windows',
		'Ui_MsgBox(Text := "", Title := "", Options := "") {\nreturn MsgBox(Text, WindowTitle(Title), Options)\n}',
		0,
		'actual native message delegate owns its caption',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_InputBox(Prompt := "", Title := "", Options := "", Default := "") {\nreturn InputBox(Prompt, WindowTitle(Title), Options, Default)\n}',
		0,
		'actual native input delegate owns its caption',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_InputBox(Prompt := "", Title := "", Options := "", Default := "") {\nCaption := WindowTitle(Title)\nOpen := true, OpenCaption := Caption\ntry return InputBox(Prompt, Caption, Options, Default)\n}',
		0,
		'the one-at-a-time input delegate names its composed caption once',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_InputBox(Prompt := "", Title := "", Options := "", Default := "") {\nCaption := WindowTitle(Title)\nCaption := Title\nreturn InputBox(Prompt, Caption, Options, Default)\n}',
		1,
		'a named caption reassigned after its composition bypasses the shared caption',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_InputBox(Prompt := "", Title := "", Options := "", Default := "") {\nCaption := WindowTitle(Title) . " (2)"\nreturn InputBox(Prompt, Caption, Options, Default)\n}',
		1,
		'a named caption extended after its composition bypasses the shared caption',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_InputBox(Prompt := "", Title := "", Options := "", Default := "") {\nCaption := Title\nreturn InputBox(Prompt, Caption, Options, Default)\n}',
		1,
		'a named caption never composed bypasses the shared caption',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_MsgBox(Text, Title, Options) {\nreturn MsgBox(Text, Title, Options)\n}',
		1,
		'central delegate itself cannot drop policy',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Other(Text, Title, Options) {\nreturn MsgBox(Text, WindowTitle(Title), Options)\n}',
		1,
		'other function in owner file cannot bypass central delegate',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_MsgBox(Text, Title, Options) {\nreturn MsgBox(Text, WindowTitle(Title), Options)\n}',
		1,
		'copying a delegate to another file cannot create another caption owner'
	],
	[
		'windows',
		'Bundle_Init() {\n' + 'MsgBox("Fatal", "ErgoptiPlus")\n'.repeat(6) + '}',
		1,
		'all six former bootstrap exceptions now require shared policy',
		repoPaths.expand('{ergoptia.windows}/core/lifecycle/engine/bundle.ahk')
	],
	[
		'windows',
		'Bundle_Init() {\n' + 'MsgBox("Fatal", "ErgoptiPlus")\n'.repeat(7) + '}',
		1,
		'additional bootstrap native calls cannot bypass shared policy',
		repoPaths.expand('{ergoptia.windows}/core/lifecycle/engine/bundle.ahk')
	],
	[
		'windows',
		'ErgoptiGlobalErrorHandler(Exc, Mode) {\nMsgBox("Fatal", "Ergoptia — erreur de démarrage")\n}',
		1,
		'the original startup error caption no longer bypasses policy',
		repoPaths.expand('{ergoptia.windows}/diagnostics/engine/reports/error_net.ahk')
	],
	[
		'windows',
		'Bundle_Init() {\n' + 'Ui_MsgBox("Fatal", "")\n'.repeat(6) + '}',
		0,
		'all six bundle startup calls use the shared owner',
		repoPaths.expand('{ergoptia.windows}/core/lifecycle/engine/bundle.ahk')
	],
	[
		'windows',
		'ErgoptiGlobalErrorHandler(Exc, Mode) {\nUi_MsgBox("Fatal", "erreur de démarrage")\n}',
		0,
		'the startup error supplies a brandless caption',
		repoPaths.expand('{ergoptia.windows}/diagnostics/engine/reports/error_net.ahk')
	],
	[
		'windows',
		'Other() {\nMsgBox("Fatal", "ErgoptiPlus")\n}',
		1,
		'bootstrap file cannot authorize another native owner',
		repoPaths.expand('{ergoptia.windows}/diagnostics/engine/reports/error_net.ahk')
	],
	[
		'windows',
		'g := Gui("+Resize", t("common.error_title"))',
		1,
		'translated raw Gui bypass is blocking'
	],
	['windows', 'g := Gui("+Resize", DynamicTitle)', 1, 'dynamic raw Gui bypass is blocking'],
	[
		'windows',
		'g := Gui("+Resize", "Ergoptia — Tools")',
		1,
		'branded raw Gui still bypasses shared policy'
	],
	[
		'windows',
		'g := Gui("-Caption +AlwaysOnTop", "Overlay")',
		0,
		'captionless overlays retain native options'
	],
	['windows', 'return Gui(Options, WindowTitle(Name))', 0, 'native factory composes its caption'],
	[
		'windows',
		'First() {\nTitle := "Ergoptia — Tools"\n}\nSecond(Title) {\ng := Gui_Create("", Title)\n}',
		0,
		'do not borrow aliases across AHK functions'
	],
	[
		'macos',
		'local function first()\n local title = "Ergoptia — Tools"\nend\nlocal function second(title)\n ui_builder.window_title(title)\nend',
		0,
		'do not borrow aliases across Lua functions'
	],
	[
		'windows',
		'return Gui_Create("+Resize +AlwaysOnTop +MinSize440x320", "Ergoptia — " . t("common.error_title"))',
		1,
		'real error dialog double prefix'
	],
	[
		'windows',
		'return Gui_Create("+Resize +AlwaysOnTop +MinSize440x320", t("common.error_title"))',
		0,
		'removing the prefix repairs the same call'
	],
	[
		'windows',
		'Host.Opts := Map("Title", "Ergoptia — " . t("common.error_title"),\n\t"NoActivate", true)',
		1,
		'original cleanup window host label branded before the host composes it'
	],
	[
		'windows',
		'Host.Opts := Map("NoActivate", true, "Title", t("common.error_title"))',
		0,
		'a brandless host label in any option position'
	],
	[
		'windows',
		'Host.Opts := Map("Title", t("editor.personal_info.window_title"))',
		1,
		'translated host label cannot retain stale branding'
	],
	[
		'windows',
		'Label := "Ergoptia — Tools"\nHost.Opts := Map("Title", Label)',
		1,
		'host label aliases are followed'
	],
	[
		'windows',
		'Existing.Opts["Title"] := "Ergoptia — " . t("common.error_title")',
		1,
		'a retitled host label cannot be branded'
	],
	['windows', 'Existing.Opts["Title"] := t("common.error_title")', 0, 'brandless retitle'],
	[
		'windows',
		'Found := Map("Ok", true, "Title", "Ergoptia — Tools")',
		1,
		'every Title option is a host caption label'
	],
	['windows', 'g := Gui("+Resize", "Unbranded")', 1, 'raw Gui still needs a prefix'],
	[
		'windows',
		'; Gui_Create("", "Ergoptia — comment")\ng := Gui_Create("", "Tools; utilities")',
		0,
		'comments and semicolons inside strings'
	],
	['windows', 'Title := "Ergoptia — Tools"\ng := Gui_Create("", Title)', 1, 'local literal alias'],
	['macos', 'view:windowTitle("Unbranded")', 1, 'raw macOS window'],
	['macos', 'ui_builder.window_title("Ergoptia — Tools")', 1, 'macOS composer'],
	['macos', 'ui_builder.set_window_title(view, "Ergoptia — Tools")', 1, 'macOS retitle'],
	[
		'macos',
		'ui_builder.show_webview({ frame = frame(), title = i18n.get("editor.personal_info.window_title"), on_close = function() close() end })',
		1,
		'real translated personal-info window'
	],
	[
		'macos',
		'ui_builder.show_webview({title = i18n.get("common.error_title")})',
		0,
		'brandless translated options'
	],
	['macos', 'ui_builder.window_title(ui_builder.window_title("Tools"))', 1, 'nested composers'],
	['linux', 'manager.set_title(APP_NAME, "Ergoptia — Tools")', 1, 'Linux retitle'],
	[
		'linux',
		'M.window_title(i18n.get("editor.personal_info.window_title"))',
		1,
		'Linux localized composer'
	],
	['linux', 'window:set_title("Ergopti — Tools")', 0, 'native Gtk title already branded'],
	['linux', 'window:set_title("Tools")', 1, 'native Gtk title missing brand'],
	[
		'linux',
		'--[[ manager.set_title(APP, "Ergopti — comment") ]]\nmanager.set_title(APP, i18n.get("common.error_title"))',
		0,
		'Lua long comments'
	],
	[
		'windows',
		'DirSelect("*initial", 3, "Select configuration folder")',
		1,
		'folder native body text cannot establish caption ownership'
	],
	[
		'windows',
		'DirSelect("*initial", 3, "ErgoptiPlus \u2014 Select configuration folder")',
		1,
		'branding the explanatory body cannot establish native chrome'
	],
	[
		'windows',
		'Ui_DirSelect("*initial", 3, "ErgoptiPlus \u2014 explanatory body", "Configuration folder", 0)',
		0,
		'folder body remains independent from the shared native caption'
	],
	[
		'windows',
		'Ui_DirSelect("*initial", 3, "Select folder", "ErgoptiPlus \u2014 Configuration folder", 0)',
		1,
		'folder caption must be brandless before composition'
	],
	[
		'windows',
		'Ui_DirSelect("*initial", 3, "Select folder", t("editor.personal_info.window_title"), 0)',
		1,
		'translated folder captions cannot carry a stale brand'
	],
	[
		'windows',
		'Ui_DirSelect(RootDir, Options, Prompt, Title, OwnerHwnd) {\nreturn _Ui_FolderSelect(RootDir, Options, Prompt, WindowTitle(Title), OwnerHwnd)\n}',
		0,
		'folder wrapper owns exactly the fourth caption argument',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_DirSelect(RootDir, Options, Prompt, Title, OwnerHwnd) {\nreturn _Ui_FolderSelect(RootDir, Options, WindowTitle(Prompt), Title, OwnerHwnd)\n}',
		1,
		'composing the folder body cannot substitute for caption policy',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_DirSelect(RootDir, Options, Prompt, Title, OwnerHwnd) {\nreturn DirSelect(RootDir, Options, WindowTitle(Title))\n}',
		1,
		'the builtin folder dialog does not expose a chrome caption argument',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Other(Title) {\nreturn _Ui_FolderSelect("", 3, "Select folder", WindowTitle(Title), 0)\n}',
		1,
		'a differently owned native folder call cannot bypass the caption wrapper',
		repoPaths.expand('{ergoptia.windows}/core/ui/engine/native_dialogs.ahk')
	],
	[
		'windows',
		'Ui_DirSelect("*initial", 3, "Select folder", WindowTitle("Configuration folder"), 0)',
		1,
		'folder captions compose only once'
	]
];
try {
	put(repoPaths.expand('{tools.lint}/audit-gui-titles.cjs'), fs.readFileSync(audit));
	// The audit fills the catalogues' {@app} product names through the manifest
	// resolver, which finds its repository by the paths manifest above it.
	for (const resolver of [repoPaths.MANIFEST_REL, products.MANIFEST_REL])
		put(resolver, fs.readFileSync(path.join(repository, resolver)));
	for (const lib of ['repo-paths.cjs', 'product/products.cjs'])
		put(repoPaths.rel('tools.lib', lib), fs.readFileSync(repoPaths.abs('tools.lib', lib)));
	put(
		repoPaths.rel('lab.ui', 'apps.manifest.json'),
		JSON.stringify({ window_title: { prefix: 'Ergoptia', separator: ' — ', product_names: [] } })
	);
	for (const platform of ['windows', 'macos', 'linux']) put(sourcePath(platform), '');
	put(
		repoPaths.rel('i18n', 'data/locales/en.json'),
		JSON.stringify({
			'common.error_title': 'Error',
			'editor.personal_info.window_title': 'Personal information'
		})
	);
	put(
		repoPaths.rel('i18n', 'data/locales/fr.json'),
		JSON.stringify({
			'common.error_title': 'Erreur',
			// Branded through its placeholder: the audit judges the filled text.
			'editor.personal_info.window_title': '{@app} — Informations personnelles'
		})
	);
	for (const [platform, source, expected, label, override] of cases) {
		for (const relative of [
			'core/ui/engine/native_dialogs.ahk',
			'core/lifecycle/engine/bundle.ahk',
			'diagnostics/engine/reports/error_net.ahk'
		])
			fs.rmSync(path.join(root, repoPaths.expand('{ergoptia.windows}'), relative), { force: true });
		for (const other of ['windows', 'macos', 'linux'])
			put(sourcePath(other), other === platform && !override ? source : '');
		if (override) put(override, source);
		const result = spawnSync(
			process.execPath,
			[path.join(root, repoPaths.expand('{tools.lint}/audit-gui-titles.cjs'))],
			{ encoding: 'utf8' }
		);
		assert.equal(result.error, undefined, label);
		assert.equal(result.status, expected, `${label}\n${result.stdout}\n${result.stderr}`);
		if (expected)
			assert.match(
				result.stderr,
				new RegExp(
					(override || sourcePath(platform)).replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ':\\d+'
				),
				'failure identifies the actual source site'
			);
	}
	// Generate isolated artifacts from policies that change or remove branding.
	// Never rewrite the committed generated files to test customization.
	for (const policy of [
		{ prefix: 'Ergoptia', separator: ' — ' },
		{ prefix: '', separator: ' — ' },
		{ prefix: 'Other product', separator: ': ' },
		{ prefix: 'Quoted "product" `name`', separator: '' },
		{ prefix: 'Other ; product', separator: ' ; ' },
		{ prefix: 'Émoji 😀', separator: ' / ' },
		{ prefix: 'Literal \\(1 + 1)', separator: ' / ' }
	]) {
		put(titles.SOURCE, JSON.stringify({ window_title: policy, apps: {} }));
		titles.main(root);
		const lua = fs.readFileSync(path.join(root, titles.LUA_OUTPUT), 'utf8');
		const ahk = fs.readFileSync(path.join(root, titles.AHK_OUTPUT), 'utf8');
		const swift = fs.readFileSync(path.join(root, titles.SWIFT_OUTPUT), 'utf8');
		assert.ok(swift.includes('let prefix = ' + JSON.stringify(policy.prefix)));
		assert.ok(swift.includes('let separator = ' + JSON.stringify(policy.separator)));
		assert.match(swift, /guard !prefix.isEmpty else \{ return label \}/);
		assert.ok(lua.includes('local PREFIX = ' + JSON.stringify(policy.prefix)));
		assert.ok(ahk.startsWith('\uFEFF'), 'AHK generated titles retain their UTF-8 BOM');
		assert.equal(/[\r]/.test(lua + ahk + swift), false, 'all generated hosts retain LF');
		assert.match(
			lua,
			/if PREFIX == "" then return label end/,
			'an empty policy prefix leaves the translated label bare'
		);
		assert.match(
			ahk,
			policy.prefix === ''
				? /\n\t\treturn Label\n\treturn Label\n\}/
				: /\n\t\treturn Label\n\treturn Prefix \. Separator \. Label\n\}/,
			'Windows removes its separator when, and only when, the prefix is empty'
		);
		assert.ok(
			ahk.includes(
				'Prefix := "' +
					policy.prefix.replaceAll('`', '``').replaceAll('"', '`"').replaceAll(';', '`;') +
					'"'
			)
		);
		assert.ok(
			ahk.includes(
				'Separator := "' +
					policy.separator.replaceAll('`', '``').replaceAll('"', '`"').replaceAll(';', '`;') +
					'"'
			)
		);
	}
	for (const policy of [
		undefined,
		{},
		{ prefix: 1, separator: '' },
		{ prefix: '', separator: '\n' },
		{ prefix: '\u0001', separator: '' },
		{ prefix: '', separator: '\t' },
		{ prefix: '\uD800', separator: '' },
		{ prefix: '', separator: '\uDC00' },
		{ prefix: '\u2028', separator: '' },
		{ prefix: '', separator: '\u2029' }
	])
		assert.throws(
			() => titles.render(policy),
			/window_title|one line/,
			'invalid shared policies refuse generation'
		);
	console.log(`GUI title audit mutations: ${cases.length}/${cases.length} passed.`);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}

// The fixed picker context uses the old independent captions, never a new oracle.
{
	const corpus = JSON.parse(
		fs.readFileSync(
			repoPaths.abs(
				'ergoptia.macos',
				'tests/fixtures/layouts/keyboard_slot_selection_original_presentation.json'
			),
			'utf8'
		)
	);
	const projected = titles.projectPresentations(sharedManifest.apps);
	assert.deepEqual(projected.action_picker.keyboard_slot_selection, {
		title_key: corpus.original_title_key,
		label_key: corpus.original_label_key,
		platforms: ['hs']
	});
	assert.equal(Object.keys(corpus.locales).length, LOCALE_COUNT);
	for (const [code, original] of Object.entries(corpus.locales)) {
		const values = JSON.parse(fs.readFileSync(path.join(localeDirectory, code + '.json'), 'utf8'));
		assert.equal(values[corpus.original_title_key], original.original_page_title);
		assert.equal(values[corpus.original_label_key], original.original_page_label);
	}
	const unchanged = titles.render(sharedManifest.window_title, {});
	const contextual = titles.render(sharedManifest.window_title, {}, projected);
	assert.equal(
		contextual.ahk,
		unchanged.ahk,
		'the Windows brand composer keeps its original output'
	);
	assert.equal(
		contextual.swift,
		unchanged.swift,
		'the Swift brand composer keeps its original output'
	);
	for (const invalid of [
		{ title_key: 'foreign key', label_key: corpus.original_label_key, platforms: ['hs'] },
		{ title_key: corpus.original_title_key, label_key: '', platforms: ['hs'] },
		{
			title_key: corpus.original_title_key,
			label_key: corpus.original_label_key,
			platforms: ['hs', 'hs']
		},
		{
			title_key: corpus.original_title_key,
			label_key: corpus.original_label_key,
			platforms: ['foreign']
		},
		{ title_key: corpus.original_title_key, label_key: corpus.original_label_key, platforms: [] },
		{
			title_key: corpus.original_title_key,
			label_key: corpus.original_label_key,
			platforms: ['hs'],
			fallback: true
		}
	])
		assert.throws(
			() => titles.validatePresentations({ action_picker: { keyboard_slot_selection: invalid } }),
			TypeError
		);
	const sparse = [];
	sparse.length = 1;
	sparse.named = 'hs';
	assert.throws(
		() =>
			titles.validatePresentations({
				action_picker: {
					keyboard_slot_selection: {
						title_key: corpus.original_title_key,
						label_key: corpus.original_label_key,
						platforms: sparse
					}
				}
			}),
		TypeError,
		'a named array field cannot mask a missing platform'
	);
	console.log(
		'Declared keyboard slot picker: original 21 locale title/prompt values and explicit projection guards.'
	);
}

// Window-title contexts are explicit; existing title/label contexts stay strict.
{
	const original = JSON.parse(
		fs.readFileSync(
			repoPaths.abs('ergoptia.macos', 'tests/fixtures/hf_window_title_original_presentation.json'),
			'utf8'
		)
	);
	const projected = titles.projectPresentations(sharedManifest.apps);
	assert.deepEqual(projected.token_prompt.hf_login, {
		kind: 'window_title',
		title_key: 'mlx.hf_login_title',
		platforms: ['hs']
	});
	assert.equal(Object.keys(original.locales).length, LOCALE_COUNT);
	for (const [code, expected] of Object.entries(original.locales)) {
		const strings = JSON.parse(fs.readFileSync(path.join(localeDirectory, code + '.json'), 'utf8'));
		assert.equal(strings['mlx.hf_login_title'], expected.original_hf_native_label);
		assert.equal(strings['token_prompt.title'], expected.original_page_heading);
		assert.equal(strings['token_prompt.window_title'], expected.original_page_document_title);
		assert.equal(strings['token_prompt.label'], expected.original_input_label);
	}
	assert.notEqual(
		original.locales.es.original_hf_native_label,
		original.locales.es.original_page_document_title
	);
	for (const invalid of [
		{ title_key: 'mlx.hf_login_title', platforms: ['hs'] },
		{
			kind: 'window_title',
			title_key: 'mlx.hf_login_title',
			label_key: 'token_prompt.title',
			platforms: ['hs']
		},
		{ kind: 'unknown', title_key: 'mlx.hf_login_title', platforms: ['hs'] },
		{ kind: 'window_title', title_key: 'bad key', platforms: ['hs'] },
		{ kind: 'window_title', title_key: 'mlx.hf_login_title', platforms: [] },
		{ kind: 'window_title', title_key: 'mlx.hf_login_title', platforms: ['hs', 'hs'] },
		{ kind: 'window_title', title_key: 'mlx.hf_login_title', platforms: ['foreign'] },
		{ kind: 'window_title', title_key: 'mlx.hf_login_title', platforms: ['hs'], fallback: true }
	])
		assert.throws(
			() => titles.validatePresentations({ token_prompt: { hf_login: invalid } }),
			TypeError
		);
	const sparse = [];
	sparse.length = 1;
	sparse.named = 'hs';
	assert.throws(
		() =>
			titles.validatePresentations({
				token_prompt: {
					hf_login: {
						kind: 'window_title',
						title_key: 'mlx.hf_login_title',
						platforms: sparse
					}
				}
			}),
		TypeError
	);
	const bare = titles.render(sharedManifest.window_title, {});
	const declared = titles.render(sharedManifest.window_title, {}, projected);
	assert.equal(declared.ahk, bare.ahk, 'Windows composer bytes remain unchanged');
	assert.equal(declared.swift, bare.swift, 'Swift composer bytes remain unchanged');
	assert.match(
		declared.lua,
		/\["hf_login"\] = \{ kind = "window_title", title_key = "mlx.hf_login_title", platforms = \{"hs"\} \}/
	);
	assert.match(
		declared.lua,
		/return \{ kind = "window_title", title_key = rawget\(entry, "title_key"\), platforms = declared_platforms \}/
	);
	assert.match(
		declared.lua,
		/return \{ title_key = rawget\(entry, "title_key"\), label_key = rawget\(entry, "label_key"\), platforms = declared_platforms \}/
	);
	// Metadata additions preserve the actual geometry/title-key ports of all three hosts.
	const before = JSON.parse(
		fs.readFileSync(
			repoPaths.abs('ergoptia.macos', 'tests/fixtures/hf_window_title_original_app.json'),
			'utf8'
		)
	);
	const received = { ...sharedManifest.apps.token_prompt };
	delete received.presentations;
	assert.deepEqual(received, before);
	assert.equal(sharedManifest.apps.token_prompt.title_key, 'token_prompt.window_title');
	console.log(
		'Declared HF native title: original21 captions, strict discriminant and unchanged host metadata/composers.'
	);
}

// Contextual suffixes are display data; both original prefix inventories stay literal.
{
	const original = JSON.parse(
		fs.readFileSync(
			repoPaths.abs(
				'ergoptia.macos',
				'tests/fixtures/core/contextual_picker_original_prefixes.json'
			),
			'utf8'
		)
	);
	assert.deepEqual(original.suffix_cases, ['K1', 'é', '左 Ctrl']);
	assert.equal(Object.keys(original.locales).length, LOCALE_COUNT);
	const projected = titles.projectPresentations(sharedManifest.apps);
	const expected = {
		keyboard_slot_action: {
			kind: 'contextual_title',
			title_key: 'dialog.keyboard_shortcut.title_prefix',
			platforms: ['hs']
		},
		tap_hold_action: {
			kind: 'contextual_title',
			title_key: 'tap_hold.picker.title_prefix',
			platforms: ['linux', 'hs']
		},
		tap_hold_hold_action: {
			kind: 'contextual_title',
			title_key: 'tap_hold.picker.hold_title_prefix',
			platforms: ['linux', 'hs']
		},
		key_combination_chord_action: {
			kind: 'contextual_title',
			title_key: 'menu.shortcuts.key_combinations_chord_title_prefix',
			platforms: ['hs']
		},
		key_combination_tap_action: {
			kind: 'contextual_title',
			title_key: 'menu.shortcuts.key_combinations_hold_tap_title_prefix',
			platforms: ['hs']
		},
		key_combination_hold_action: {
			kind: 'contextual_title',
			title_key: 'menu.shortcuts.key_combinations_hold_hold_title_prefix',
			platforms: ['hs', 'linux']
		}
	};
	for (const [id, declaration] of Object.entries(expected)) {
		assert.deepEqual(projected.action_picker[id], declaration);
		const withdrawn = structuredClone(sharedManifest.apps);
		delete withdrawn.action_picker.presentations[id];
		assert.equal(
			titles.projectPresentations(withdrawn).action_picker[id],
			undefined,
			'a removed context cannot borrow its sibling declaration'
		);
		withdrawn.action_picker.presentations[id] = structuredClone(declaration);
		assert.deepEqual(
			titles.projectPresentations(withdrawn).action_picker[id],
			declaration,
			'exact source repair restores the original selected declaration'
		);
		for (const invalid of [
			{ ...declaration, kind: 'window_title_typo' },
			{ ...declaration, title_key: 'foreign key' },
			{ ...declaration, label_key: 'dialog.action_picker.label' },
			{ ...declaration, platforms: [] },
			{ ...declaration, platforms: [declaration.platforms[0], declaration.platforms[0]] },
			{ ...declaration, platforms: ['foreign'] },
			{ ...declaration, suffix: 'an invented policy grant' }
		])
			assert.throws(
				() => titles.validatePresentations({ action_picker: { [id]: invalid } }),
				TypeError
			);
		const sparse = [];
		sparse.length = 1;
		sparse.named = declaration.platforms[0];
		assert.throws(
			() =>
				titles.validatePresentations({
					action_picker: { [id]: { ...declaration, platforms: sparse } }
				}),
			TypeError
		);
		assert.deepEqual(
			titles.validatePresentations({ action_picker: { [id]: declaration } }).action_picker[id],
			declaration
		);
	}
	for (const [code, expected] of Object.entries(original.locales)) {
		const strings = JSON.parse(fs.readFileSync(path.join(localeDirectory, code + '.json'), 'utf8'));
		assert.equal(strings['dialog.keyboard_shortcut.title_prefix'], expected.mac_prefix);
		assert.equal(strings['tap_hold.picker.title_prefix'], expected.linux_prefix);
		assert.equal(strings['dialog.action_picker.label'], expected.picker_label);
		assert.equal(
			'Ergoptia — ' + strings['dialog.action_picker.label'],
			expected.linux_native_caption
		);
	}
	const before = titles.render(sharedManifest.window_title, {});
	const after = titles.render(sharedManifest.window_title, {}, projected);
	assert.equal(after.ahk, before.ahk);
	assert.equal(after.swift, before.swift);
	assert.match(
		after.lua,
		/kind = "contextual_title", title_key = "dialog.keyboard_shortcut.title_prefix", platforms = \{"hs"\}/
	);
	assert.match(
		after.lua,
		/kind = "contextual_title", title_key = "tap_hold.picker.title_prefix", platforms = \{"linux", "hs"\}/
	);
	assert.match(
		after.lua,
		/kind = "contextual_title", title_key = "tap_hold.picker.hold_title_prefix", platforms = \{"linux", "hs"\}/
	);
	assert.match(
		after.lua,
		/return \{ kind = "contextual_title", title_key = rawget\(entry, "title_key"\), platforms = declared_platforms \}/
	);
	console.log(
		'Declared contextual titles: original21 prefixes, typed suffix DATA and strict contexts; host composers unchanged.'
	);
}

// Native dialogs/notices have their own kind and retain their existing native branding.
{
	const original = JSON.parse(
		fs.readFileSync(
			repoPaths.abs('ergoptia.shared', 'tests/corpus/native_presentations/original_captions.json'),
			'utf8'
		)
	);
	const declared = sharedManifest.native_presentations;
	assert.deepEqual(declared, {
		profile_shortcut_dialog: {
			kind: 'dialog',
			title_key: 'menu.profiles.shortcut_title',
			platforms: ['hs']
		}
	});
	assert.equal(titles.validateNativePresentations(declared), declared);
	assert.equal(Object.keys(original.locales).length, LOCALE_COUNT);
	for (const [code, expected] of Object.entries(original.locales)) {
		const strings = JSON.parse(fs.readFileSync(path.join(localeDirectory, code + '.json'), 'utf8'));
		for (const [id, port] of Object.entries(original.ports)) {
			assert.equal(strings[port.title_key], expected.captions[id].original_bare_caption);
			assert.equal(declared[id].title_key, port.title_key);
			assert.equal(declared[id].kind, port.kind);
			assert.deepEqual(declared[id].platforms, [port.platform]);
		}
		assert.equal(
			expected.captions.profile_shortcut_dialog.original_native_caption,
			expected.captions.profile_shortcut_dialog.original_bare_caption
		);
	}
	for (const invalid of [
		{ title_key: 'menu.profiles.shortcut_title', platforms: ['hs'] },
		{ kind: 'window_title', title_key: 'menu.profiles.shortcut_title', platforms: ['hs'] },
		{ kind: 'command', title_key: 'menu.profiles.shortcut_title', platforms: ['hs'] },
		{
			kind: 'dialog',
			title_key: 'menu.profiles.shortcut_title',
			label_key: 'foreign.label',
			platforms: ['hs']
		},
		{ kind: 'dialog', title_key: 'bad key', platforms: ['hs'] },
		{ kind: 'dialog', title_key: 'menu.profiles.shortcut_title', platforms: [] },
		{ kind: 'dialog', title_key: 'menu.profiles.shortcut_title', platforms: ['hs', 'hs'] },
		{ kind: 'dialog', title_key: 'menu.profiles.shortcut_title', platforms: ['foreign'] },
		{ kind: 'dialog', title_key: 'menu.profiles.shortcut_title', platforms: ['hs'], fallback: true }
	])
		assert.throws(
			() => titles.validateNativePresentations({ profile_shortcut_dialog: invalid }),
			TypeError
		);
	const sparse = [];
	sparse.length = 1;
	sparse.named = 'hs';
	assert.throws(
		() =>
			titles.validateNativePresentations({
				profile_shortcut_dialog: {
					kind: 'dialog',
					title_key: 'menu.profiles.shortcut_title',
					platforms: sparse
				}
			}),
		TypeError
	);
	const appContexts = titles.projectPresentations(sharedManifest.apps);
	const withoutNative = titles.render(sharedManifest.window_title, {}, appContexts);
	const withNative = titles.render(sharedManifest.window_title, {}, appContexts, declared);
	assert.equal(withNative.ahk, withoutNative.ahk, 'no Windows native consumer or composer change');
	assert.equal(
		withNative.swift,
		withoutNative.swift,
		'no launcher native consumer or composer change'
	);
	assert.match(withNative.lua, /function M.native_presentation\(presentation_id, kind, platform\)/);
	assert.match(withNative.lua, /rawget\(entry, "kind"\) ~= kind/);
	assert.match(
		withNative.lua,
		/\["profile_shortcut_dialog"\] = \{ kind = "dialog", title_key = "menu.profiles.shortcut_title", platforms = \{"hs"\} \}/
	);
	console.log(
		'Native declarations: original21 bare captions, separate dialog/notice kinds and unchanged Windows/launcher composers.'
	);
}
