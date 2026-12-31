--- tests/unit/platform/system/test_tray_menu_adapter_calls_mut.lua

--- ==============================================================================
--- MODULE: TrayMenu adapter: the conversation with its indicator
--- DESCRIPTION:
--- test_tray_menu_adapter.lua covers what each call is for. These cases run the
--- adapter over doubles of every dependency and state the whole conversation:
--- each indicator call with its arguments, each log line and each counter, on
--- the accepted path and on every refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Trace = require("tests.support.menu.native_trace_mut")
local APP = require("core.text._generated.identifiers").product_names.app
local APP_ID = APP:lower()

local LOGOS = { active = "/shared/active.png", paused = "/shared/paused.png" }
local TIPS = {
	["accessibility.tray_tip"] = APP,
	["accessibility.tray_tip_paused"] = APP .. " (paused)",
	["accessibility.tray_tip_icon_missing"] = APP .. ", icon missing",
	["accessibility.tray_tip_paused_icon_missing"] = APP .. " (paused), icon missing",
}

local MISSING_LINE = "error [tray.adapters.menu] Tray icon file %s is missing; the themed 'dialog-warning' sign is"
	.. " drawn instead. Reinstall " .. APP .. "."

--- Runs a body over a fresh adapter whose world the body may change.
--- @param world table|nil { unavailable?, refuse_create?, refuse_menu?, refuse_icon?, refuse_window?, missing?,
---   no_root?, texts? }
--- @param body function Receives the adapter, the trace and the world.
local function with_adapter(world, body)
	world = world or {}
	world.texts = world.texts or TIPS
	world.missing = world.missing or {}
	local trace = Trace.new()
	local companion = { name = "companion" }
	Trace.with(package.loaded, {
		["core.logger.engine.shim"] = Trace.logger(trace),
		["core.logger.engine.perf_counters"] = Trace.perf(trace),
		["core.timing.engine.timings"] = Trace.timings({ ["adapters.tray_submenu_entries"] = 17 }),
		["core.fs.engine.paths"] = { shared_root = function() return "/shared" end },
		["core.i18n.engine.i18n"] = {
			has = function(key) return world.texts[key] ~= nil end,
			get = function(key) return assert(world.texts[key], "untranslated " .. key) end,
		},
		["tray.protocol"] = { resolve_tray_icon = function(root, paused)
			assert(root == "/shared", "the logo is looked for in the shared tree")
			if world.no_root then return "", nil end
			local logo = paused and LOGOS.paused or LOGOS.active
			if world.missing[logo] then return "", logo end
			return logo, nil
		end },
		["menu.engine.renderer"] = {
			with_reason_rows = function(items) return { name = "reasons(" .. #items .. ")" } end,
			fold_tall_menus = function(items, limit) return { name = "folded(" .. items.name .. ", " .. limit .. ")" } end,
		},
		["tray.adapters.appindicator"] = {
			is_available = function() return not world.unavailable end,
			create = function(...) trace.call("create", ...) return not world.refuse_create end,
			set_menu = function(...) trace.call("set_menu", ...) return not world.refuse_menu end,
			set_icon = function(...) trace.call("set_icon", ...) return not world.refuse_icon end,
			show_window = function(...) trace.call("show_window", ...) return not world.refuse_window end,
			pump = function(...) trace.call("pump", ...) return 0 end,
			destroy = function(...) trace.call("destroy", ...) end,
			wait_companion = function() return companion end,
		},
	}, function()
		Trace.without_new_globals(function()
			body(helpers.fresh_module("tray.adapters.menu"), trace, world, companion)
		end)
	end)
end

local CREATED = 'create("' .. APP_ID .. '", "/shared/active.png", "' .. APP .. '", "' .. APP .. '")'

--- The lines of one accepted setMenu on a live icon.
--- @param rows integer
--- @return table
local function menu_lines(rows)
	return { "perf.clock()", 'perf.count("tray.builds", nil)', "set_menu(folded(reasons(" .. rows .. "), 17))",
		"debug [tray.adapters.menu] Tray menu set (" .. rows .. " top-level row(s)).", 'perf.span("tray.build", 41)' }
end




-- ==============================================
-- ==============================================
-- ======= 1/ Bringing the icon up ==============
-- ==============================================
-- ==============================================

helpers.describe("tray menu adapter calls: the icon", function()

	helpers.it("(menu-adapter-calls) creates it once under its stable id", function()
		with_adapter(nil, function(tray, trace)
			helpers.assert_eq(tray.INDICATOR_ID, APP_ID)
			helpers.assert_eq(tray.MAX_SUBMENU_ENTRIES, 17)
			helpers.assert_nil(tray.getBackend())
			helpers.assert_eq(tray.start(), true)
			helpers.assert_eq(trace.take(), { CREATED })
			helpers.assert_eq(tray.getBackend(), "appindicator")
			helpers.assert_eq(tray.start(), true)
			helpers.assert_eq(trace.take(), {}, "a second start changes nothing")
		end)
	end)

	helpers.it("(menu-adapter-calls) an unavailable or refused icon is not live, and is tried again", function()
		with_adapter({ unavailable = true }, function(tray, trace, world)
			helpers.assert_eq(tray.start(), false)
			helpers.assert_nil(tray.getBackend())
			helpers.assert_eq(trace.take(), {})
			world.unavailable, world.refuse_create = false, true
			helpers.assert_eq(tray.start(), false)
			helpers.assert_nil(tray.getBackend())
			helpers.assert_eq(trace.take(), { CREATED })
			world.refuse_create = false
			helpers.assert_eq(tray.start(), true)
			helpers.assert_eq(trace.take(), { CREATED })
		end)
	end)

	helpers.it("(menu-adapter-calls) no icon means no pump, no wait companion and nothing to destroy", function()
		with_adapter(nil, function(tray, trace, _, companion)
			tray.pump()
			tray.destroy()
			helpers.assert_nil(tray.wait_companion())
			helpers.assert_eq(trace.take(), {})
			tray.start()
			trace.take()
			tray.pump()
			helpers.assert_eq(trace.take(), { "pump()" })
			helpers.assert_eq(tray.wait_companion(), companion)
		end)
	end)

	helpers.it("(menu-adapter-calls) destroy forgets the menu, the pause and the backend", function()
		with_adapter(nil, function(tray, trace)
			tray.setMenu({ { title = "Row" } })
			tray.setPaused(true)
			trace.take()
			tray.destroy()
			helpers.assert_eq(trace.take(), { "destroy()" })
			helpers.assert_nil(tray.getBackend())
			helpers.assert_eq(tray.getMenu(), {})
			helpers.assert_eq(tray.getIcon(), LOGOS.active)
			tray.destroy()
			helpers.assert_eq(trace.take(), {}, "a second destroy has nothing to remove")
			helpers.assert_eq(tray.start(), true)
			helpers.assert_eq(trace.take(), { CREATED })
		end)
	end)

	helpers.it("(menu-adapter-calls) the tooltip request is logged, not sent", function()
		with_adapter(nil, function(tray, trace)
			tray.setTooltip("85 WPM")
			tray.setTooltip(nil)
			helpers.assert_eq(trace.lines, {
				"debug [tray.adapters.menu] Tray tooltip requested (85 WPM) — the indicator shows its title only.",
				"debug [tray.adapters.menu] Tray tooltip requested (nil) — the indicator shows its title only.",
			})
		end)
	end)

end)




-- ==============================================
-- ==============================================
-- ======= 2/ The logo and description ==========
-- ==============================================
-- ==============================================

helpers.describe("tray menu adapter calls: the logo", function()

	helpers.it("(menu-adapter-calls) pausing sends the greyed logo once, resuming the other", function()
		with_adapter(nil, function(tray, trace)
			tray.start()
			trace.take()
			tray.setPaused(false)
			helpers.assert_eq(trace.take(), {}, "already running")
			tray.setPaused(true)
			helpers.assert_eq(trace.take(), { 'set_icon("/shared/paused.png", "' .. APP .. ' (paused)")',
				"debug [tray.adapters.menu] Tray icon shows the paused logo." })
			tray.setPaused(true)
			helpers.assert_eq(trace.take(), {}, "already paused")
			tray.setPaused("paused")
			helpers.assert_eq(trace.take(), { 'set_icon("/shared/active.png", "' .. APP .. '")',
				"debug [tray.adapters.menu] Tray icon shows the active logo." }, "only a plain true pauses")
		end)
	end)

	helpers.it("(menu-adapter-calls) a pause before the icon exists is drawn when it comes up", function()
		with_adapter(nil, function(tray, trace)
			tray.setPaused(true)
			helpers.assert_eq(trace.take(), {})
			helpers.assert_eq(tray.getIcon(), LOGOS.paused)
			tray.start()
			helpers.assert_eq(trace.take(), { 'create("' .. APP_ID .. '", "/shared/paused.png", "' .. APP .. '", "' .. APP .. ' (paused)")' })
		end)
	end)

	helpers.it("(menu-adapter-calls) a missing logo is logged once per file and said in the description", function()
		with_adapter({ missing = { [LOGOS.active] = true, [LOGOS.paused] = true } }, function(tray, trace, world)
			tray.start()
			helpers.assert_eq(trace.take(), { MISSING_LINE:format(LOGOS.active),
				'create("' .. APP_ID .. '", "dialog-warning", "' .. APP .. '", "' .. APP .. ', icon missing")' })
			tray.setPaused(true)
			helpers.assert_eq(trace.take(), { MISSING_LINE:format(LOGOS.paused),
				'set_icon("dialog-warning", "' .. APP .. ' (paused), icon missing")',
				"debug [tray.adapters.menu] Tray icon shows the paused logo." })
			tray.setPaused(false)
			helpers.assert_eq(trace.take(), { 'set_icon("dialog-warning", "' .. APP .. ', icon missing")',
				"debug [tray.adapters.menu] Tray icon shows the active logo." }, "each file is logged once")
			helpers.assert_eq(tray.getIcon(), "dialog-warning")
			world.missing = {}
			tray.setPaused(true)
			helpers.assert_eq(trace.take()[1], 'set_icon("/shared/paused.png", "' .. APP .. ' (paused)")', "a restored file is drawn")
		end)
	end)

	helpers.it("(menu-adapter-calls) no shared tree at all is said as such", function()
		with_adapter({ no_root = true }, function(tray, trace)
			helpers.assert_eq(tray.getIcon(), "dialog-warning")
			helpers.assert_eq(trace.lines, { MISSING_LINE:format("(no shared tree)") })
		end)
	end)

	helpers.it("(menu-adapter-calls) an unloaded catalogue gives no description, filled by a later menu", function()
		with_adapter({ texts = {} }, function(tray, trace, world)
			tray.setMenu({})
			helpers.assert_eq(trace.lines[3], 'create("' .. APP_ID .. '", "/shared/active.png", "' .. APP .. '", "")')
			trace.take()
			tray.setMenu({})
			helpers.assert_eq(trace.take(), menu_lines(0), "nothing to relabel yet")
			world.texts = TIPS
			tray.setMenu({})
			local expected = menu_lines(0)
			table.insert(expected, 4, 'set_icon("/shared/active.png", "' .. APP .. '")')
			helpers.assert_eq(trace.take(), expected)
			tray.setMenu({})
			helpers.assert_eq(trace.take(), menu_lines(0), "relabelled once")
		end)
	end)

end)




-- ==============================================
-- ==============================================
-- ======= 3/ An explicit image =================
-- ==============================================
-- ==============================================

helpers.describe("tray menu adapter calls: setIcon", function()

	helpers.it("(menu-adapter-calls) draws an existing file and closes the one it checked", function()
		with_adapter(nil, function(tray, trace, world)
			local open = Trace.opener(trace, { ["/icons/own.png"] = Trace.file(trace, "PNG") })
			Trace.with(io, { open = open }, function()
				helpers.assert_eq(tray.setIcon({ image = "/icons/own.png" }), true)
				helpers.assert_eq(trace.take(), { 'io.open("/icons/own.png", "r")', "file:close()", CREATED,
					'set_icon("/icons/own.png", "' .. APP .. '")' })
				world.refuse_icon = true
				helpers.assert_eq(tray.setIcon({ image = "/icons/own.png" }), false, "the indicator's refusal is passed on")
			end)
		end)
	end)

	helpers.it("(menu-adapter-calls) its description counts as sent", function()
		with_adapter({ texts = {} }, function(tray, trace, world)
			tray.start()
			world.texts = TIPS
			local open = Trace.opener(trace, { ["/icons/own.png"] = Trace.file(trace, "PNG") })
			Trace.with(io, { open = open }, function() tray.setIcon({ image = "/icons/own.png" }) end)
			trace.take()
			tray.setMenu({})
			helpers.assert_eq(trace.take(), menu_lines(0), "the explicit image is not replaced to say it again")
		end)
	end)

	helpers.it("(menu-adapter-calls) refuses what names no file", function()
		with_adapter(nil, function(tray, trace)
			local refused = "error [tray.adapters.menu] setIcon() refused: it takes an option map whose image names a file, not "
			for _, given in ipairs({ "paused", 7 }) do
				helpers.assert_eq(tray.setIcon(given), false)
				helpers.assert_eq(trace.take(), { refused .. given .. "." })
			end
			for _, image in ipairs({ "", 7 }) do
				local opts = { image = image }
				helpers.assert_eq(tray.setIcon(opts), false)
				helpers.assert_eq(trace.take(), { refused .. tostring(opts) .. "." })
			end
			local open = Trace.opener(trace, { ["/icons/gone.png"] = "No such file" })
			Trace.with(io, { open = open }, function()
				helpers.assert_eq(tray.setIcon({ image = "/icons/gone.png" }), false)
			end)
			helpers.assert_eq(trace.take(), { 'io.open("/icons/gone.png", "r")',
				"error [tray.adapters.menu] setIcon() refused: the tray icon file '/icons/gone.png' is missing." })
		end)
	end)

	helpers.it("(menu-adapter-calls) without a tray an existing file is not drawn", function()
		with_adapter({ unavailable = true }, function(tray, trace)
			local open = Trace.opener(trace, { ["/icons/own.png"] = Trace.file(trace, "PNG") })
			Trace.with(io, { open = open }, function()
				helpers.assert_eq(tray.setIcon({ image = "/icons/own.png" }), false)
			end)
			helpers.assert_eq(trace.take(), { 'io.open("/icons/own.png", "r")', "file:close()" })
		end)
	end)

end)




-- ==============================================
-- ==============================================
-- ======= 4/ The menu and the window ===========
-- ==============================================
-- ==============================================

helpers.describe("tray menu adapter calls: the menu", function()

	helpers.it("(menu-adapter-calls) counts, times and draws the prepared tree", function()
		with_adapter(nil, function(tray, trace)
			local rows = { { title = "One" }, { title = "Two" } }
			helpers.assert_eq(tray.setMenu(rows), true)
			local expected = menu_lines(2)
			table.insert(expected, 3, CREATED)
			helpers.assert_eq(trace.take(), expected)
			helpers.assert_true(tray.getMenu() == rows, "the caller's own tree is kept")
			helpers.assert_eq(tray.setMenu("rows"), true)
			helpers.assert_eq(trace.take(), menu_lines(0))
			helpers.assert_eq(tray.getMenu(), {})
		end)
	end)

	helpers.it("(menu-adapter-calls) a refused menu is not reported as set, nor relabelled", function()
		with_adapter({ refuse_menu = true, texts = {} }, function(tray, trace, world)
			tray.start()
			world.texts = TIPS
			trace.take()
			helpers.assert_eq(tray.setMenu({ { title = "One" } }), false)
			helpers.assert_eq(trace.take(), { "perf.clock()", 'perf.count("tray.builds", nil)',
				"set_menu(folded(reasons(1), 17))", 'perf.span("tray.build", 41)' })
		end)
	end)

	helpers.it("(menu-adapter-calls) a menu without a tray is kept and said", function()
		with_adapter({ unavailable = true }, function(tray, trace)
			local rows = { { title = "One" } }
			helpers.assert_eq(tray.setMenu(rows), false)
			helpers.assert_eq(trace.take(), { "perf.clock()", 'perf.count("tray.builds", nil)',
				"debug [tray.adapters.menu] setMenu() before an icon exists — kept for when one does.",
				'perf.span("tray.build", 41)' })
			helpers.assert_true(tray.getMenu() == rows)
		end)
	end)

	helpers.it("(menu-adapter-calls) the fallback menu separates its groups and ends on Quit", function()
		with_adapter(nil, function(tray)
			local function quit() end
			local function first() end
			local function second() end
			local function third() end
			tray.setFallbackMenu(APP .. " 4", "Quit", quit, {
				{ { label = "Logs", fn = first }, { label = "Help", fn = second } },
				{ { label = "Retry", fn = third } },
			})
			helpers.assert_eq(tray.getMenu(), {
				{ title = APP .. " 4", disabled = true },
				{ title = "Logs", fn = first },
				{ title = "Help", fn = second },
				{ separator = true },
				{ title = "Retry", fn = third },
				{ separator = true },
				{ title = "Quit", fn = quit },
			})
			tray.setFallbackMenu(APP .. " 4", "Quit", quit, { { { label = "Logs", fn = first } } })
			helpers.assert_eq(tray.getMenu(), { { title = APP .. " 4", disabled = true }, { title = "Logs", fn = first },
				{ separator = true }, { title = "Quit", fn = quit } }, "one group is parted from Quit too")
			for _, groups in ipairs({ false, {} }) do
				tray.setFallbackMenu(APP .. " 4", "Quit", quit, groups or nil)
				helpers.assert_eq(tray.getMenu(), { { title = APP .. " 4", disabled = true }, { title = "Quit", fn = quit } })
			end
		end)
	end)

	helpers.it("(menu-adapter-calls) the status window needs an icon and passes the refusal on", function()
		with_adapter({ unavailable = true }, function(tray, trace, world)
			helpers.assert_eq(tray.showStatusWindow("Keyboard", "Log in again"), false)
			helpers.assert_eq(trace.take(), {})
			world.unavailable = false
			helpers.assert_eq(tray.showStatusWindow("Keyboard", "Log in again"), true)
			helpers.assert_eq(trace.take(), { CREATED, 'show_window("Keyboard", "Log in again")' })
			world.refuse_window = true
			helpers.assert_eq(tray.showStatusWindow("Keyboard", "Log in again"), false)
		end)
	end)

end)
