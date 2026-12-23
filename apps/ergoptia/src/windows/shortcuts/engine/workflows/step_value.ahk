; shortcuts/engine/workflows/step_value.ahk

; ==============================================================================
; MODULE: Workflow Step Values (Windows)
; DESCRIPTION:
; The AutoHotkey port of _shared/shortcuts/engine/workflows/step_value.lua: runs
; the action of a run_action step and gives it the value the step carries. A
; parameterised action reads its value by the binding that runs it, so the step
; runs under a reserved binding whose value exists only while the action is
; dispatched.
;
; FEATURES & RATIONALE:
; 1. One path for a step and a binding: the same handler runs, with its own
;    checks, refusals, notices and consent.
; 2. The value is checked with the action's own rule before anything runs.
; 3. Every handler reads its value synchronously, so nothing is stored in the
;    configuration and a value never outlives its step.
; 4. One binding id per step: the command owner refuses a second command of a
;    binding whose first still runs, and two steps are two commands.
; 5. A value is never logged: it may be a text or a command line of the user.
; ==============================================================================

#Requires AutoHotkey v2.0

; What every step's binding id starts with.
global WORKFLOW_STEP_BINDING_PREFIX := "workflow_step__"

/**
 * The action being dispatched for a step (Current: Binding, Action, Value; 0
 * between steps) and how many steps ran.
 */
class WorkflowStepValue {
	static Current := 0
	static Count := 0
}

; @returns {Boolean} Whether a binding id is a workflow step's.
WorkflowStepIsBinding(BindingId) {
	global WORKFLOW_STEP_BINDING_PREFIX
	return (BindingId is String)
		&& SubStr(BindingId, 1, StrLen(WORKFLOW_STEP_BINDING_PREFIX)) == WORKFLOW_STEP_BINDING_PREFIX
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
	global WORKFLOW_STEP_BINDING_PREFIX
	WorkflowStepValue.Count += 1
	Binding := WORKFLOW_STEP_BINDING_PREFIX . WorkflowStepValue.Count
	Outer := WorkflowStepValue.Current
	WorkflowStepValue.Current := { Binding: Binding, Action: Action, Value: Value }
	try return Fn.Call(Binding)
	finally WorkflowStepValue.Current := Outer
}

/**
 * Runs the action of one step.
 * @param {String} Action
 * @param {String} Parameter The step's value, "" when it has none.
 * @param {Func} Invoke (Action, BindingId), the gesture executor by default (tests).
 * @returns {Boolean} False when the step was refused or the action failed.
 */
WorkflowStepRunAction(Action, Parameter, Invoke := GestureInvokeAction) {
	global GESTURE_ACTIONS, WORKFLOW_LOG
	if !GESTURE_ACTIONS.Has(Action) {
		LoggerWarn(WORKFLOW_LOG, "A workflow step names '{1}', which this system cannot run.", Action)
		return false
	}
	TakesValue := GestureActionParameterSpec(Action) != ""
	if TakesValue && (Parameter == "" || !GestureValidateActionParameter(Action, Parameter)) {
		LoggerWarn(WORKFLOW_LOG, "A workflow step runs '{1}' without a valid value.", Action)
		return false
	}
	if !TakesValue && Parameter != "" {
		LoggerWarn(WORKFLOW_LOG, "A workflow step gives a value to '{1}', which takes none here.", Action)
		return false
	}
	Ran := WorkflowStepWithValue(Action, Parameter, (Binding) => Invoke.Call(Action, Binding))
	; An action with a value answers false when it refuses it. One without may
	; answer the state it switched to, where false is no failure.
	return !(TakesValue && (Ran is Integer) && Ran == 0)
}
