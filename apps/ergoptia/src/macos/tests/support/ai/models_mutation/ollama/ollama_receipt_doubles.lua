--- tests/support/ai/models_mutation/ollama/ollama_receipt_doubles.lua

--- ==============================================================================
--- MODULE: Ollama Manager Receipt Doubles
--- DESCRIPTION:
--- Stands in for the network admission and the managed download receipts of
--- the Ollama models manager, and records what it asks of the real registry.
---
--- FEATURES & RATIONALE:
--- 1. Scripted receipts: preparation, retirement and cleanup answer from the
---    world's modes.
--- 2. Real registry: requirement ownership is the production module, wrapped
---    only to record adoptions, settlements and verdicts.
--- ==============================================================================

local M = {}

local Record = require("tests.support.ai.models_mutation.ollama.ollama_record")

local render, render_all, answer = Record.render, Record.render_all, Record.answer

--- Installs the network admission.
--- @param w table World.
local function install_admission(w)
	local loaded = package.loaded
	loaded["ai.engine.api.opaque_network_admission"] = {
		new = function()
			return {
				push = function(text) w.note("admission.push(%s)", render(text)) end,
				finish = function(code)
					w.note("admission.finish(%s)", render(code))
					return w.network_receipt
				end,
			}
		end,
		report = function(receipt, capabilities)
			w.note("admission.report(%s, %s)", render(receipt), render(capabilities))
			return answer(w.modes.report, w.network_report)
		end,
		pac_fallback_stage = function(text)
			w.pac_scan = text
			return text:match("PAC%-FALLBACK:(%w+)")
		end,
	}
end

--- Builds one private preparation handle.
--- @param w table World.
--- @param kind string
--- @return table handle
local function handle_double(w, kind)
	local handle = { world_name = kind, executable = "/native/" .. kind, arguments = { "-IB", kind } }
	function handle.rollback()
		w.note("%s.rollback()", kind)
		return answer(w.modes[kind .. ".rollback"], true)
	end
	function handle.bind_input(task)
		w.note("%s.bind_input(%s)", kind, render(task))
		return answer(w.modes[kind .. ".bind_input"], true, task)
	end
	function handle.mark_start_attempted()
		w.note("%s.mark_start_attempted()", kind)
		return answer(w.modes[kind .. ".mark"], true)
	end
	return handle
end

--- Adds the explicit cleanup of a pending download to the receipts.
--- @param w table World.
--- @param receipts table
local function add_cleanup(w, receipts)
	function receipts.prepare_cleanup(task)
		w.note("receipt.prepare_cleanup(%s)", render(task))
		w.cleanup_handle = handle_double(w, "cleanup")
		local handle = answer(w.modes["receipt.cleanup_handle"], w.cleanup_handle)
		return handle, answer(w.modes["receipt.cleanup_ready"], true)
	end
	function receipts.finish_cleanup(task, child, code)
		w.note("receipt.finish_cleanup(%s)", render_all(task, child, code))
		local retired = answer(w.modes["receipt.finish_retired"], true)
		return retired, answer(w.modes["receipt.finish_closed"], true)
	end
end

--- Installs the managed download receipts.
--- @param w table World.
local function install_managed_pull(w)
	local receipts = {
		handles = function(path)
			w.note("receipt.handles(%s)", tostring(path))
			return answer(w.modes["receipt.handles"], true)
		end,
		prepare_owned = function(model, port, python)
			w.note("receipt.prepare_owned(%s)", render_all(model, port, python))
			w.managed_handle = handle_double(w, "managed")
			local handle = answer(w.modes["receipt.prepare_handle"], w.managed_handle)
			return handle, answer(w.modes["receipt.prepare_ready"], true)
		end,
		mark_start_attempted = function(task)
			w.note("receipt.mark_start_attempted(%s)", render(task))
			return answer(w.modes["receipt.mark"], true)
		end,
		retire = function(task, status)
			w.note("receipt.retire(%s)", render_all(task, status))
			local retired = answer(w.modes["receipt.retire"], true, task, status)
			return retired, retired ~= true and w.retire_reason or nil
		end,
		rollback = function(task, status)
			w.note("receipt.rollback(%s)", render_all(task, status))
			return answer(w.modes["receipt.rollback"], true)
		end,
	}
	add_cleanup(w, receipts)
	package.loaded["ai.adapters.managed_ollama_pull"] = receipts
end

--- Records the adoptions, settlements and verdict of one operation.
--- @param w table World.
--- @param operation table Real registry operation.
local function record_operation(w, operation)
	local lifecycle, finish = operation.lifecycle, operation.finish
	local adopt, settle = lifecycle.adopt, lifecycle.settle
	lifecycle.adopt = function(child, pause_join, label)
		w.note("adopt '%s'", tostring(label))
		w.children[tostring(label)] = child
		w.pauses[tostring(label)] = pause_join
		local mode = w.modes["adopt." .. tostring(label)]
		if mode ~= nil then return answer(mode, nil, child, adopt, pause_join) end
		return adopt(child, pause_join, label)
	end
	lifecycle.settle = function(child)
		local released = settle(child)
		w.note("settle child -> %s", tostring(released))
		return released
	end
	operation.finish = function(callback, label, ...)
		w.note("finish '%s'%s", tostring(label), callback == nil and "" or " with a callback")
		return finish(callback, label, ...)
	end
end

--- Records what the manager asks of the real requirement registry.
--- @param w table World.
function M.install_registry(w)
	local Registry = require("ai.ui.menu.requirement_operation_registry")
	local new = Registry.new
	Registry.new = function(options)
		w.note("registry %s", render(options))
		local registry = new(options)
		local begin = registry.begin
		registry.begin = function(capability)
			local operation, reason = begin(capability)
			if operation == nil then return nil, reason end
			w.operation = operation
			record_operation(w, operation)
			if w.on_begin then w.on_begin(operation) end
			return operation
		end
		local create_owner = registry.create_owner
		registry.create_owner = function(label)
			w.note("create owner '%s'", tostring(label))
			return create_owner(label)
		end
		w.registry = registry
		return registry
	end
end

--- Installs the admission and the managed download receipts.
--- @param w table World.
function M.install_receipts(w)
	install_admission(w)
	install_managed_pull(w)
end

return M
