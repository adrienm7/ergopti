--- tests/unit/menu/ui/tray/test_tray_menu_adapter_mut.lua

--- ==============================================================================
--- MODULE: TrayMenu Adapter Calls
--- DESCRIPTION:
--- Every native call the TrayMenu adapter makes on an owned menubar double, in
--- order, with its answers and its log lines.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.small_modules_recorder_mut")

local MODULE = "tray.adapters.menu"
local LOG = "error tray.adapters.menu: "

--- A menubar double recording its calls; `fail` names methods that refuse.
local function menubar_double(name, events)
	local item = { fail = {} }
	for _, method in ipairs({ "setIcon", "setTitle", "setMenu", "setTooltip", "delete" }) do
		item[method] = function(self, value)
			events[#events + 1] = { name, method, value }
			if self.fail[method] == "raise" then error(method .. " broke", 0) end
			if self.fail[method] then return nil end
			return self
		end
	end
	return item
end

--- Runs a body over a fresh adapter.
--- @param body function Receives (Menu, fixture).
local function with_adapter(body)
	local logger, take = Recorder.logger()
	local f = { take = take, events = {}, created = {}, loaded = {}, files = {}, image = { kind = "image" } }
	f.new_menubar = function()
		local item = menubar_double("item" .. (#f.created + 1), f.events)
		f.created[#f.created + 1] = item
		return item
	end
	f.load = function() return f.image end
	local hs = {
		menubar = { new = function() return f.new_menubar() end },
		image = { imageFromPath = function(path)
			f.loaded[#f.loaded + 1] = path
			return f.load()
		end },
	}
	local previous = io.open
	Recorder.with_hs(hs, function()
		Recorder.with_modules({ MODULE }, { ["core.logger.engine.logger"] = logger }, function()
			local menu = require(MODULE)
			io.open = function(path, mode)
				f.files[#f.files + 1] = { path, mode }
				if path ~= "/icons/logo.png" then return nil end
				return { close = function() f.files[#f.files + 1] = "close" end }
			end
			local ok, err = xpcall(body, debug.traceback, menu, f)
			io.open = previous
			if not ok then error(err, 0) end
		end)
	end)
end





-- =============================
-- =============================
-- ======= 1/ Mutations ========
-- =============================
-- =============================

helpers.describe("tray menu adapter: text, menu and tooltip", function()
	helpers.it("creates one item on first use and passes each value through", function()
		with_adapter(function(menu, f)
			helpers.assert_eq(#f.created, 0)
			local items = { { title = "Quit" } }
			helpers.assert_eq(menu.setTitle("E"), true)
			helpers.assert_eq(menu.setMenu(items), true)
			helpers.assert_eq(menu.setTooltip("Ergopti"), true)
			helpers.assert_eq(#f.created, 1)
			helpers.assert_eq(f.events, { { "item1", "setTitle", "E" }, { "item1", "setMenu", items },
				{ "item1", "setTooltip", "Ergopti" } })
			helpers.assert_true(rawequal(f.events[2][3], items))
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("reports a refused and a raising native mutation by name", function()
		with_adapter(function(menu, f)
			menu.setTitle("E")
			local item = f.created[1]
			item.fail = { setTitle = true, setMenu = true, setTooltip = "raise" }
			helpers.assert_eq(menu.setTitle("x"), false)
			helpers.assert_eq(menu.setMenu({}), false)
			helpers.assert_eq(menu.setTooltip("x"), false)
			helpers.assert_eq(f.take(), {
				LOG .. "setTitle(): hs.menubar refused the mutation.",
				LOG .. "setMenu(): hs.menubar refused the mutation.",
				LOG .. "setTooltip(): hs.menubar failed: setTooltip broke",
			})
		end)
	end)

	helpers.it("answers false while the item cannot be created, then retries", function()
		with_adapter(function(menu, f)
			local create = f.new_menubar
			f.new_menubar = function() return nil end
			helpers.assert_eq(menu.setTitle("E"), false)
			helpers.assert_eq(f.take(), { LOG .. "_ensure_menubar(): hs.menubar.new failed \226\128\148 nil" })
			f.new_menubar = function() error("no status bar", 0) end
			helpers.assert_eq(menu.setMenu({}), false)
			helpers.assert_eq(f.take(), { LOG .. "_ensure_menubar(): hs.menubar.new failed \226\128\148 no status bar" })
			helpers.assert_eq(f.events, {})
			f.new_menubar = create
			helpers.assert_eq(menu.setTitle("E"), true)
		end)
	end)
end)





-- =========================
-- =========================
-- ======= 2/ Icon =========
-- =========================
-- =========================

helpers.describe("tray menu adapter: icon", function()
	helpers.it("loads an existing file, draws it, then the title", function()
		with_adapter(function(menu, f)
			helpers.assert_eq(menu.setIcon({ image = "/icons/logo.png" }), true)
			helpers.assert_eq(f.files, { { "/icons/logo.png", "r" }, "close" })
			helpers.assert_eq(f.loaded, { "/icons/logo.png" })
			helpers.assert_eq(f.events, { { "item1", "setIcon", f.image } })
			helpers.assert_true(rawequal(f.events[1][3], f.image))
			f.events[1] = nil
			helpers.assert_eq(menu.setIcon({ image = "/icons/logo.png", title = "" }), true)
			helpers.assert_eq(f.events, { { "item1", "setIcon", f.image }, { "item1", "setTitle", "" } })
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("draws a prebuilt image without touching the disk", function()
		with_adapter(function(menu, f)
			local data = { kind = "data" }
			helpers.assert_eq(menu.setIcon({ image = "/icons/logo.png", imageData = data, title = 5 }), true)
			helpers.assert_true(rawequal(f.events[1][3], data))
			helpers.assert_eq(#f.events, 1)
			helpers.assert_eq({ f.files, f.loaded }, { {}, {} })
		end)
	end)

	helpers.it("answers the title mutation", function()
		with_adapter(function(menu, f)
			menu.setTitle("E")
			f.created[1].fail = { setTitle = true }
			helpers.assert_eq(menu.setIcon({ imageData = {}, title = "t" }), false)
			helpers.assert_eq(f.take(), { LOG .. "setTitle(): hs.menubar refused the mutation." })
		end)
	end)

	helpers.it("stops at a refused icon and leaves the title", function()
		for _, opts in ipairs({ { imageData = {}, title = "t" }, { image = "/icons/logo.png", title = "t" } }) do
			with_adapter(function(menu, f)
				menu.setTitle("E")
				f.created[1].fail = { setIcon = true }
				helpers.assert_eq(menu.setIcon(opts), false)
				helpers.assert_eq(#f.events, 2)
				helpers.assert_eq(f.events[2][2], "setIcon")
				helpers.assert_eq(f.take(), { LOG .. "setIcon(): hs.menubar refused the mutation." })
			end)
		end
	end)

	helpers.it("refuses anything that names no image", function()
		with_adapter(function(menu, f)
			helpers.assert_eq(menu.setIcon("/icons/logo.png"), false)
			helpers.assert_eq(f.take(), { LOG
				.. "setIcon() refused: it takes an option map whose image names a file, not /icons/logo.png." })
			for _, opts in ipairs({ {}, { image = "" }, { image = 5, title = "t" } }) do
				helpers.assert_eq(menu.setIcon(opts), false)
				helpers.assert_eq(f.take(), { LOG .. "setIcon() refused: the option map names no image file." })
			end
			helpers.assert_eq({ f.events, f.files, #f.created }, { {}, {}, 0 })
		end)
	end)

	helpers.it("refuses a missing file without loading it", function()
		with_adapter(function(menu, f)
			helpers.assert_eq(menu.setIcon({ image = "/icons/gone.png", title = "t" }), false)
			helpers.assert_eq(f.take(), {
				LOG .. "setIcon() refused: the tray icon file '/icons/gone.png' is missing." })
			helpers.assert_eq({ f.events, f.loaded }, { {}, {} })
		end)
	end)
end)

helpers.describe("tray menu adapter: icon", function()
	helpers.it("refuses a file hs.image cannot decode", function()
		with_adapter(function(menu, f)
			f.load = function() return nil end
			helpers.assert_eq(menu.setIcon({ image = "/icons/logo.png" }), false)
			helpers.assert_eq(f.take(), { LOG .. "setIcon(): image load failed: nil." })
			f.load = function() error("bad data", 0) end
			helpers.assert_eq(menu.setIcon({ image = "/icons/logo.png" }), false)
			helpers.assert_eq(f.take(), { LOG .. "setIcon(): image load failed: bad data" })
			helpers.assert_eq(f.events, {})
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Ownership =========
-- ==============================
-- ==============================

helpers.describe("tray menu adapter: adopt and destroy", function()
	helpers.it("adopts an existing item instead of creating one", function()
		with_adapter(function(menu, f)
			local mine = menubar_double("mine", f.events)
			helpers.assert_eq(menu.adopt(nil), false)
			helpers.assert_eq(menu.adopt(mine), true)
			helpers.assert_eq(menu.adopt(mine), true)
			menu.setTitle("E")
			helpers.assert_eq(#f.created, 0)
			helpers.assert_eq(f.events, { { "mine", "setTitle", "E" } })
		end)
	end)

	helpers.it("removes the item it owned before adopting another", function()
		with_adapter(function(menu, f)
			menu.setTitle("E")
			local mine = menubar_double("mine", f.events)
			helpers.assert_eq(menu.adopt(mine), true)
			menu.setTitle("F")
			helpers.assert_eq(f.events, { { "item1", "setTitle", "E" }, { "item1", "delete" },
				{ "mine", "setTitle", "F" } })
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("still adopts when the old item cannot be removed", function()
		with_adapter(function(menu, f)
			menu.setTitle("E")
			f.created[1].fail = { delete = "raise" }
			local mine = menubar_double("mine", f.events)
			helpers.assert_eq(menu.adopt(mine), true)
			helpers.assert_eq(f.take(), {
				LOG .. "destroy(): hs.menubar delete failed; exact owner retained: delete broke",
				LOG .. "adopt(): the previous menubar item could not be removed; two icons stay.",
			})
			menu.setTitle("F")
			helpers.assert_eq(f.events[3], { "mine", "setTitle", "F" })
		end)
	end)

	helpers.it("deletes once and creates a new item afterwards", function()
		with_adapter(function(menu, f)
			helpers.assert_eq(menu.destroy(), true)
			helpers.assert_eq({ #f.created, f.events }, { 0, {} })
			menu.setTitle("E")
			helpers.assert_eq(menu.destroy(), true)
			helpers.assert_eq(menu.destroy(), true)
			helpers.assert_eq(f.events, { { "item1", "setTitle", "E" }, { "item1", "delete" } })
			menu.setTitle("F")
			helpers.assert_eq(f.events[3], { "item2", "setTitle", "F" })
		end)
	end)

	helpers.it("keeps the item when deletion fails or has no method", function()
		with_adapter(function(menu, f)
			menu.setTitle("E")
			local item = f.created[1]
			item.fail = { delete = "raise" }
			helpers.assert_eq(menu.destroy(), false)
			helpers.assert_eq(f.take(), {
				LOG .. "destroy(): hs.menubar delete failed; exact owner retained: delete broke" })
			item.delete = nil
			helpers.assert_eq(menu.destroy(), false)
			helpers.assert_eq(f.take(), { LOG .. "destroy(): owned hs.menubar has no delete method." })
			menu.setTitle("F")
			helpers.assert_eq(#f.created, 1)
		end)
	end)
end)

helpers.describe("tray menu adapter: adopt and destroy", function()
	helpers.it("keeps an item adopted while the old one was being deleted", function()
		with_adapter(function(menu, f)
			menu.setTitle("E")
			local mine = menubar_double("mine", f.events)
			local calls = 0
			f.created[1].delete = function()
				calls = calls + 1
				if calls == 1 then menu.adopt(mine) end
			end
			helpers.assert_eq(menu.destroy(), true)
			menu.setTitle("F")
			helpers.assert_eq(f.events[2], { "mine", "setTitle", "F" })
			helpers.assert_eq(#f.created, 1)
		end)
	end)
end)
