--- tests/unit/shortcuts/ui/test_action_picker_guards.lua

--- ==============================================================================
--- MODULE: Action Picker Reentrancy and Early Refusals
--- DESCRIPTION:
--- A window being closed receives nothing more, and a picker that cannot open
--- under its declared title takes nothing: no bridge, no discovery, no window.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.support.shortcuts.action_picker_window_fixture")

local function declared(items) return { presentation_id = "slot_picker", items = items or {} } end

--- Runs `during` inside the native delete of the newest window.
local function while_deleting(h, during)
	local view = h.views[#h.views]
	local native_delete = view.delete
	function view:delete()
		during(self)
		return native_delete(self)
	end
	return view
end

--- Swaps one field of the loaded quoting module for the case.
local function with_quote(quote, body)
	local Json = require("core.text.engine.json")
	local original = Json.quote
	Json.quote = quote
	local ok, failure = xpcall(body, debug.traceback)
	Json.quote = original
	if not ok then error(failure, 0) end
end





-- =========================================
-- =========================================
-- ======= 1/ While a Window Closes ========
-- =========================================
-- =========================================

helpers.describe("action picker while its window closes", function()
	helpers.it("refuses a second close and sends the page nothing", function()
		with_picker(function(picker, h)
			h.open()
			h.init()
			local nested, before
			local view = while_deleting(h, function(self)
				before = #self.evaluations
				nested = picker.close()
				self.options.on_navigation("didFinishNavigation")
				h.deliver_automation({ choices = {} })
			end)
			helpers.assert_eq(picker.close(), true)
			helpers.assert_eq(nested, false, "the close already running owns the window")
			helpers.assert_eq(#view.evaluations, before)
			helpers.assert_eq(view.deletes, 1)
		end)
	end)

	helpers.it("keeps a window that reported closing and then failed to close", function()
		with_picker(function(picker, h)
			h.open()
			h.delete_mode = "close_then_throw"
			helpers.assert_eq(picker.close(), false)
			h.delete_mode = nil
			helpers.assert_eq(picker.close(), true)
			helpers.assert_eq(h.views[1].deletes, 2, "the retained window is deleted again")
		end)
	end)

	helpers.it("does not delete a gone window again while only the bridge is pending", function()
		with_picker(function(picker, h)
			h.open()
			h.release_refused = true
			helpers.assert_eq(picker.close(), false)
			h.release_refused = false
			helpers.assert_eq(picker.close(), true)
			helpers.assert_eq(h.views[1].deletes, 1)
		end)
	end)

	helpers.it("closes the automation script it sends", function()
		with_picker(function(_, h)
			h.open()
			h.deliver_automation({ choices = {} })
			local view = h.views[1]
			helpers.assert_eq(view.evaluations[#view.evaluations]:sub(-2), "})")
		end)
	end)

	helpers.it("logs no failure for messages that are not requests", function()
		with_picker(function(_, h)
			h.open()
			for _, body in ipairs({ false, "confirm", 3 }) do h.post(body) end
			for _, record in ipairs(h.logs) do helpers.assert_true(record.level ~= "error", record.text) end
		end)
	end)

	helpers.it("asks nothing about a program of a picker already closed", function()
		with_picker(function(picker, h)
			h.resolution = "scalar"
			h.open()
			h.on_resolve = function() picker.close() end
			h.post({ action = "confirm", id = "run_program", providerKey = "k" })
			helpers.assert_nil(h.checked_program)
		end)
	end)
end)

helpers.describe("action picker while its window closes, part 2", function()
	helpers.it("says nothing about a refusal for a picker closed while it is quoted", function()
		with_picker(function(picker, h)
			h.program_reason = "kept"
			h.open()
			with_quote(function() picker.close() end, function()
				h.post({ action = "confirm", id = "run_program", parameter = "p" })
			end)
			helpers.assert_eq(h.logged("error", "refusal could not be encoded"), false)
		end)
	end)

	helpers.it("sends no empty refusal to the page", function()
		with_picker(function(_, h)
			h.program_reason = "kept"
			h.open()
			local view = h.views[1]
			local before = #view.evaluations
			with_quote(function() return "" end, function()
				h.post({ action = "confirm", id = "run_program", parameter = "p" })
			end)
			helpers.assert_eq(#view.evaluations, before)
			helpers.assert_true(h.logged("error", "refusal could not be encoded"))
		end)
	end)

	helpers.it("uses the root assets when the shared page cannot be resolved", function()
		with_picker(function(_, h)
			h.open()
			helpers.assert_eq(h.views[1].options.assets_dir, "/")
		end, function(h) h.no_shared = true end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Failed Openings ===========
-- ======================================
-- ======================================

helpers.describe("action picker abandoned opening", function()
	helpers.it("retires its discovery at once", function()
		for _, flag in ipairs({ "bind_refused", "no_geometry", "factory_refuses" }) do
			with_picker(function(_, h)
				h[flag] = true
				helpers.assert_eq(h.open(), false, flag)
				helpers.assert_eq(h.invalidations, 1, flag)
			end)
		end
	end)

	helpers.it("tries to close the window the bridge cannot be attached to", function()
		with_picker(function(_, h)
			package.loaded["core.ui.ui.builder"].show_webview = function() return 12 end
			helpers.assert_eq(h.open(), false)
			helpers.assert_true(h.logged("error", "close did not commit"))
		end)
	end)

	helpers.it("accepts a factory that gives no window after the picker was closed", function()
		with_picker(function(picker, h)
			package.loaded["core.ui.ui.builder"].show_webview = function() picker.close() end
			helpers.assert_eq(h.open(), false)
		end)
		with_picker(function(picker, h)
			local factory = package.loaded["core.ui.ui.builder"]
			local show = factory.show_webview
			factory.show_webview = function() picker.close(); return {} end
			helpers.assert_eq(h.open(), false)
			factory.show_webview = show
			helpers.assert_eq(h.open(), true, "a handle with nothing to delete is not adopted")
		end)
	end)

	helpers.it("takes nothing more once the declared title has retired", function()
		-- The check at which the title retires, and what was already taken by then
		local cases = {
			{ step = 1, controllers = 0, discoveries = 0 }, { step = 2, controllers = 0, discoveries = 0 },
			{ step = 3, controllers = 0, discoveries = 0 }, { step = 4, controllers = 1, discoveries = 0 },
			{ step = 5, controllers = 1, discoveries = 1 },
		}
		for _, case in ipairs(cases) do
			with_picker(function(_, h)
				h.current_hook = function(seen) if seen >= case.step then h.current = false end end
				local items = { { type = "action", id = "run_workflow" } }
				helpers.assert_eq(h.open(declared(items)), false, "step " .. case.step)
				helpers.assert_eq(#h.controllers, case.controllers, "bridge at step " .. case.step)
				helpers.assert_eq(h.discoveries, case.discoveries, "discovery at step " .. case.step)
				helpers.assert_eq(h.invalidations, case.discoveries, "retired at step " .. case.step)
				helpers.assert_eq(h.workflow_reads, 0, "catalogue at step " .. case.step)
				helpers.assert_eq(#h.views, 0, "window at step " .. case.step)
				helpers.assert_eq(h.logged("error", "unpublished bridge"), false, "released at step " .. case.step)
			end)
		end
	end)

	helpers.it("releases everything when the title retires just before the window", function()
		with_picker(function(_, h)
			h.current_hook = function(seen) if seen >= 6 then h.current = false end end
			helpers.assert_eq(h.open(declared()), false)
			helpers.assert_eq(#h.views, 0)
			helpers.assert_eq(h.invalidations, 1)
			helpers.assert_nil(h.receiver)
		end)
	end)

	helpers.it("records an unpublished bridge it cannot release", function()
		with_picker(function(_, h)
			h.current_hook = function(seen) if seen >= 4 then h.current = false end end
			h.release_refused = true
			helpers.assert_eq(h.open(declared()), false)
			helpers.assert_true(h.logged("error", "unpublished bridge cleanup remains pending"))
		end)
	end)
end)

helpers.describe("action picker abandoned opening, part 2", function()
	helpers.it("reads no caption of a title that is stale or overtaken", function()
		for name, arrange in pairs({
			stale = function(h) h.current = false end,
			closed = function(h, picker) h.on_prepare = function() picker.close() end end,
			overtaken = function(h, picker)
				h.on_prepare = function() h.on_prepare = nil; h.open({ items = {} }); picker.close() end
			end,
		}) do
			with_picker(function(picker, h)
				h.open()
				local reads = 0
				h.on_fields = function() reads = reads + 1 end
				arrange(h, picker)
				helpers.assert_eq(h.open(declared()), false, name)
				helpers.assert_eq(reads, 0, name)
			end)
		end
	end)

	helpers.it("keeps the open picker when the title retires while its captions are read", function()
		with_picker(function(_, h)
			h.open()
			h.on_fields = function() h.current = false end
			helpers.assert_eq(h.open(declared()), false)
			helpers.assert_eq(h.views[1].deleted, false)
		end)
	end)

	helpers.it("yields when the open picker is closed while the captions are read", function()
		with_picker(function(picker, h)
			h.open()
			h.on_fields = function() picker.close() end
			helpers.assert_eq(h.open(declared()), false)
			helpers.assert_eq(#h.views, 1)
		end)
	end)

	helpers.it("prepares nothing when an owner of the title was already replaced", function()
		with_picker(function(_, h)
			package.loaded["core.ui.ui.builder"].presentation_current = function() return true end
			helpers.assert_eq(h.open(declared()), false)
			helpers.assert_eq(#h.prepared, 0)
		end)
	end)

	helpers.it("sends a page initialization while the declared title holds, else none", function()
		with_picker(function(_, h)
			h.open(declared())
			local view = h.views[1]
			local before = #view.evaluations
			h.post({ action = "ready" })
			helpers.assert_eq(view.evaluations[before + 1]:sub(1, 5), "init(")
			helpers.assert_eq(view.deleted, false)
			local encoded = #h.encoded
			h.current = false
			h.post({ action = "ready" })
			helpers.assert_eq(#h.encoded, encoded, "a retired title encodes no page")
		end)
	end)
end)
