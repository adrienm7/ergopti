--- tests/unit/shortcuts/ui/test_action_picker_presentation.lua

--- ==============================================================================
--- MODULE: Action Picker Declared Title
--- DESCRIPTION:
--- A picker titled from a declared presentation opens only while that title is
--- the current one and nothing else took the picker meanwhile.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.support.shortcuts.action_picker_window_fixture")

local OWNERS = {
	"prepare_app_presentation", "presentation_fields", "presentation_current", "show_webview",
	"get_app_geometry", "get_centered_frame",
}

local function declared(extra)
	local opts = { presentation_id = "slot_picker", items = {} }
	for key, value in pairs(extra or {}) do opts[key] = value end
	return opts
end

local function live_windows(h)
	local live = 0
	for _, view in ipairs(h.views) do if not view.deleted then live = live + 1 end end
	return live
end





-- ==================================
-- ==================================
-- ======= 1/ Declared Window =======
-- ==================================
-- ==================================

helpers.describe("action picker declared title", function()
	helpers.it("hands the window its receipt and the page its declared captions", function()
		with_picker(function(picker, h)
			helpers.assert_eq(h.open(declared()), true)
			helpers.assert_eq(h.prepared, { { app = "action_picker", id = "slot_picker" } })
			local options = h.views[1].options
			helpers.assert_eq(options.app_id, "action_picker")
			helpers.assert_eq(options.presentation_id, "slot_picker")
			helpers.assert_eq(options.presentation_receipt, h.receipt)
			helpers.assert_nil(options.title)
			helpers.assert_eq(options.is_current(), true)
			local payload = h.init()
			helpers.assert_eq(payload.title, "Declared title")
			helpers.assert_eq(payload.label, "Declared label")
			h.current = false
			helpers.assert_eq(options.is_current(), false)
			h.current = true
			picker.close()
			helpers.assert_eq(options.is_current(), false)
		end)
	end)

	helpers.it("adds the caller's suffix to a contextual title, which has no label", function()
		with_picker(function(_, h)
			h.fields = { "Title, slot A" }
			helpers.assert_eq(h.open(declared({ presentation_suffix = "slot A" })), true)
			helpers.assert_eq(h.prepared, { { app = "action_picker", id = "slot_picker", suffix = "slot A" } })
			local payload = h.init()
			helpers.assert_eq(payload.title, "Title, slot A")
			helpers.assert_eq(payload.label, "dialog.action_picker.label")
		end)
	end)

	helpers.it("refuses a malformed declaration", function()
		local cases = {
			suffix_only = { presentation_suffix = "x", items = {} },
			number = declared({ presentation_id = 4 }),
			capital = declared({ presentation_id = "Slot" }),
			digit = declared({ presentation_id = "1slot" }),
			punctuation = declared({ presentation_id = "slot-picker" }),
			title = declared({ title = "Mine" }),
			label = declared({ label = "Mine" }),
			metatable = setmetatable(declared(), {}),
		}
		for name, opts in pairs(cases) do
			with_picker(function(_, h)
				helpers.assert_eq(h.open(opts), false, name)
				helpers.assert_eq(#h.prepared, 0, name)
				helpers.assert_eq(#h.views, 0, name)
			end)
		end
		with_picker(function(_, h)
			helpers.assert_eq(h.open({ presentation_id = "a1_b", items = {} }), true)
		end)
	end)
end)

helpers.describe("action picker declared title, part 2", function()
	helpers.it("refuses a title without a receipt, a title or its label", function()
		local cases = {
			receipt = function(h) h.receipt = false end,
			title = function(h) h.fields = { nil, "L" } end,
			label = function(h) h.fields = { "T" } end,
			stale = function(h) h.current = false end,
		}
		for name, arrange in pairs(cases) do
			with_picker(function(_, h)
				arrange(h)
				helpers.assert_eq(h.open(declared()), false, name)
				helpers.assert_eq(#h.views, 0, name)
			end)
		end
		with_picker(function(_, h)
			h.fields = { "T", "a label a contextual title must not have" }
			helpers.assert_eq(h.open(declared({ presentation_suffix = "s" })), false)
		end)
	end)

	helpers.it("refuses when an owner of the title changes while it is prepared", function()
		for _, owner in ipairs(OWNERS) do
			with_picker(function(_, h)
				h.on_prepare = function()
					local factory = package.loaded["core.ui.ui.builder"]
					local original = factory[owner]
					factory[owner] = function(...) return original(...) end
				end
				helpers.assert_eq(h.open(declared()), false, owner)
				helpers.assert_eq(#h.views, 0, owner)
			end)
		end
		for name, change in pairs({
			module = function() package.loaded["core.ui.ui.builder"] = {} end,
			metatable = function() setmetatable(package.loaded["core.ui.ui.builder"], {}) end,
		}) do
			with_picker(function(_, h)
				h.on_prepare = change
				helpers.assert_eq(h.open(declared()), false, name)
				helpers.assert_eq(#h.views, 0, name)
			end)
		end
	end)

	helpers.it("refuses when the caller's options change while it is prepared", function()
		local changes = {
			title = function(o) o.title = "x" end,
			label = function(o) o.label = "x" end,
			id = function(o) o.presentation_id = "other" end,
			suffix = function(o) o.presentation_suffix = "other" end,
			metatable = function(o) setmetatable(o, {}) end,
		}
		for name, change in pairs(changes) do
			with_picker(function(_, h)
				local opts = declared()
				h.on_prepare = function() change(opts) end
				helpers.assert_eq(h.open(opts), false, name)
				helpers.assert_eq(#h.views, 0, name)
			end)
		end
	end)

	helpers.it("needs the contextual title owner for a suffix", function()
		with_picker(function(_, h)
			h.fields = { "T" }
			h.on_prepare = nil
			local factory = package.loaded["core.ui.ui.builder"]
			factory.prepare_app_contextual_title = function() return h.receipt end
			helpers.assert_eq(h.open(declared({ presentation_suffix = "s" })), false)
			helpers.assert_eq(#h.views, 0)
		end)
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 2/ Reentrancy and Staleness =======
-- ===========================================
-- ===========================================

helpers.describe("action picker declared title reentrancy", function()
	helpers.it("yields to a picker opened while the title is read", function()
		for _, hook in ipairs({ "on_prepare", "on_fields" }) do
			for _, after in ipairs({ "open", "closed" }) do
				with_picker(function(picker, h)
					h[hook] = function()
						h[hook] = nil
						h.open({ title = "Other", items = {} })
						if after == "closed" then picker.close() end
					end
					local name = hook .. " " .. after
					helpers.assert_eq(h.open(declared()), false, name)
					helpers.assert_eq(#h.views, 1, name)
					helpers.assert_eq(h.views[1].deleted, after == "closed", name)
				end)
			end
		end
	end)

	helpers.it("leaves no window behind when the title retires at any step", function()
		local checks
		with_picker(function(_, h)
			h.open(declared())
			checks = h.current_checks
		end)
		helpers.assert_true(checks >= 4, "the title is checked again before each step")
		for step = 1, checks do
			with_picker(function(picker, h)
				h.current_hook = function(seen) if seen >= step then h.current = false end end
				helpers.assert_eq(h.open(declared()), false, "step " .. step)
				helpers.assert_eq(live_windows(h), 0, "step " .. step)
				h.current_hook, h.current = nil, true
				helpers.assert_eq(h.open(), true, "nothing is left pending after step " .. step)
				picker.close()
			end)
		end
	end)

	helpers.it("yields to a picker opened at any step", function()
		local checks
		with_picker(function(_, h)
			h.open(declared())
			checks = h.current_checks
		end)
		for step = 1, checks do
			with_picker(function(_, h)
				h.current_hook = function(seen)
					if seen == step then h.open({ title = "Successor", items = {} }) end
				end
				helpers.assert_eq(h.open(declared()), false, "step " .. step)
				helpers.assert_eq(live_windows(h), 1, "step " .. step)
				helpers.assert_eq(h.views[#h.views].options.title, "Successor", "step " .. step)
				helpers.assert_eq(h.views[#h.views].deleted, false, "step " .. step)
			end)
		end
	end)

	helpers.it("replaces the open picker only while the title holds", function()
		with_picker(function(_, h)
			h.open({ title = "Old", items = {} })
			local view = h.views[1]
			local native_delete = view.delete
			function view:delete() h.current = false; return native_delete(self) end
			helpers.assert_eq(h.open(declared()), false)
			helpers.assert_eq(#h.views, 1)
		end)
		with_picker(function(_, h)
			h.open({ title = "Old", items = {} })
			helpers.assert_eq(h.open(declared()), true)
			helpers.assert_eq(h.views[1].deleted, true)
		end)
	end)
end)

helpers.describe("action picker declared title reentrancy, part 2", function()
	helpers.it("closes instead of initializing a page whose title retired", function()
		with_picker(function(_, h)
			h.open(declared())
			local view = h.views[1]
			local before = #view.evaluations
			h.current = false
			h.post({ action = "ready" })
			helpers.assert_eq(#view.evaluations, before)
			helpers.assert_eq(view.deleted, true)
		end)
		with_picker(function(_, h)
			h.open(declared())
			local view = h.views[1]
			local before = #view.evaluations
			h.on_encode = function() h.current = false end
			h.post({ action = "ready" })
			helpers.assert_eq(#view.evaluations, before)
			helpers.assert_eq(view.deleted, true)
		end)
	end)
end)
