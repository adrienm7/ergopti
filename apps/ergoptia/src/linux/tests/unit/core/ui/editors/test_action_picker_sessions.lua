--- tests/unit/core/ui/editors/test_action_picker_sessions.lua

--- ==============================================================================
--- MODULE: Action Picker Sessions (Linux)
--- DESCRIPTION:
--- One picker serves one binding at a time: opening it again replaces the
--- previous session once its window is hidden, a window that cannot open or
--- close is reported and leaves no half session, and a window the user closes
--- is a cancel, never a pick.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.unit.core.ui.editors.action_picker_window").with_picker

local MANAGER = "core.ui.ui.webview_manager"

helpers.describe("action picker opening (Linux)", function()
	helpers.it("opens one window and keeps the session of its binding", function()
		with_picker(function(bridge, fixture)
			helpers.assert_eq(bridge.is_open(), false)
			helpers.assert_eq(fixture.open("First"), true)
			helpers.assert_eq(#fixture.shows, 1)
			helpers.assert_eq(fixture.shows[1].app, "action_picker")
			helpers.assert_eq(bridge.is_open(), true)
			helpers.assert_eq(bridge.pending_opts.title, "First")
			helpers.assert_eq(fixture.logged("info bridge.action_picker Action picker session 1 opened."), 1)
			fixture.open("Second")
			helpers.assert_eq(fixture.logged("info bridge.action_picker Action picker session 2 opened."), 1)
		end)
	end)

	helpers.it("opens with every default when the opener gives no options", function()
		with_picker(function(bridge)
			helpers.assert_true(bridge.open("a text", function() end))
			helpers.assert_eq(bridge.pending_opts, {})
		end)
	end)

	helpers.it("refuses a binding that cannot receive the pick", function()
		with_picker(function(bridge, fixture)
			helpers.assert_eq(bridge.open({ items = {} }, "not a function"), false)
			helpers.assert_eq({ #fixture.shows, bridge.is_open() }, { 0, false })
			helpers.assert_eq(fixture.logged("error bridge.action_picker Action picker requires a confirmation callback."), 1)
		end)
	end)

	for name, break_manager in pairs({
		["cannot show"] = function(manager) manager.show = nil end,
		["cannot hide"] = function(manager) manager.hide = nil end,
		["cannot load"] = function()
			package.loaded[MANAGER] = nil
			package.preload[MANAGER] = function() error("no such module") end
		end,
	}) do
		helpers.it("does not open under a window manager that " .. name, function()
			with_picker(function(bridge, fixture)
				break_manager(fixture.manager)
				helpers.assert_eq(fixture.open("First"), false)
				helpers.assert_eq({ #fixture.shows, bridge.is_open() }, { 0, false })
				helpers.assert_eq(fixture.logged("error bridge.action_picker Action picker cannot open: webview manager is unavailable."), 1)
			end)
		end)
	end

	for name, answer in pairs({ ["a refusal"] = false, ["no answer"] = 0 }) do
		helpers.it("keeps no session when the window opens with " .. name, function()
			with_picker(function(bridge, fixture)
				fixture.manager.show = function() if answer == false then return false end end
				helpers.assert_eq(fixture.open("First"), false)
				helpers.assert_eq(bridge.is_open(), false)
				helpers.assert_eq(bridge.pending_opts, nil)
				helpers.assert_eq(fixture.owners[1].retired, 1)
				helpers.assert_eq(fixture.logged("error bridge.action_picker Action picker native window could not be opened."), 1)
			end)
		end)
	end
end)

helpers.describe("action picker program discovery (Linux)", function()
	helpers.it("offers no program while they are still being discovered", function()
		with_picker(function(bridge, fixture)
			local providers, early = package.loaded["core.process.adapters.program_providers"], nil
			local create = providers.create
			providers.create = function()
				early = bridge.build_init_payload({ items = {} }).programProviders
				return create()
			end
			helpers.assert_true(fixture.open("First"))
			helpers.assert_eq(early, { unavailable = true })
		end)
	end)

	helpers.it("still opens without the program discovery", function()
		with_picker(function(bridge, fixture)
			helpers.assert_true(fixture.open("First"))
			helpers.assert_eq(bridge.build_init_payload({ items = {} }).programProviders, { unavailable = true })
		end, { ["core.process.adapters.program_providers"] = false })
	end)
end)

helpers.describe("action picker replaced by another binding (Linux)", function()
	helpers.it("hides the window it shows and retires the previous discovery", function()
		with_picker(function(_, fixture)
			local cancelled = 0
			fixture.open("First", nil, function() cancelled = cancelled + 1 end)
			helpers.assert_true(fixture.open("Second"))
			helpers.assert_eq(fixture.hides, { "action_picker" })
			helpers.assert_eq({ fixture.owners[1].retired, fixture.owners[2].retired }, { 1, 0 })
			fixture.post({ action = "confirm", id = "copy" })
			helpers.assert_eq({ #fixture.picks, fixture.picks[1].name, cancelled }, { 1, "Second", 0 })
		end)
	end)

	for name, change in pairs({
		["is no longer shown"] = function(fixture) fixture.visible = false end,
		["cannot be asked about"] = function(fixture) fixture.manager.is_visible = nil end,
	}) do
		helpers.it("needs no hide when the previous window " .. name, function()
			with_picker(function(_, fixture)
				fixture.open("First")
				change(fixture)
				helpers.assert_true(fixture.open("Second"))
				helpers.assert_eq(fixture.hides, {})
				helpers.assert_eq(fixture.owners[1].retired, 1)
			end)
		end)
	end

	helpers.it("keeps the previous session when its window cannot be hidden", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			fixture.manager.hide = function() end
			helpers.assert_eq(fixture.open("Second"), false)
			helpers.assert_eq(fixture.logged("error bridge.action_picker Action picker replacement refused; prior session retained."), 1)
			helpers.assert_eq(bridge.pending_opts.title, "First")
			helpers.assert_eq({ #fixture.shows, #fixture.owners, fixture.owners[1].retired }, { 1, 1, 0 })
			-- The refusal is over: a close from the title bar is a cancel again.
			bridge.on_window_closed(1)
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("does not cancel the previous binding for the hide it asked itself", function()
		with_picker(function(bridge, fixture)
			local cancelled = 0
			fixture.open("First", nil, function() cancelled = cancelled + 1 end)
			local hide = fixture.manager.hide
			fixture.manager.hide = function(app)
				bridge.on_window_closed(1)
				return hide(app)
			end
			helpers.assert_true(fixture.open("Second"))
			helpers.assert_eq({ cancelled, fixture.owners[1].retired }, { 0, 1 })
		end)
	end)
end)

--- Opens « Later » once, while another call is under way.
local function once(fixture, original)
	local opened = false
	return function(...)
		if not opened then
			opened = true
			helpers.assert_true(fixture.open("Later"))
		end
		return original(...)
	end
end

helpers.describe("action picker overtaken by a later one (Linux)", function()
	for name, reenter in pairs({
		["asks whether the previous window shows"] = function(fixture)
			fixture.manager.is_visible = once(fixture, function() return false end)
		end,
		["hides the previous window"] = function(fixture)
			local hide = fixture.manager.hide
			fixture.manager.hide = function(app)
				fixture.manager.hide = hide
				hide(app)
				return fixture.open("Later")
			end
		end,
		["retires the previous discovery"] = function(fixture)
			fixture.owners[1].invalidate = once(fixture, function() return true end)
		end,
	}) do
		helpers.it("yields to a picker opened while it " .. name, function()
			with_picker(function(bridge, fixture)
				fixture.open("First")
				reenter(fixture)
				helpers.assert_eq(fixture.open("Second"), false)
				helpers.assert_eq(bridge.pending_opts.title, "Later")
				helpers.assert_eq(#fixture.shows, 2)
				fixture.post({ action = "confirm", id = "copy" })
				helpers.assert_eq(fixture.picks[1].name, "Later")
			end)
		end)
	end

	helpers.it("leaves alone the window of a picker opened while it asks whether the previous one shows", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			fixture.manager.is_visible = once(fixture, function() return true end)
			helpers.assert_eq(fixture.open("Second"), false)
			helpers.assert_eq({ #fixture.hides, fixture.visible, bridge.pending_opts.title }, { 1, true, "Later" })
		end)
	end)
end)

helpers.describe("action picker overtaken while it opens (Linux)", function()
	helpers.it("keeps a picker opened while the discovery of a window that did not open retires", function()
		with_picker(function(bridge, fixture)
			local show = fixture.manager.show
			fixture.manager.show = function()
				fixture.manager.show = show
				fixture.owners[1].invalidate = once(fixture, function() return true end)
				return false
			end
			helpers.assert_eq(fixture.open("First"), false)
			helpers.assert_eq({ bridge.is_open(), bridge.pending_opts and bridge.pending_opts.title }, { true, "Later" })
		end)
	end)

	helpers.it("yields to a picker opened while it discovers the programs", function()
		with_picker(function(bridge, fixture)
			local providers = package.loaded["core.process.adapters.program_providers"]
			local own = nil
			local create = providers.create
			providers.create = function()
				own = create()
				providers.create = create
				helpers.assert_true(fixture.open("Later"))
				return own
			end
			helpers.assert_eq(fixture.open("First"), false)
			helpers.assert_eq(bridge.pending_opts.title, "Later")
			helpers.assert_eq({ #fixture.shows, own.retired }, { 1, 1 })
		end)
	end)

	helpers.it("retires its own discovery when another picker opened during its show", function()
		with_picker(function(bridge, fixture)
			local show = fixture.manager.show
			fixture.manager.show = function(app)
				fixture.manager.show = show
				show(app)
				helpers.assert_true(fixture.open("Later"))
				return true
			end
			helpers.assert_eq(fixture.open("First"), false)
			helpers.assert_eq(bridge.pending_opts.title, "Later")
			helpers.assert_eq({ fixture.owners[1].retired, fixture.owners[2].retired }, { 1, 0 })
		end)
	end)
end)

helpers.describe("action picker closed from its title bar (Linux)", function()
	helpers.it("cancels the binding and retires its discovery", function()
		with_picker(function(bridge, fixture)
			local cancelled = {}
			fixture.open("First", nil, function(state) cancelled[#cancelled + 1] = tostring(state) end)
			fixture.visible = false
			bridge.on_window_closed(1)
			helpers.assert_eq({ cancelled, fixture.logged("error") }, { { "nil" }, 0 })
			helpers.assert_eq({ bridge.is_open(), bridge.pending_opts == nil, fixture.owners[1].retired }, { false, true, 1 })
			helpers.assert_eq(fixture.logged("info bridge.action_picker Action picker session 1 closed by its window."), 1)
			bridge.on_window_closed(1)
			helpers.assert_eq(#cancelled, 1)
		end)
	end)

	helpers.it("closes without a word when the binding asked for no cancel", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			bridge.on_window_closed(1)
			helpers.assert_eq({ bridge.is_open(), fixture.logged("error") }, { false, 0 })
		end)
	end)

	helpers.it("withholds the detail of a cancel that raises, and still closes", function()
		with_picker(function(bridge, fixture)
			fixture.open("First", nil, function() error("private detail") end)
			bridge.on_window_closed(1)
			helpers.assert_eq(bridge.is_open(), false)
			helpers.assert_eq(fixture.logged("error bridge.action_picker Action picker cancel callback failed; details withheld."), 1)
			helpers.assert_eq(fixture.logged("private detail"), 0)
		end)
	end)

	helpers.it("takes no pick from the closed page while the binding is told", function()
		with_picker(function(bridge, fixture)
			fixture.open("First", nil, function() fixture.post({ action = "confirm", id = "copy" }) end)
			bridge.on_window_closed(1)
			helpers.assert_eq(#fixture.picks, 0)
		end)
	end)

	helpers.it("does not cancel a pick already accepted", function()
		with_picker(function(bridge, fixture)
			local cancelled = 0
			fixture.open("First", nil, function() cancelled = cancelled + 1 end)
			fixture.manager.hide = function() return false end
			fixture.post({ action = "confirm", id = "copy" })
			helpers.assert_true(bridge.is_open(), "the refused close keeps the session")
			bridge.on_window_closed(1)
			helpers.assert_eq({ #fixture.picks, cancelled, bridge.is_open() }, { 1, 0, false })
		end)
	end)

	helpers.it("keeps the picker a cancel opens", function()
		with_picker(function(bridge, fixture)
			fixture.open("First", nil, function() fixture.open("Next") end)
			fixture.visible = false
			bridge.on_window_closed(1)
			helpers.assert_eq(bridge.is_open(), true)
			helpers.assert_eq(bridge.pending_opts.title, "Next")
		end)
	end)

	for name, epoch_of in pairs({
		["cannot tell its page"] = false,
		["raises when asked"] = function() error("no window table") end,
		["names its page by a text"] = function() return "1" end,
	}) do
		helpers.it("ignores a close notice when the manager " .. name, function()
			with_picker(function(bridge, fixture)
				fixture.manager.current_epoch = epoch_of or nil
				helpers.assert_true(fixture.open("First"))
				for _, epoch in ipairs({ 1, "1", "no window table" }) do bridge.on_window_closed(epoch) end
				bridge.on_window_closed(nil)
				helpers.assert_eq(bridge.is_open(), true)
			end)
		end)
	end
end)
