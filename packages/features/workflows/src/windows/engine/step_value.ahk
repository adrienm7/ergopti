; shortcuts/engine/workflows/step_value.ahk

; ==============================================================================
; MODULE: Workflow Step Values (Windows)
; DESCRIPTION:
; The AutoHotkey port of _shared/shortcuts/engine/workflows/step_value.lua: gives
; the action of a run_action step the value the step carries. A parameterised
; action reads its value by the binding that runs it, so the step runs under a
; reserved binding whose value exists only while the action is dispatched.
; effects.ahk checks the value and runs the action (WorkflowStepRunAction).
;
; FEATURES & RATIONALE:
; 1. One path for a step and a binding: the same handler runs, with its own
;    checks, refusals, notices and consent.
; 2. Every handler reads its value synchronously, so nothing is stored in the
;    configuration and a value never outlives its step.
; 3. One binding id per step: the command owner refuses a second command of a
;    binding whose first still runs, and two steps are two commands.
; 4. A value is never logged: it may be a text or a command line of the user.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * The action being dispatched for a step (Current: Binding, Action, Value; 0
 * between steps) and how many steps ran.
 */
class WorkflowStepValue {
	; The scope of a step's binding id (GestureBindingId).
	static Scope := "workflow_step"
	static Current := 0
	static Count := 0
}

; @returns {Boolean} Whether a binding id is a workflow step's.
WorkflowStepIsBinding(BindingId) {
	return (BindingId is String) && InStr(BindingId, GestureBindingId(WorkflowStepValue.Scope, ""), true) == 1
}

/**
 * The value a step gives to the action being dispatched.
 * @param {String} BindingId A workflow step's binding.
 * @param {String} Action
 * @returns {String} The value, "" outside the step's own dispatch.
 */
WorkflowStepValueOf(BindingId, Action) {
	Current := WorkflowStepValue.Current
	return IsObject(Current) && Current.Binding == BindingId && Current.Action == Action ? Current.Value : ""
}

/**
 * Calls Fn with a new step binding whose value is Value while it runs.
 * @param {String} Action
 * @param {String} Value
 * @param {Func} Fn (BindingId).
 * @returns {Any} What Fn answers.
 */
WorkflowStepWithValue(Action, Value, Fn) {
	WorkflowStepValue.Count += 1
	Binding := GestureBindingId(WorkflowStepValue.Scope, WorkflowStepValue.Count)
	Outer := WorkflowStepValue.Current
	WorkflowStepValue.Current := { Binding: Binding, Action: Action, Value: Value }
	try return Fn.Call(Binding)
	finally WorkflowStepValue.Current := Outer
}
