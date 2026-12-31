--- tests/unit/hotstrings/engine/expander/expansion/test_emit_tokens_timer_retention.lua

--- ==============================================================================
--- MODULE: Deferred Synthetic Token Timer Retention
--- DESCRIPTION:
--- Proves that an ignored emit_tokens() scheduling handle remains strongly owned
--- until its callback runs. Hammerspoon stops a timer userdata when Lua collects
--- it; a test stub that globally retains callbacks cannot expose this failure.
--- ==============================================================================

local helpers = require("tests.helpers")


local function load_fixture()
	for _, name in ipairs({
		"hotstrings.engine.expander.utils", "clipboard.adapters.clipboard", "core.events.timer_scheduler", "platform.input.synthetic_input",
		"core.logger.engine.logger", "core.timing.engine.timings", "core.text.engine.utils",
	}) do
		package.loaded[name] = nil
	end
	package.loaded["tests.stubs.hs"] = nil
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	_G.hs = hs_stub
	package.loaded["hs"] = hs_stub

	local pending = {}
	local now = 0
	hs_stub.timer.absoluteTime = function() return now * 1e9 end
	hs_stub.timer.secondsSinceEpoch = function() return 1900000000 + now end
	hs_stub.timer.new = function(delay, callback)
		local entry = {
			delay = delay,
			callback = callback,
			stopped = false,
			fired = false,
			active = false,
		}
		pending[#pending + 1] = entry
		local handle = {}
		function handle:start() entry.active = true; return self end
		function handle:stop() entry.active = false; entry.stopped = true; return self end
		function handle:running() return entry.active end
		setmetatable(handle, { __gc = function(self) self:stop() end })
		return handle
	end

	local tx = {
		kind = "emission",
		sealed = false,
		completed = false,
		active_retains = 0,
		completion_callbacks = {},
		dispatch_callbacks = {},
	}
	local debt_tx = nil
	local retain_count = 0
	local release_count = 0
	local debt_retain_count = 0
	local debt_release_count = 0
	local function complete_emission_if_idle()
		if tx.completed or not tx.sealed or tx.active_retains ~= 0 then return end
		tx.completed = true
		for _, callback in ipairs(tx.completion_callbacks) do
			callback(tx, "complete")
		end
	end
	package.loaded["platform.input.synthetic_input"] = {
		current_transaction = function() return tx end,
		begin = function()
			assert(debt_tx == nil, "one clipboard owner must create one drain debt")
			debt_tx = { kind = "clipboard_debt", sealed = false, cancelled = false }
			return debt_tx
		end,
		retain = function(owner)
			if owner == tx then
				retain_count = retain_count + 1
				tx.active_retains = tx.active_retains + 1
			elseif owner == debt_tx then
				debt_retain_count = debt_retain_count + 1
			else
				error("retained an unknown synthetic transaction")
			end
			return { owner = owner, active = true }
		end,
		seal = function(owner)
			assert(owner == debt_tx and owner.cancelled ~= true,
				"only the clipboard debt is sealed through the production adapter")
			owner.sealed = true
			return true
		end,
		release = function(owner, token)
			assert(token ~= nil and token.owner == owner and token.active == true,
				"a retain must release its exact active token")
			token.active = false
			if owner == tx then
				release_count = release_count + 1
				tx.active_retains = tx.active_retains - 1
				complete_emission_if_idle()
			elseif owner == debt_tx then
				debt_release_count = debt_release_count + 1
			else
				error("released an unknown synthetic transaction")
			end
			return true
		end,
		cancel = function(owner)
			assert(owner == debt_tx, "only clipboard debt can be canceled here")
			owner.cancelled = true
			return true
		end,
		on_complete = function(owner, callback)
			assert(owner == tx and type(callback) == "function",
				"paste restore must observe the ambient emission transaction")
			owner.completion_callbacks[#owner.completion_callbacks + 1] = callback
			complete_emission_if_idle()
			return true
		end,
		with_transaction = function(_, callback) return callback() end,
		on_dispatched = function(owner, callback)
			assert(owner == tx, "handoff must observe the exact emission transaction")
			owner.dispatch_callbacks[#owner.dispatch_callbacks + 1] = callback
		end,
		emit_key_stroke = function()
			local batch = {}
			for _, callback in ipairs(tx.dispatch_callbacks) do callback(tx, batch, "dispatched") end
			return true, batch
		end,
		emit_key_strokes = function() return true end,
	}
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["core.timing.engine.timings"] = {
		count = function() return 1 end,
		sec = function(_section, key)
			if key == "clipboard_paste_settle_ms" then return 0.05 end
			return 0.15
		end,
	}

	local pasted = {}
	hs_stub.pasteboard.allContentTypes = function() return { { "original" } } end
	hs_stub.pasteboard.readAllData = function() return { original = "snapshot" } end
	local native_set_contents = hs_stub.pasteboard.setContents
	local native_write_all_data = hs_stub.pasteboard.writeAllData
	hs_stub.pasteboard.writeAllData = native_write_all_data
	hs_stub.pasteboard.setContents = function(value)
		native_set_contents(value)
		if value ~= "" then pasted[#pasted + 1] = value end
		return true
	end

	local function fire_all()
		for _ = 1, 20 do
			local next_entry = nil
			for _, entry in ipairs(pending) do
				if entry.active and not entry.stopped and not entry.fired
					and (next_entry == nil or entry.delay < next_entry.delay) then
					next_entry = entry
				end
			end
			if next_entry == nil then break end
			next_entry.fired = true
			now = now + next_entry.delay
			next_entry.callback()
		end
	end

	return {
		utils = require("hotstrings.engine.expander.utils"),
		pasted = pasted,
		fire_all = fire_all,
		seal_emission = function()
			tx.sealed = true
			complete_emission_if_idle()
		end,
		retain_count = function() return retain_count end,
		release_count = function() return release_count end,
		debt_retain_count = function() return debt_retain_count end,
		debt_release_count = function() return debt_release_count end,
	}
end


helpers.describe("emit_tokens deferred timer lifetime", function()
	helpers.it("survives GC after the caller discards the scheduling handle", function()
		local fixture = load_fixture()
		fixture.utils.emit_tokens({
			{ kind = "text", value = ("A"):rep(60), paste = true },
			{ kind = "text", value = ("B"):rep(60), paste = true },
		})
		helpers.assert_eq(fixture.retain_count(), 1)
		fixture.seal_emission()
		collectgarbage("collect")
		collectgarbage("collect")
		fixture.fire_all()

		helpers.assert_eq(#fixture.pasted, 2,
			"GC must not cancel the deferred half of one logical replacement")
		helpers.assert_eq(fixture.pasted[2], ("B"):rep(60))
		helpers.assert_eq(fixture.release_count(), 1,
			"the transaction retain must close after deferred output runs")
		helpers.assert_eq(fixture.debt_retain_count(), 1,
			"clipboard mutation must retain one independent drain-visible restore debt")
		helpers.assert_eq(fixture.debt_release_count(), 1,
			"the exact clipboard debt must close after the original snapshot is restored")
	end)
end)
