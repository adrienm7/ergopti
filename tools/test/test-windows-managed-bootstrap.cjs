// tools/test/test-windows-managed-bootstrap.cjs

// ==============================================================================
// MODULE: Windows Managed Bootstrap Production Composition
// DESCRIPTION:
// Guards source wiring only; these controls confer no Windows native credit.
// ==============================================================================
'use strict';

const { abs: repoAbs } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { testPath } = require('../lib/drivers/driver-tests.cjs');
const root = repoAbs('ergoptia.windows');
const checker = fs.readFileSync(path.join(root, 'ai/engine/ollama/deps_checker.ahk'), 'utf8');
assert.match(
	checker,
	/Installer := HasMethod\(InstallerFn, "Call"\) \? InstallerFn : LLM_Deps_RunManagedInstaller/,
	'Explicit production bootstrap must dispatch managed acquisition instead of winget/browser.'
);
const flow = fs.readFileSync(path.join(root, 'ai/engine/ollama/managed_bootstrap.ahk'), 'utf8');
for (const dependency of [
	'OllamaInstallFilesPort',
	'OllamaRuntimeOwner',
	'OllamaRuntime_HostArchitecture',
	'AppFoldersManagedOllamaRoot'
]) {
	assert.ok(flow.includes(dependency), `Production composition must consume ${dependency}.`);
}
for (const consent of ['"install"', '"start"', '"model"']) {
	assert.ok(
		flow.includes(`this._Consent(${consent}`),
		`Independent consent required for ${consent}.`
	);
}
assert.doesNotMatch(
	flow,
	/winget|https:\/\/ollama.com\/download|NATIVE_PRODUCTION_QUALIFIED\s*[:=]\s*(?:true|True)/
);
assert.match(flow, /"cleanup_partial"/);
assert.match(flow, /"retire_runtime"/);
assert.match(flow, /LLM_OllamaListModels_Async/);
assert.match(flow, /this\.Runtime\.ObserveReady\(\)/);
assert.match(flow, /CryptoSha256Bytes\(FSReadBytesStrict\(Path\)\)/);
const fileSystem = fs.readFileSync(path.join(root, 'core/fs/adapters/file_system.ahk'), 'utf8');
// The strict reader first refuses an inadmissible (NUL-bearing) path by throwing,
// then reads the raw bytes; neither step may fall back to a silent result.
function assertStrictRawRead(source) {
	assert.match(
		source,
		/FSReadBytesStrict\(Path\) \{\s+_FSRequirePath\(Path, "[^"]+"\)\s+return FileRead\(Path, "RAW"\)\s+\}/
	);
}
assertStrictRawRead(fileSystem);
const silentRead = fileSystem.replace('return FileRead(Path, "RAW")', 'return FSRead(Path)');
assert.notEqual(silentRead, fileSystem, 'The refusal control must change the real raw reader.');
assert.throws(() => assertStrictRawRead(silentRead), { code: 'ERR_ASSERTION' });
const utf8Match = fileSystem.match(/\nFSUtf8Bytes\(Content\) \{[\s\S]*?\n\}\n/);
assert.ok(utf8Match, 'Inspect the real adapter encoder, not an absent helper.');
const utf8Source = utf8Match[0];
const admission = fs.readFileSync(path.join(root, 'ai/ui/menu/enable_admission.ahk'), 'utf8');
// The production resolver preserves the injected writer's refusal contract.
// The config renderer already returns the complete canonical UTF-8/BOM image;
// copy exactly that image, excluding only StrPut's terminating NUL.
function assertEnableWriterSource(source, encoder = utf8Source) {
	assert.match(source, /TOML_BuildConfigUpdatedContent\(Path, Updates\)/);
	assert.match(
		source,
		/Writer := _LLM_Menu_EnablePort\(Request\["port"\], "writer", TOML_ConfigBatchWrite\)/
	);
	assert.match(source, /Written := Writer\.Call\(Path, Updates\)/);
	assert.match(source, /Content := Built\["content"\][\s\S]*?Bytes := FSUtf8Bytes\(Content\)/);
	assert.match(encoder, /Size := StrPut\(Content, "UTF-8"\) - 1/);
	assert.match(encoder, /Bytes := Buffer\(Size, 0\)/);
	assert.match(
		encoder,
		/Encoded := Buffer\(Size \+ 1, 0\)\s+StrPut\(Content, Encoded, "UTF-8"\)\s+DllCall\("RtlMoveMemory", "Ptr", Bytes\.Ptr, "Ptr", Encoded\.Ptr, "UPtr", Size\)/
	);
	assert.match(
		source,
		/PrepareEnableHandoff\(Request\["source"\], Map\("path", Path, "bytes", Bytes\)\)/
	);
	assert.doesNotMatch(source, /StrPut\(Chr\(0xFEFF\) \. (?:Built\["content"\]|Content)/);
	assert.doesNotMatch(encoder, /StrPut\(Chr\(0xFEFF\) \. (?:Built\["content"\]|Content)/);
	assert.doesNotMatch(source, /NumPut\("UChar", 0xEF|Bytes\.Ptr \+ 3|Buffer\(Size \+ 3/);
	assert.doesNotMatch(encoder, /NumPut\("UChar", 0xEF|Bytes\.Ptr \+ 3|Buffer\(Size \+ 3/);
}
assertEnableWriterSource(admission);
const originalEncoding = 'StrPut(Content, Encoded, "UTF-8")';
const doubledEncoding = 'StrPut(Chr(0xFEFF) . Content, Encoded, "UTF-8")';
const doubledBom = utf8Source.replace(originalEncoding, doubledEncoding);
assert.notEqual(doubledBom, utf8Source, 'The counterfactual must change the actual encoding call.');
assert.throws(
	() => assertEnableWriterSource(admission, doubledBom),
	{ code: 'ERR_ASSERTION' },
	'A prepended second BOM cannot satisfy the complete source/image contract.'
);
assertEnableWriterSource(admission, doubledBom.replace(doubledEncoding, originalEncoding));
assert.match(admission, /PrepareEnableHandoff/);
assert.match(admission, /FinishEnableHandoff/);
for (const file of [
	'ai/engine/api_ollama/ollama_http.ahk',
	'ai/engine/api_ollama/ollama_streaming.ahk',
	'ai/engine/api_ollama/ollama_warmup.ahk',
	'ai/ui/menu/enable_admission.ahk',
	'ai/ui/menu/aux_ownership.ahk'
]) {
	const source = fs.readFileSync(path.join(root, file), 'utf8');
	assert.match(
		source,
		/LLM_Ollama(?:RequestOrigin|CaptureOriginCustody)\(\)/,
		`${file} consumes the admitted native origin.`
	);
	assert.doesNotMatch(source, /LLM_OLLAMA_BASE_URL\s*\.\s*"\/api\//);
}
const launcher = fs.readFileSync(
	path.join(root, 'ai/engine/ollama/ollama-runtime-launch.ps1'),
	'utf8'
);
const worker = fs.readFileSync(path.join(root, 'ai/engine/ollama/ollama-model-pull.ps1'), 'utf8');
assert.match(
	launcher,
	/child_created_filetime\s*=\s*\[Ergopti\.Ollama\.RuntimeObservation\]::CreationTime\(\$server\.Handle\)/
);
// The identity comes from a held handle: the retained child, or under the sign-in
// relay the daemon that exact relay started, never a PID reopened elsewhere.
assert.match(launcher, /\$server = \$child\b/);
assert.match(
	launcher,
	/\$relayServer = Get-OllamaRelayServer \$child \$request\.port \$serverImage/
);
assert.match(launcher, /\$parent -ne \$Relay\.Id/);
assert.match(
	worker,
	/Assert-OllamaModelProcess \$server \$receipt\.child_created_filetime \$request\.port/
);
assert.match(worker, /CreationTime\(\$Process\.Handle\)/);
// READY menu requests own their native dispatch failure; completed bootstrap
// callbacks remain available to the initial-bootstrap path. Capture before a
// reentrant native boundary can retire the request. These are source controls.
function assertNativePullFailureScope(source) {
	const native = source.slice(source.indexOf('\n\t_NativePull('), source.indexOf('\n\t_Pulled('));
	assert.ok(
		native.startsWith('\n\t_NativePull('),
		'Inspect the actual production native pull method.'
	);
	assert.match(
		native,
		/MenuOperation := HasMethod\(OnDone, "Call"\) && this\.MenuPull is Map \? this\.MenuPull : 0/
	);
	assert.ok(native.indexOf('MenuOperation :=') < native.indexOf('Owner := Map('));
	assert.match(
		native,
		/Factory := HasMethod\(SpawnFn, "Call"\) \? SpawnFn : ProxyOverride_SpawnWorker/
	);
	assert.match(native, /Task := Factory\.Call\(A_WinDir/);
	assert.match(native, /Owner\["task"\] := Task/);
	assert.match(native, /if Accepted\s+return true/);
	assert.match(
		native,
		/if MenuOperation is Map \{\s+try return this\._MenuPullFail\(MenuOperation\)\s+finally this\.Cancel\(\)\s+\}\s+return this\._Fail\("model_dispatch"\)/
	);
}
assertNativePullFailureScope(flow);
const scopedFailure =
	'if MenuOperation is Map {\n\t\t\ttry return this._MenuPullFail(MenuOperation)\n\t\t\tfinally this.Cancel()\n\t\t}\n\t\treturn this._Fail("model_dispatch")';
const bootstrapFailure = 'return this._Fail("model_dispatch")';
const withdrawnFailureScope = flow.replace(scopedFailure, bootstrapFailure);
assert.notEqual(withdrawnFailureScope, flow, 'Withdraw the actual production failure scope.');
assert.throws(() => assertNativePullFailureScope(withdrawnFailureScope), {
	code: 'ERR_ASSERTION'
});
assertNativePullFailureScope(withdrawnFailureScope.replace(bootstrapFailure, scopedFailure));
const nativeCleanup = 'finally this.Cancel()';
const withdrawnCleanup = flow.replace(
	scopedFailure,
	scopedFailure.replace(nativeCleanup, 'finally Sleep(0)')
);
assert.notEqual(withdrawnCleanup, flow, 'Withdraw the actual native-construction cleanup retry.');
assert.throws(() => assertNativePullFailureScope(withdrawnCleanup), { code: 'ERR_ASSERTION' });
assertNativePullFailureScope(withdrawnCleanup.replace('finally Sleep(0)', nativeCleanup));
// The managed bootstrap tests are split by concern; read them as one corpus.
const nativeCases = [
	'test_ollama_managed_bootstrap.ahk',
	'test_ollama_managed_origin.ahk',
	'test_ollama_managed_model_offer.ahk'
]
	.map((file) => fs.readFileSync(testPath('windows/tests/unit/ai/servers', file), 'utf8'))
	.join('\n');
for (const name of [
	'READY native factory throw preserves bootstrap observer',
	'READY native start false preserves bootstrap observer',
	'READY native start throw preserves bootstrap observer',
	'READY native start false retains string retirement debt',
	'READY native start throw retains refused retirement debt',
	'initial native factory throw still notifies failure',
	'initial native start false still notifies failure',
	'initial native start throw still notifies failure',
	'READY reentrant cancellation retains native failure custody'
]) {
	assert.ok(
		nativeCases.includes(`Test("managed bootstrap: ${name} (groups247-native-dispatch)"`),
		name
	);
}
process.stdout.write(
	'Windows managed bootstrap production composition: PASS (portable source checks only).\n'
);

// Missing-model consent must remain bound to the exact admitted origin and
// installer owner. These causal controls are source evidence, not AHK execution.
const modelOffer = fs.readFileSync(
	path.join(root, 'ai/engine/ollama/local_model_offer.ahk'),
	'utf8'
);
function assertModelOfferAffinity(source, managedSource) {
	assert.doesNotMatch(source, /Failure\["base_url"\] != LLM_OLLAMA_BASE_URL/);
	assert.match(source, /return Value is Integer && Value == true/);
	assert.match(
		source,
		/Receipt := Map\("origin", Failure\["base_url"\], "model", Failure\["model"\]/
	);
	assert.match(source, /"generation", LLM_AuxGeneration\(\), "flow", _LLM_ManagedBootstrap/);
	assert.match(source, /Receipt\["flow"\] == _LLM_ManagedBootstrap/);
	assert.match(source, /Receipt\["port"\] == _LLM_LocalModelOfferPort/);
	assert.match(source, /Receipt\["notified"\] == _LLM_LocalModelNotified/);
	assert.match(source, /if !LLM_OllamaOriginMatches\(Receipt\["origin"\]\)/);
	for (const fn of ['confirm', 'notify', 'install']) {
		assert.ok(source.includes(`!= Receipt["${fn}"]`), `Fence captured ${fn} registration.`);
	}
	assert.match(source, /Receipt := _LLM_LocalModelOfferCapture\(Failure, CurrentFn\)/);
	assert.match(
		source,
		/NoticeKey := Receipt\["origin"\] \. "`n" \. LLM_LocalModelNormalize\(Model\)/
	);
	assert.match(
		source,
		/if _LLM_LocalModelTrue\(Accepted\) && _LLM_LocalModelOfferCurrent\(Receipt\)\s+Receipt\["notified"\]\[NoticeKey\] := true/
	);
	assert.match(source, /if !Accepted \|\| !_LLM_LocalModelOfferCurrent\(Receipt\)\s+return true/);
	assert.match(
		source,
		/return Flow\.PullModel\(Receipt\["model"\], _LLM_LocalModelOfferPublished\.Bind\(Receipt\),\s+_LLM_LocalModelOfferCurrent\.Bind\(Receipt\)\)/
	);
	assert.match(
		source,
		/TimerArmOneShotMs\(_LLM_LocalModelOfferPublished\.Bind\(Receipt, Callback\), Delay\)/
	);
	assert.match(
		source,
		/_LLM_LocalModelOfferPublished\(Receipt, Callback := 0, \*\) \{\s+if !_LLM_LocalModelOfferCurrent\(Receipt\)\s+return false/
	);
	// A repair (OLL-10) pulls a model the user already consented to; it is the
	// only pull that skips the download consent.
	assert.match(managedSource, /PullModel\(Model, OnDone := 0, CurrentFn := 0, Repair := false\)/);
	assert.match(managedSource, /if !Repair && !this\._Consent\("model", Tag\) \{/);
	assert.match(managedSource, /"source_current", CurrentFn/);
	assert.match(managedSource, /SourceCurrent := Operation\.Get\("source_current", 0\)/);
	assert.match(
		managedSource,
		/if HasMethod\(SourceCurrent, "Call"\) && !this\._True\(SourceCurrent\.Call\(\)\) \{\s+this\._MenuPullRetire\(Operation\)\s+return false/
	);
	assert.match(
		managedSource,
		/; A source callback may pump a modal or replace the exact operation\.\s+if this\.MenuPull != Operation \|\| Operation\["failed"\]/
	);
	const pull = managedSource.slice(
		managedSource.indexOf('\tPullModel('),
		managedSource.indexOf('\t_MenuPullRetire(')
	);
	assert.match(pull, /this\.MenuPull := Operation\s+if !this\._MenuPullCurrent\(Operation\)/);
	assert.match(
		pull,
		/if !Repair && !this\._Consent\("model", Tag\)[\s\S]+if !this\._MenuPullCurrent\(Operation\)[\s\S]+return this\._MenuPullDispatch\(Operation\)/
	);
	const dispatch = managedSource.slice(
		managedSource.indexOf('	_MenuPullDispatch('),
		managedSource.indexOf('	_PollMenuPullPercent(')
	);
	assert.match(dispatch, /Done := ObjBindMethod\(this, "_MenuPulled", Operation\)/);
	const completed = managedSource.slice(managedSource.indexOf('\t_MenuPullModels('));
	assert.match(
		completed,
		/if !this\._MenuPullCurrent\(Operation\)[\s\S]+OnDone := Operation\["callback"\]/
	);
}
assertModelOfferAffinity(modelOffer, flow);
const offerControls = [
	['typed ACK', 'return Value is Integer && Value == true', 'return Value == true'],
	[
		'actual origin',
		'LLM_OllamaOriginMatches(Receipt["origin"])',
		'Receipt["origin"] == LLM_OLLAMA_BASE_URL'
	],
	['exact flow', 'Receipt["flow"] == _LLM_ManagedBootstrap', 'true'],
	['exact installer registration', '!= Receipt["install"]', '!= Receipt["confirm"]'],
	[
		'post-notice scope',
		'_LLM_LocalModelTrue(Accepted) && _LLM_LocalModelOfferCurrent(Receipt)',
		'_LLM_LocalModelTrue(Accepted)'
	],
	['post-modal scope', 'if !Accepted || !_LLM_LocalModelOfferCurrent(Receipt)', 'if !Accepted'],
	[
		'captured managed dispatch',
		'return Flow.PullModel(Receipt["model"]',
		'return _LLM_ManagedBootstrap.PullModel(Receipt["model"]'
	],
	[
		'platform timer owner',
		'TimerArmOneShotMs(_LLM_LocalModelOfferPublished.Bind(Receipt, Callback), Delay)',
		'SetTimer(_LLM_LocalModelOfferPublished.Bind(Receipt, Callback), Delay)'
	],
	[
		'delayed origin scope',
		'TimerArmOneShotMs(_LLM_LocalModelOfferPublished.Bind(Receipt, Callback), Delay)',
		'TimerArmOneShotMs(Callback, Delay)'
	]
];
for (const [name, before, after] of offerControls) {
	const mutant = modelOffer.replace(before, after);
	assert.notEqual(mutant, modelOffer, `Withdraw actual ${name} production guard.`);
	assert.throws(() => assertModelOfferAffinity(mutant, flow), { code: 'ERR_ASSERTION' }, name);
	assertModelOfferAffinity(modelOffer, flow);
}
const flowControls = [
	['second consent', '"source_current", CurrentFn', '"source_current", 0'],
	['typed scoped ACK', '!this._True(SourceCurrent.Call())', '!SourceCurrent.Call()'],
	[
		'operation after callback',
		'; A source callback may pump a modal or replace the exact operation.\n\t\tif this.MenuPull != Operation || Operation["failed"]',
		'; A source callback may pump a modal or replace the exact operation.\n\t\tif false'
	]
];
for (const [name, before, after] of flowControls) {
	const mutant = flow.replace(before, after);
	assert.notEqual(mutant, flow, `Withdraw actual ${name} production guard.`);
	assert.throws(
		() => assertModelOfferAffinity(modelOffer, mutant),
		{ code: 'ERR_ASSERTION' },
		name
	);
	assertModelOfferAffinity(modelOffer, flow);
}
assert.equal((nativeCases.match(/Test\("managed model offer:/g) || []).length, 35);
for (const name of [
	'_G4B_OfferModal',
	'_G4B_OfferSecondConsent',
	'_G4B_OfferNotification',
	'_G4B_OfferCompletion',
	'_G4B_OfferExternal'
]) {
	assert.ok(nativeCases.includes(name), `Retain authored production callback ${name}.`);
}
process.stdout.write(
	'Windows model-offer affinity: PASS (11 causal source inverses; 35 authored AHK cases UNRUN).\n'
);

/** Extracts a real top-level AHK function; every source assertion requires its body. */
function originBody(source, name) {
	const match = source.match(new RegExp(`^${name}\\([^\\n]*\\) \\{\\n([\\s\\S]*?)\\n\\}`, 'm'));
	assert.ok(match && match[1], `Missing real ${name} function body.`);
	return match[1];
}

/** Checks capture/delivery wiring only; no AHK or native service executes here. */
function assertOriginCustody(native, httpSource, streamSource) {
	const capture = originBody(native, 'LLM_OllamaCaptureOriginCustody');
	const read = capture.indexOf('Observed := ReadFn.Call()');
	assert.ok(read > 0);
	for (const retained of [
		'Flow := _LLM_ManagedBootstrap',
		'Record :=',
		'RecordTarget :=',
		'Task :=',
		'Generation :=',
		'Tickets := Map()'
	]) {
		assert.ok(capture.indexOf(retained) >= 0 && capture.indexOf(retained) < read, retained);
	}
	assert.match(capture, /return Currency/);
	assert.match(capture, /if !Bound\(\) \|\| !\(Observed is String\) \|\| \!\(Observed == Origin\)/);
	for (const retained of [
		'_LLM_ManagedBootstrap != Flow',
		'Runtime.Record != Record',
		'Flow.Target != Target',
		'Record.Get("target", 0) != RecordTarget',
		'Record.Get("task", 0) != Task',
		'Runtime.Generation != Generation',
		'!(RecordTarget.Get(Name, "") == Value)',
		'AuxGeneration != LLM_AuxGeneration()'
	]) {
		assert.ok(capture.includes(retained), retained);
	}
	assert.match(capture, /ActiveOwned is Integer && ActiveOwned == false/);
	assert.doesNotMatch(capture, /\.(?:Begin|Start|Stop|Cancel)\(/);
	const probe = originBody(native, 'LLM_OllamaProbeOriginCurrent');
	assert.match(probe, /LLM_ManagedBootstrapOriginIsCurrent\(Owner, Origin\)/);
	assert.match(probe, /LLM_OllamaOriginCustodyCurrent\(Owner\["origin_custody"\], Origin\)/);
	assert.match(probe, /!LLM_OllamaManagedOriginRequired\(\)/);
	const owner = originBody(httpSource, '_LLM_OllamaAuxOwner');
	assert.match(owner, /Custody := LLM_OllamaCaptureOriginCustody\(\)/);
	assert.match(owner, /"origin_custody", Custody/);
	assert.match(owner, /"endpoint", Custody.Call\("origin"\)/);
	const ping = originBody(httpSource, 'LLM_OllamaIsRunning_Async');
	assert.match(ping, /on_result := LLM_OllamaInvokeOriginCurrent.Bind/);
	assert.match(ping, /Origin := Owner.Get\("endpoint", ""\)/);
	const tags = originBody(httpSource, 'LLM_OllamaListModels_Async');
	assert.match(tags, /on_result := LLM_OllamaInvokeOriginCurrent.Bind/);
	const result = originBody(httpSource, '_LLM_OllamaInvokeAuxResult');
	assert.match(result, /LLM_OllamaOriginCustodyCurrent/);
	const job = originBody(streamSource, 'LLM_OllamaGenerate_Async');
	assert.match(job, /job\["origin_custody"\] := LLM_OllamaCaptureOriginCustody\(\)/);
	assert.match(job, /job\["on_success"\] := LLM_OllamaInvokeOriginCurrent.Bind/);
	assert.match(job, /job\["on_fail"\] := LLM_OllamaInvokeOriginCurrent.Bind/);
	const spawn = originBody(streamSource, '_LLM_Ollama_DoSpawn');
	assert.match(spawn, /_Q\(entry\["base_url"\] \. "\/api\/chat"\)/);
	const stream = originBody(streamSource, 'LLM_OllamaGenerate_Streaming');
	const streamCapture = stream.indexOf('try Custody := LLM_OllamaCaptureOriginCustody()');
	const streamBuild = stream.indexOf('payload := LLM_BuildOllamaPayload');
	assert.ok(streamCapture >= 0 && streamBuild >= 0 && streamCapture < streamBuild);
	const deletion = originBody(httpSource, 'LLM_OllamaDeleteModel_Async');
	assert.match(deletion, /LLM_OllamaOriginCustodyCurrent/);
	assert.match(deletion, /_Q\(Owner.Get\("endpoint", ""\) \. "\/api\/delete"\)/);
	for (const callback of ['on_partial', 'on_success', 'on_fail']) {
		assert.ok(
			stream.includes(`${callback} := LLM_OllamaInvokeOriginCurrent.Bind(Custody, Origin,`)
		);
	}
	assert.match(
		originBody(streamSource, '_LLM_Ollama_PresenceStillCurrent'),
		/LLM_OllamaOriginCustodyCurrent/
	);
	assert.match(
		originBody(streamSource, '_LLM_Ollama_StreamOriginCurrent'),
		/LLM_OllamaOriginCustodyCurrent/
	);
	assert.match(
		originBody(streamSource, '_LLM_Ollama_StreamFinalFlush'),
		/if !_LLM_Ollama_StreamOriginCurrent\(handle\)/
	);
}

const originHttp = fs.readFileSync(path.join(root, 'ai/engine/api_ollama/ollama_http.ahk'), 'utf8');
const originStream = fs.readFileSync(
	path.join(root, 'ai/engine/api_ollama/ollama_streaming.ahk'),
	'utf8'
);
assertOriginCustody(flow, originHttp, originStream);
const originInverses = [
	['flow', 'Runtime.Record != Record', 'false'],
	['flow', '_LLM_ManagedBootstrap != Flow', 'false'],
	['flow', 'Record.Get("task", 0) != Task', 'false'],
	['flow', 'Runtime.Generation != Generation', 'false'],
	['flow', '!(RecordTarget.Get(Name, "") == Value)', 'false'],
	[
		'flow',
		'if !Bound() || !(Observed is String) || !(Observed == Origin)',
		'if !(Observed is String) || !(Observed == Origin)'
	],
	['flow', 'return Currency', 'return ReadFn'],
	['http', '"origin_custody", Custody', '"origin_custody", 0'],
	[
		'http',
		'on_result := LLM_OllamaInvokeOriginCurrent.Bind',
		'on_result := _LLM_InvokeCallback.Bind'
	],
	[
		'stream',
		'job["on_success"] := LLM_OllamaInvokeOriginCurrent.Bind',
		'job["on_success"] := _LLM_InvokeCallback.Bind'
	],
	[
		'stream',
		'on_partial := LLM_OllamaInvokeOriginCurrent.Bind(Custody, Origin,',
		'on_partial := _LLM_InvokeCallback.Bind(Custody, Origin,'
	],
	['stream', '_Q(entry["base_url"] . "/api/chat")', '_Q(LLM_OllamaRequestOrigin() . "/api/chat")'],
	[
		'http',
		'_Q(Owner.Get("endpoint", "") . "/api/delete")',
		'_Q(LLM_OllamaRequestOrigin() . "/api/delete")'
	]
];
for (const [surface, retained, replacement] of originInverses) {
	const sources = { flow, http: originHttp, stream: originStream };
	const mutated = sources[surface].replace(retained, replacement);
	assert.notEqual(mutated, sources[surface], `Actual ${surface} source seam must change.`);
	sources[surface] = mutated;
	assert.throws(() => assertOriginCustody(sources.flow, sources.http, sources.stream), {
		code: 'ERR_ASSERTION'
	});
}
process.stdout.write(
	`Windows original-origin custody: PASS (${originInverses.length} source inverses; authored AHK UNRUN).\n`
);

/** Exact operation custody is distinct from the service's unchanged origin tuple. */
function assertFinalAuxCurrency(httpSource) {
	const terminal = originBody(httpSource, '_LLM_OllamaInvokeAuxResult');
	const currency = terminal.indexOf('LLM_OllamaOriginCustodyCurrent');
	const final = terminal.lastIndexOf('if !LLM_AuxIsCurrent(Owner)');
	const invoke = terminal.indexOf('_LLM_InvokeCallback');
	assert.ok(
		currency >= 0 && final > currency && invoke > final,
		'Original operation must remain current after the opaque native origin reader.'
	);
	const callback = originBody(httpSource, '_LLM_OllamaInvokeCurrentAuxCallback');
	assert.match(callback, /if !LLM_AuxIsCurrent\(Owner\)/);
	assert.match(callback, /_LLM_InvokeCallback\(Callback, "on_result", Value\)/);
	for (const name of [
		'LLM_OllamaIsRunning_Async',
		'LLM_OllamaListModels_Async',
		'LLM_OllamaDeleteModel_Async'
	]) {
		const body = originBody(httpSource, name);
		assert.match(
			body,
			/LLM_OllamaInvokeOriginCurrent\.Bind[\s\S]*?_LLM_OllamaInvokeCurrentAuxCallback\.Bind\(Owner, on_result\)/,
			'Inner native currency validation must deliver through the exact captured operation.'
		);
	}
}
assertFinalAuxCurrency(originHttp);
const finalAuxInverses = [
	['	if !LLM_AuxIsCurrent(Owner)\n		return false\n	try _LLM_InvokeCallback', '	try _LLM_InvokeCallback'],
	[
		'_LLM_OllamaInvokeCurrentAuxCallback(Owner, Callback, Value) {\n	if !LLM_AuxIsCurrent(Owner)',
		'_LLM_OllamaInvokeCurrentAuxCallback(Owner, Callback, Value) {\n	if false'
	],
	['_LLM_OllamaInvokeCurrentAuxCallback.Bind(Owner, on_result)', 'on_result']
];
for (const [original, replacement] of finalAuxInverses) {
	const changed = originHttp.replace(original, replacement);
	assert.notEqual(
		changed,
		originHttp,
		'Final Aux inverse must withdraw its actual production seam.'
	);
	assert.throws(() => assertFinalAuxCurrency(changed));
}
// Independently withdraw the two remaining producer binders, not only the first match.
const auxBinder = '_LLM_OllamaInvokeCurrentAuxCallback.Bind(Owner, on_result)';
const auxBindings = originHttp.split(auxBinder);
assert.equal(auxBindings.length, 4, 'Exactly ping, tags and delete retain the delivery owner.');
for (const withdrawn of [1, 2]) {
	const changed = auxBindings
		.map((part, index) => part + (index < 3 ? (index === withdrawn ? 'on_result' : auxBinder) : ''))
		.join('');
	assert.notEqual(changed, originHttp);
	assert.throws(() => assertFinalAuxCurrency(changed));
}
// The native bootstrap fixture must hand Open-OllamaManagedRoot the same nested
// root as the registered file component: the helper refuses a direct
// LocalApplicationData child, so a flat fixture root could never pass.
const bootstrapFixture = fs.readFileSync(
	path.join(root, 'tests/unit/ai/servers/test_ollama_managed_bootstrap.ps1'),
	'utf8'
);
assert.match(
	bootstrapFixture,
	/^\$evidencePath = \[IO\.Path\]::Combine\(\[Environment\]::GetFolderPath\('LocalApplicationData'\), 'ergopti-bootstrap-test-' \+ \$ticket\)\r?$/m
);
assert.match(
	bootstrapFixture,
	/^\$rootPath = \[IO\.Path\]::Combine\(\$evidencePath, 'ollama'\)\r?$/m
);
assert.match(bootstrapFixture, /^\t\$root = Open-OllamaManagedRoot \$rootPath\r?$/m);
process.stdout.write(
	'Windows exact auxiliary result: PASS (5 causal source inverses; authored AHK UNRUN).\n'
);
