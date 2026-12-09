--- hotstrings/engine/expander/selftest_gate.lua

--- ==============================================================================
--- MODULE: Keymap Selftest Gate
--- DESCRIPTION:
--- Decides, for each field-run selftest key reaching a keymap tap, whether the
--- keymap decodes it as typing or consumes it. The keys come only from
--- SyntheticInput.emit_selftest_key_stroke, which the field run's scratch
--- typing calls; every other tap keeps them as the driver's own output.
---
--- FEATURES & RATIONALE:
--- 1. Three conditions, read for every key: a field run is running
---    (diagnostics/engine/field_run/field_run.lua, in a developer runtime or in the installed app the
---    collector opened with its clone), the field run published its scratch
---    window (diagnostics/engine/field_run/selftest.lua), and that window is the focused
---    one. Requiring a developer runtime swallowed every key of the installed
---    app's field run (field report 2026-11-05).
--- 2. Fail closed: any other answer, a duplicate Quartz delivery or a read that
---    raised consumes the key, so it never reaches an application.
--- 3. One diagnostic per run: the first refusal of a publication is logged,
---    deferred off the eventtap; the following ones are not.
--- 4. Cheap on the tap: the frontmost check is read from NSWorkspace, and the
---    focused window is asked only of this process (core/ui/adapters/own_window.lua).
--- ==============================================================================

local M = {}

local Logger           = require("core.logger.engine.logger")
local SyntheticInput   = require("platform.input.synthetic_input")
local FieldRunSelftest = require("diagnostics.engine.field_run.selftest")
local LOG = "keymap.selftest_gate"

-- Test seam: the two system reads; nil in production, which reads them below.
M._ports = nil

-- The publication generation whose first refusal was already logged.
local _logged_generation = nil

-- The first refusal of each publication, which the typing step reports:
-- only logged, an empty scratch field read as a typing failure with no
-- cause (field report 2026-12-09, hotstring_roundtrip).
local _refused_generation, _refused_reason = nil, nil

--- The system reads, resolved at call time so the keymap loads none of them.
--- @return table ports { field_run_running(), focused_own_window_id() }
local function ports()
	if M._ports then return M._ports end
	return {
		-- Read from package.loaded: the keymap must not load the field run, and
		-- a runtime that never started one has none to admit keys for.
		field_run_running = function()
			local field_run = package.loaded["diagnostics.engine.field_run.field_run"]
			return type(field_run) == "table" and field_run.holds_reload() == true
		end,
		focused_own_window_id = function() return require("core.ui.adapters.own_window").focused_window_id() end,
	}
end

--- Logs the first refusal of the current publication, off the eventtap.
--- @param reason string Closed refusal token.
local function report_refusal(reason)
	local generation = FieldRunSelftest.generation()
	if _refused_generation ~= generation then _refused_generation, _refused_reason = generation, reason end
	if _logged_generation == generation then return end
	_logged_generation = generation
	local called, scheduled = pcall(SyntheticInput.defer_after_callback, "keymap selftest refusal", function()
		Logger.warn(LOG, "A field-run selftest key was consumed (%s); no application received it.", reason)
	end)
	if (not called or scheduled ~= true) and _logged_generation == generation then
		_logged_generation = nil
	end
end

--- Decides one selftest key. The caller consumes the key unless this admits it.
--- @param provenance table Owned metadata whose selftest field is true.
--- @return boolean admitted True when the key may be decoded as typing.
--- @return string|nil reason Closed refusal token when it is not:
---         duplicate, no_field_run, no_active_step, other_window or gate_error.
function M.admits(provenance)
	local ok, admitted, reason = pcall(function()
		if provenance.duplicate == true then return false, "duplicate" end
		local reads = ports()
		if reads.field_run_running() ~= true then return false, "no_field_run" end
		local window_id = FieldRunSelftest.window_id()
		if window_id == nil then return false, "no_active_step" end
		if reads.focused_own_window_id() ~= window_id then return false, "other_window" end
		return true, nil
	end)
	if not ok then admitted, reason = false, "gate_error" end
	if admitted ~= true then
		report_refusal(reason)
		return false, reason
	end
	return true, nil
end

--- The first refusal of one publication, nil when every key of it was admitted.
--- @param generation integer The publication's generation.
--- @return string|nil reason
function M.refusal(generation)
	if generation ~= nil and generation == _refused_generation then return _refused_reason end
	return nil
end

return M
