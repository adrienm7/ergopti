--- tests/support/menu/click_gate_world_mut.lua

--- ==============================================================================
--- MODULE: Click Gate World
--- DESCRIPTION:
--- A click gate over ports the tests set by field, for both click gate suites.
--- ==============================================================================

local Recorder = require("tests.support.menu.builder_recorder_mut")

--- Runs a body over a gate whose ports the test sets by field.
--- @param body function Receives the fixture and the module.
local function with_gate(body)
	local recorder = Recorder.new("menu.click_gate")
	Recorder.with_modules({ "menu.ui.builder.click_gate" }, { ["core.logger.engine.logger"] = recorder.logger }, function()
		local ClickGate = require("menu.ui.builder.click_gate")
		local f = { take = recorder.take, note = recorder.note, clock = 1000, terminal = false,
			reloading = false, stale = false, stored = nil, timers = {}, delays = {} }
		--- A port reading one fixture field, raising when the field is an error.
		local function reads(field)
			return function()
				if type(f[field]) == "table" and f[field].raises then error(f[field].raises, 0) end
				return f[field]
			end
		end
		f.deps = {
			terminal_pending = reads("terminal"),
			is_reloading = reads("reloading"),
			stale = reads("stale"),
			refresh = function()
				recorder.note("refresh")
				return reads("fresh")()
			end,
			current_items = function() recorder.note("current_items"); return f.items end,
			store = {
				get = function(...)
					recorder.note("get " .. select("#", ...) .. " " .. tostring((...)))
					if f.get_raises then error(f.get_raises, 0) end
					return f.stored
				end,
				set = function(key, text)
					if f.set_raises then error(f.set_raises, 0) end
					recorder.note("set " .. key)
					if f.set_answer ~= nil then return f.set_answer end
					f.stored = text
					return true
				end,
				delete = function(key)
					recorder.note("delete " .. key)
					if f.delete_raises then error(f.delete_raises, 0) end
					if f.delete_answer ~= nil then return f.delete_answer end
					f.stored = nil
				end,
			},
			schedule = function(seconds, fn)
				f.delays[#f.delays + 1] = seconds
				if f.schedule_raises then error("no timer", 0) end
				f.timers[#f.timers + 1] = fn
				return f.schedule_answer
			end,
			notify_lost = function()
				recorder.note("notify_lost")
				if f.notify_raises then error(f.notify_raises, 0) end
			end,
			now = function() return f.clock end,
			around_click = function(path, run)
				recorder.note("scope " .. table.concat(path, "/"))
				return run()
			end,
		}
		f.gate = ClickGate.new(f.deps)
		--- Fires every armed timer once.
		function f.fire()
			local due = f.timers
			f.timers = {}
			for _, fn in ipairs(due) do fn() end
		end
		--- A row whose action writes its arguments, nil holes included.
		function f.row(title, fields)
			local row = { title = title, fn = function(...)
				local parts = { "ran " .. title, tostring(select("#", ...)) }
				for index = 1, select("#", ...) do parts[#parts + 1] = tostring((select(index, ...))) end
				recorder.note(table.concat(parts, " "))
				return title .. " answered", 2
			end }
			for name, value in pairs(fields or {}) do row[name] = value end
			return row
		end
		body(f, ClickGate)
	end)
end

local HELD = "info menu.click_gate: Menu click on '%s' held: a reload is in progress; it runs once the reload ends."

return {
	with_gate = with_gate,
	HELD = HELD,
}
