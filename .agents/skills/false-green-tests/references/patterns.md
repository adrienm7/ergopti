# False-green patterns

The catalogue behind skill `false-green-tests`. `find-false-greens.cjs`
reports patterns 1, 2, 3, 5, 7, 8 and 9 (plus `corpus-skip`, an early return
when a corpus could not load, and `unfloored-scan`, a scan loop that never
asserts it matched); patterns 4 and 6 need human judgement.

### 1. The tautology — `AssertTrue(true)`

The shape is always the same: a real invariant stated in the
message string, and nothing whatsoever verifying it.

```ahk
_DE_PauseNoExpansion() {
    ; All _DE_* and underlying HSE paths must be gated by A_IsSuspended
    AssertTrue(true, "domain expander must respect full pause silence")
}
```

Why it survives review: the message reads like coverage. A diff showing
`+ AssertTrue(true, "must respect full pause silence")` looks like a pause guard
landed. Grep for `pause` in the suite and you get a hit. The invariant is
unverified in every one of these.

A tautology inside a genuine skip branch (`; corpus vector is macOS-only`) is
defensible — it keeps the plan count stable. A tautology that IS the whole test
body is not. The tool cannot tell them apart, which is why the baseline exists.

### 2. The absence assertion on a body that may be empty

`_DriverFuncBody(Name)` returns `""` on a name it cannot find. `InStr("", x)` is
`0`, so **every "must NOT contain" assertion passes vacuously** once the function
is renamed, moved out of the scanned tree, or mistyped. AHK v2 raises no
load-time error for an unknown name, so nothing reports it anywhere.

The convention is established, and the ratchet now holds every site to it:

```ahk
Body := _DriverFuncBody("RebuildHotstringsLive")
Assert(Body != "", "RebuildHotstringsLive must exist in ui/menu/menu_rebuild.ahk")
Assert(InStr(Body, "Critical(") = 0, "…")
```

A **presence** assertion on the same variable (`InStr(Body, "x") > 0`) also
proves non-emptiness and is equally acceptable. What is not acceptable is a
function body whose only assertions are absences.

### 3. The test that never registers

`Test(Name, Callback)` pushes onto `TEST_REGISTRY`. `RunTests()` then **snapshots**
that registry into `ActiveTests` and prints the `1..N` plan from the snapshot,
before executing anything. A `Test()` call that happens _during_ a run therefore
lands in `TEST_REGISTRY` but never in `ActiveTests`: it never executes, and the
plan count never mentions it. No error, no warning, plan matches, suite green.

The historical instance: in
`packages/features/hotstrings/tests/windows/unit/engine/engine/test_domain_expander.ahk`, two test
functions and their registrations were spliced into the middle of `_DE_Add`'s
body:

```ahk
_DE_Add(Trigger, Repl, Group := "default", IsWord := false) {   ; line 30
_DE_PauseNoExpansion() { … }                                    ; line 33
Test("Domain expander: pause must silence every expansion path", …)  ; line 37
    Flags := IsWord ? "" : "?"                                  ; line 44 — body resumes
```

AHK v2 accepts this (nested functions are legal closures), so nothing complains.

**Registering from inside a helper is a legitimate idiom** when the file calls
that helper at top level — that is how the corpus files emit one test per JSON
vector. The distinction is whether anything reaches the enclosing function.

### 4. The stub that answers for the code under test — human judgement only

No tool finds this. It is the shape that has cost this repo the most.

`prediction_engine.perform_check` called `StreamingHandler.ngram_predict`, a
function production never implemented. Calling a nil field threw, the `hs.timer`
callback swallowed the throw, and every keystroke-driven request died silently —
**while the unit test stayed green, because the test's own stub defined
`ngram_predict`**. The stub answered a call production could not.

The same shape twice more: the `hs` stub returned a single stateless iterator for
`hs.fs.dir`, so the buggy "drop the state object" pattern worked in CI and
crashed on every real Hammerspoon boot; and the `shell_runner` stub returned
`nil` where `hs.task:start()` returns a task object, cementing the very defect
its test claimed to lock down.

**The rule:** a stub must mirror the real module's exported surface and its
return arity — nothing more, nothing less. When you stub a singleton
(`StreamingHandler`, `PromptBuilder`, `AppFilter`, `ApiCommon`), diff its keys
against the real module before trusting the test.

Two guards already exist; do not weaken them.
`packages/services/ai/tests/macos/unit/engine/prediction/test_engine.lua` asserts StreamingHandler
exposes **no** `ngram_predict` and that `perform_check` reaches
`fetch_llm_prediction`. `tests/meta/lua_safety/test_fs_dir_iterator_contract.lua`
pins the stub to the faithful `(iterator, state)` shape.

### 5. `assert_true(ok)` proves only that the call returned

When `ok` comes from `pcall`, the
assertion passes for every wrong-but-non-throwing result: a nil prediction, an
empty expansion, a guard that silently no-ops, a function that returns before
doing any work.

This is precisely how the Ollama streaming bug shipped. `on_done` called
`os.remove(tmp_path)` above the `local tmp_path` declaration, so it threw on its
first statement on every completion; `ShellRunner`/`hs.task` invoke callbacks
inside a `pcall`, which swallowed it; predictions silently never appeared while
the suite stayed green.

Asserting on the pcall's **returned value** is fine — the status is then just a
precondition. The failure shape is the status being the only thing ever checked:

```lua
local ok = pcall(adapter.send, nil)
helpers.assert_true(ok, "send(nil) must not throw")   -- proves nothing about send
```

A "must not throw" contract is a real contract, but it is the weakest possible
one. If the function is supposed to log and return, assert the log line. If it is
supposed to no-op, assert zero side effects — count the calls.

### 6. The source-grep that pins the spelling, not the invariant

Also human judgement only. A meta-test asserting what the code _says_ has two
failure modes, and the second is the dangerous one.

It breaks on any legitimate refactor — annoying but loud. Worse: **if the bug is
in the string, the test certifies the bug.** A meta-test once asserted that
`pcall(hs.fs.dir, …)` was present and the bare generic-for absent. That is
exactly the broken form that drops the directory state object. The guard was
actively enforcing the defect.

Scope is the other half. `test_live_rebuild_no_critical_io.ahk` asserts
`InStr(Body, "Critical(") = 0` on **`RebuildHotstringsLive`'s body only**. Any
caller that wraps the call in `Critical("On")` from outside restores the 1-2 s
keyboard freeze the fix removed, and the test stays green.

When you write a source-scan test, ask three questions:

- Would a rename that preserves behaviour break this? Then it pins spelling.
- Would the bug still be possible via another route? Then scope the scan to the
  whole tree (`_DriverSourceNoComments()`), not one function body.
- Does the string I am asserting encode the fix, or the mechanism of the fix?
  Assert the **absence of the harmful operation** — zero shell execs, zero modal
  calls, zero POSTs after the gate — never the presence of the scheduling call.
  `doAfter(0)` is not a thread hop.

And remember source-introspection's structural blind spot: it reads text, never
parses it. A load-time crash like `IsSet(obj.prop)` is invisible to the entire
`_DriverFuncBody` / `_DriverSourceConcat` family.

### 7. The error message as the only throw witness

`try F() catch as E X := E.Message` followed by `AssertEqual("", X)` or
`X != ""` judges "did F throw?" by the message. `Error("")` has an empty one,
so the no-throw assertion passes on a throw and the must-throw assertion
cannot tell it from success. Set a Boolean in the catch and assert it; keep
the message only to describe the failure or for a presence check.

`find-false-greens.cjs` reports this as `message-witness` (baseline 0). A catch
that sets a literal `true`, or stores the message with other text, is not
reported.

### 8. The bare `try` — an empty catch around the assertions

AutoHotkey v2 runs a `try` with neither `catch` nor `finally` as if it had an
empty catch. A test body wrapped in one to guarantee its cleanup therefore
discards every exception it raises, including the one a failed assertion
throws, and stays green whatever the driver does. Nine tests of
`test_apply_config_toml.ahk` passed that way while two of their expectations
were wrong.

```ahk
try {
    AssertEqual(1, ApplyConfigToml(Features, Path))   ; can never fail
}
_FM_EndIsolated(OldFeatures)
```

Put the cleanup in `finally` (`} finally {`, or `finally Cleanup()` after a
single statement), or drop the `try` when nothing needs restoring.
`find-false-greens.cjs` reports it as `bare-try` (baseline 0): the braced
form and `try Statement` on the same or next line, with an assertion being any
call whose name contains `Assert` or `Expect` or a suite helper whose body
asserts.

### 9. The pcall that drops its status — the Lua counterpart

`pcall(function() helpers.assert_eq(…) end)` used as a statement, or a
`local ok = pcall(…)` whose `ok` nothing reads before it is reassigned, swallows
the error a failed assertion raises. Read the status (`assert_true(ok, err)`)
or call the function directly. `find-false-greens.cjs` reports it as
`pcall-swallow` (baseline 0). Its two first sites were Linux teardown calls,
which now read the status: a failed permission restore counts as a failure,
and a refused expected-failure marker writes its cause to stderr.
