--- tests/unit/shortcuts/ui/test_action_picker_stale_owners.lua

--- ==============================================================================
--- MODULE: Action Picker Stale Owners
--- DESCRIPTION:
--- A closed picker holds nothing of its window, and a window the picker gave up
--- while it was opening receives no catalogue and admits no second window.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.support.shortcuts.action_picker_window_fixture")

local function declared() return { presentation_id = "slot_picker", items = {} } end

--- Whether the newest window can still be reached once the case drops it.
local function retained_after(h, close)
	local weak = setmetatable({ h.views[#h.views] }, { __mode = "v" })
	close(weak[1])
	h.views[#h.views] = nil
	collectgarbage()
	collectgarbage()
	return weak[1] ~= nil
end

--- Runs `during` inside the presentation check of the given rank.
local function on_check(h, rank, during)
	h.current_hook = function(count)
		if count ~= rank then return end
		h.current_hook = nil
		during()
	end
end

helpers.describe("action picker: a closed window", function()
	helpers.it("is released once the picker is closed", function()
		with_picker(function(picker, h)
			h.open()
			helpers.assert_eq(retained_after(h, function() helpers.assert_eq(picker.close(), true) end), false)
		end)
	end)

	helpers.it("is released once the user closes it", function()
		with_picker(function(_, h)
			h.open()
			helpers.assert_eq(retained_after(h, function(view) view.options.on_close() end), false)
		end)
	end)
end)

helpers.describe("action picker: a window given up while it opens", function()
	helpers.it("receives no catalogue when it cannot be deleted", function()
		with_picker(function(picker, h)
			h.on_show = function()
				h.on_show = nil
				picker.close()
				h.delete_mode = "refuse"
			end
			helpers.assert_eq(h.open(), false)
			h.views[1].options.on_navigation("didFinishNavigation")
			helpers.assert_eq(#h.views[1].evaluations, 0)
		end)
	end)

	helpers.it("receives no catalogue when it is deleted while the catalogue is encoded", function()
		with_picker(function(picker, h)
			helpers.assert_eq(h.open(declared()), true)
			h.on_encode = function()
				h.on_encode = nil
				h.release_refused = true
				picker.close()
			end
			local sent = #h.views[1].evaluations
			h.views[1].options.on_navigation("didFinishNavigation")
			helpers.assert_eq(h.views[1].deleted, true, "the premise: the window is gone")
			helpers.assert_eq(#h.views[1].evaluations, sent)
		end)
	end)
end)

helpers.describe("action picker: another picker opened and closed during a check", function()
	local function open_and_close(picker, h)
		helpers.assert_eq(h.open({ title = "Other", items = {} }), true)
		helpers.assert_eq(picker.close(), true)
	end

	helpers.it("takes no bridge when that happened while it replaced the window", function()
		with_picker(function(picker, h)
			local released = 0
			on_check(h, 3, function()
				open_and_close(picker, h)
				local controller = h.controllers[1]
				local set = controller.setCallback
				controller.setCallback = function(self, callback)
					if callback == nil then released = released + 1 end
					return set(self, callback)
				end
			end)
			helpers.assert_eq(h.open(declared()), false)
			helpers.assert_eq(released, 0, "no bridge was reserved, so none had to be released")
		end)
	end)

	helpers.it("opens no window when that happened once its bridge was reserved", function()
		with_picker(function(picker, h)
			on_check(h, 4, function() open_and_close(picker, h) end)
			helpers.assert_eq(h.open(declared()), false)
			helpers.assert_eq(#h.views, 1, "only the other picker had a window")
		end)
	end)
end)

helpers.describe("action picker: the declared window factory", function()
	helpers.it("uses the factory it checked, not one swapped in by the last check", function()
		with_picker(function(_, h)
			local swapped = 0
			on_check(h, 6, function()
				package.loaded["core.ui.ui.builder"].show_webview = function()
					swapped = swapped + 1
					return nil
				end
			end)
			h.open(declared())
			helpers.assert_eq(swapped, 0)
			helpers.assert_eq(#h.views, 1)
		end)
	end)
end)
