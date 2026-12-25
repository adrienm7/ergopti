; tests/unit/core/ui/webview/steps/test_browser_warmup_stories.ahk

; ==============================================================================
; MODULE: Browser Warm-up Stories
; DESCRIPTION:
; The background start of the shared browser, over promises settled by hand
; (browser_warmup_body.ahk): each step that raises, and the exit happening during
; each one. A line is the answer of each step and what the owner still holds,
; then the calls; « / » ends a step.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class WarmupStoryPiece {
	static Begun := " stage host start environment-wait spent(WebView.warmup_begin,1) I<Shared browser warmup dispatched without awaiting.> /"
	static Made := " stage controller(77) controller-wait spent(WebView.warmup_environment_ready,1) /"
	static Warm := " spent(WebView.warmup_controller_ready,1) I<Shared browser warm in 10.000 ms; cpu=3.000 ms.> times<Shared browser warm-up main-thread time: begin=1.5 ms, environment_ready=1.5 ms, controller_ready=1.5 ms.> /"
	static Retired := " I<Shared browser warmup retired.>"
	static Nothing := " started 1 stopped 1 host 0 waits 000 controller 0 spent"
}

; A step that raises, in a warm-up that ends as it should or early.
_WarmupStory_Faults() {
	P := WarmupStoryPiece
	return ["warm", "begin=1 environment=1 controller=1 stop=1" . P.Nothing . " 1.5,1.5,1.5 |" . P.Begun . P.Made . " stage visible(0)" . P.Warm . " close destroy" . P.Retired . " /",
		"warm without host1 raising", "begin=raised no host1 environment=0 controller=0 stop=0" . P.Nothing . " 0.0,0.0,0.0 |" . P.Retired . " / / close / /",
		"warm without start1 raising", "begin=raised no start1 environment=0 controller=0 stop=0" . P.Nothing . " 0.0,0.0,0.0 | destroy" . P.Retired . " / / close / /",
		"warm without environment-wait1 raising", "begin=raised no environment-wait1 environment=0 controller=0 stop=0" . P.Nothing . " 0.0,0.0,0.0 | destroy" . P.Retired . " / / close / /",
		"warm without stage2 raising", "begin=1 environment=0 controller=0 stop=0" . P.Nothing . " 1.5,0.0,0.0 | destroy" . P.Retired . " E<Shared browser warmup dispatch failed: no stage2.> / close / /",
		"warm without controller1 raising", "begin=1 environment=0 controller=0 stop=0" . P.Nothing . " 1.5,0.0,0.0 | destroy" . P.Retired . " E<Shared browser warmup dispatch failed: no controller1.> / close / /",
		"warm without controller-wait1 raising", "begin=1 environment=0 controller=0 stop=0" . P.Nothing . " 1.5,0.0,0.0 |" . P.Retired . " E<Shared browser warmup dispatch failed: no controller-wait1.> / close destroy / /",
		"warm without stage3 raising", "begin=1 environment=1 controller=raised no stage3 stop=1" . P.Nothing . " 1.5,1.5,0.0 | / close destroy" . P.Retired . " /",
		"warm without visible1 raising", "begin=1 environment=1 controller=0 stop=0" . P.Nothing . " 1.5,1.5,0.0 | close destroy" . P.Retired . " E<Shared browser warmup visibility failed: no visible1.> / /",
		"warm without close1 raising", "begin=1 environment=1 controller=1 stop=raised no close1 started 1 stopped 1 host 1 waits 000 controller 1 spent 1.5,1.5,1.5 | /",
		"warm without destroy1 raising", "begin=1 environment=1 controller=1 stop=raised no destroy1 started 1 stopped 1 host 1 waits 000 controller 0 spent 1.5,1.5,1.5 | /",
		"retired early", "begin=1 environment=1 retire=1 controller=0" . P.Nothing . " 1.5,1.5,0.0 |" . P.Begun . P.Made . P.Retired . " destroy / close /",
		"retired early without destroy1 raising", "begin=1 environment=1 retire=raised no destroy1 controller=0 started 1 stopped 1 host 1 waits 000 controller 0 spent 1.5,1.5,0.0 | / close /",
		"retired early without close1 raising", "begin=1 environment=1 retire=1 controller=raised no close1" . P.Nothing . " 1.5,1.5,0.0 | /"]
}

; The end of the driver during a step, and steps in another order.
_WarmupStory_Ends() {
	P := WarmupStoryPiece
	return ["stopped during host1", "begin=0 environment=0 controller=0" . P.Nothing . " 0.0,0.0,0.0 | stage host" . P.Retired . " destroy / / close /",
		"stopped during start1", "begin=1 environment=0 controller=0" . P.Nothing . " 1.5,0.0,0.0 | stage host start destroy" . P.Retired . " environment-wait spent(WebView.warmup_begin,1) I<Shared browser warmup dispatched without awaiting.> / / close /",
		"stopped during stage1", "begin=0 environment=0 controller=0" . P.Nothing . " 0.0,0.0,0.0 | stage" . P.Retired . " / / close /",
		"stopped during stage2", "begin=1 environment=0 controller=0" . P.Nothing . " 1.5,0.0,0.0 |" . P.Begun . " stage" . P.Retired . " destroy / close /",
		"stopped during controller1", "begin=1 environment=1 controller=0" . P.Nothing . " 1.5,1.5,0.0 |" . P.Begun . " stage controller(77)" . P.Retired . " controller-wait spent(WebView.warmup_environment_ready,1) / close destroy /",
		"stopped during controller-wait1", "begin=1 environment=1 controller=0" . P.Nothing . " 1.5,1.5,0.0 |" . P.Begun . " stage controller(77) controller-wait" . P.Retired . " spent(WebView.warmup_environment_ready,1) / close destroy /",
		"stopped during stage3", "begin=1 environment=1 controller=0" . P.Nothing . " 1.5,1.5,0.0 |" . P.Begun . P.Made . " stage close destroy" . P.Retired . " /",
		"stopped during visible1", "begin=1 environment=1 controller=1" . P.Nothing . " 1.5,1.5,1.5 |" . P.Begun . P.Made . " stage visible(0) close destroy" . P.Retired . P.Warm,
		"stopped during environment-wait1", "begin=1 environment=0 controller=0" . P.Nothing . " 1.5,0.0,0.0 | stage host start environment-wait destroy" . P.Retired . " spent(WebView.warmup_begin,1) I<Shared browser warmup dispatched without awaiting.> / / close /",
		"begin begin", "begin=1 begin=0 started 1 stopped 0 host 1 waits 100 controller 0 spent 1.5,0.0,0.0 |" . P.Begun . " /",
		"stop begin", "stop=1 begin=raised Stopped browser warmup cannot restart started 0 stopped 1 host 0 waits 000 controller 0 spent 0.0,0.0,0.0 |" . P.Retired . " / /",
		"begin stop environment", "begin=1 stop=1 environment=0" . P.Nothing . " 1.5,0.0,0.0 |" . P.Begun . " destroy" . P.Retired . " / /",
		"begin environment stop controller", "begin=1 environment=1 stop=1 controller=0" . P.Nothing . " 1.5,1.5,0.0 |" . P.Begun . P.Made . P.Retired . " / close destroy /",
		"begin environment stop refused", "begin=1 environment=1 stop=1 refused=0" . P.Nothing . " 1.5,1.5,0.0 |" . P.Begun . P.Made . P.Retired . " / E<Shared browser warmup controller failed: refused.> destroy /",
		"begin lost", "begin=1 lost=0" . P.Nothing . " 1.5,0.0,0.0 |" . P.Begun . " E<Shared browser warmup environment failed: gone.> destroy" . P.Retired . " /",
		"begin environment refused", "begin=1 environment=1 refused=0" . P.Nothing . " 1.5,1.5,0.0 |" . P.Begun . P.Made . " E<Shared browser warmup controller failed: refused.> destroy" . P.Retired . " /",
		"begin stranger", "begin=1 stranger=0000 started 1 stopped 0 host 1 waits 100 controller 0 spent 1.5,0.0,0.0 |" . P.Begun . " /",
		"begin environment controller late", "begin=1 environment=1 controller=1 late=0 started 1 stopped 0 host 1 waits 000 controller 1 spent 1.5,1.5,1.5 |" . P.Begun . P.Made . " stage visible(0)" . P.Warm . " close /",
		"stop stop", "stop=1 stop=0 started 0 stopped 1 host 0 waits 000 controller 0 spent 0.0,0.0,0.0 |" . P.Retired . " / /",
		"begin environment controller retire retire", "begin=1 environment=1 controller=1 retire=1 retire=0" . P.Nothing . " 1.5,1.5,1.5 |" . P.Begun . P.Made . " stage visible(0)" . P.Warm . " close destroy" . P.Retired . " / /",
		"a late controller that does not close", "begin=1 environment=1 stop=1 controller=raised busy stop=0" . P.Nothing . " 1.5,1.5,0.0 |" . P.Begun . P.Made . P.Retired . " / close / close destroy /",
		"factory 1 missing", "raised TypeError Browser warmup factories must be callable |",
		"factory 2 missing", "raised TypeError Browser warmup factories must be callable |",
		"factory 3 missing", "raised TypeError Browser warmup factories must be callable |"]
}

; The environment every page shares, and the warm-up of one session.
_WarmupStory_Shared() {
	P := WarmupStoryPiece
	return ["shared", "its promise creating 1 promise 1 background 1 | folder(PROFILE) create(0,PROFILE,,LOADER) environment-wait",
		"shared without folder1 raising", "raised no folder1 creating 0 promise 0 background 0 |",
		"shared without create1 raising", "raised no create1 creating 0 promise 0 background 0 |",
		"shared without environment-wait1 raising", "raised no environment-wait1 creating 0 promise 0 background 0 |",
		"shared already", "already env creating 0 promise 0 background 0 |",
		"shared under way", "its promise creating 1 promise 1 background 0 |",
		"shared again too soon", "raised Shared environment dispatch is reentrant creating 1 promise 0 background 0 |",
		"shared settled", "settled | folder(PROFILE) create(0,PROFILE,,LOADER) environment-wait shared(1,env) shared(0,why)",
		"no page can open", "0 | reason I<Shared browser warmup skipped: no runtime.>",
		"session", "11 | reason stage folder(PROFILE) create(0,PROFILE,,VENDOR\64bit\WebView2Loader.dll) environment-wait environment-wait spent(WebView.warmup_begin,1) I<Shared browser warmup dispatched without awaiting.> stage controller(77) controller-wait spent(WebView.warmup_environment_ready,1)",
		"session ended", "1 1 |" . P.Retired . " destroy",
		"session after its end", "0 | reason E<Shared browser warmup could not start: Stopped browser warmup cannot restart.>"]
}

_WarmupStory_All() {
	Expected := _WarmupStory_Faults()
	Expected.Push(_WarmupStory_Ends()*)
	Expected.Push(_WarmupStory_Shared()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\browser_warmup_body.ahk"))
}
Test("browser warm-up: whatever fails or ends during it, its window and its browser are given back (browser-warmup-stories)", _WarmupStory_All)
