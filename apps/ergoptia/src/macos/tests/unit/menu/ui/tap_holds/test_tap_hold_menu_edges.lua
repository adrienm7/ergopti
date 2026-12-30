--- tests/unit/menu/ui/tap_holds/test_tap_hold_menu_edges.lua

--- ==============================================================================
--- MODULE: The Tap-Holds Menu At Its Edges
--- DESCRIPTION:
--- What the submenu does with less than it hopes for: no refresh callback, no
--- count, a malformed pair, a row that cannot be drawn, an answer that is no
--- answer. It loses that part alone, and reports only what went wrong.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.tap_hold_world")

local run = World.run

local HOLD = "menu.tapholds.tap_hold_title"
local COPY = "menu.tapholds.copy_tap_to_combo"
local KEY_DELAY = "menu.tapholds.key_tap_delay"

local PAIR = { id = "pair_one", from = { simultaneous = { { key_code = "left_shift" }, { key_code = "right_shift" } } } }

local function answers(value) return function() return value end end

--- The Tab key's own row.
local function tab_row(world) return assert(World.find(World.rows(world), "key_name.tab")) end

--- The row of the Tab key that asks for its delay.
local function key_delay(world) return assert(World.find(tab_row(world).menu, KEY_DELAY)) end

helpers.describe("the menu's log", function()
	helpers.it("is under the submenu's name", function()
		run(function(world)
			world.menu.set_feature_enabled(nil, true)
			helpers.assert_eq(World.log_name(world, "Tap-Holds switch is unavailable."), "menu.tap_holds")
		end)
	end)
end)

helpers.describe("a bulk command at its edges", function()
	helpers.it("counts zero when it ends at once without a count", function()
		run(function(world)
			world.native.copy_tap_actions_to_combos = function(done) done(true, "written") return true end
			World.find(World.combos(world), COPY).fn()
			helpers.assert_eq(World.lines(world, "success"), { "Tap → combo propagation done (0 combo(s) updated)." })
		end)
	end)

	helpers.it("needs no refresh callback, and gives its terminal as the only argument", function()
		run(function(world)
			world.ctx.updateMenu = nil
			local given
			world.native.copy_tap_actions_to_combos = function(...)
				given = table.pack(...)
				given[1](true, "written", 1)
				return true
			end
			helpers.assert_eq(World.find(World.combos(world), COPY).fn(), true)
			helpers.assert_eq(given.n, 1)
			helpers.assert_eq(World.lines(world, "error"), {})
		end)
	end)

	helpers.it("numbers the backups of one instant, so none overwrites another", function()
		run(function(world)
			local clock = hs.timer.absoluteTime
			hs.timer.absoluteTime = answers(77)
			local paths = {}
			world.native.apply_scope = function(operation) paths[#paths + 1] = operation.backup_path return true end
			local ok, err = pcall(function()
				World.find(World.rows(world), "common.clear_to_system").fn()
				World.find(World.rows(world), "common.clear_to_system").fn()
			end)
			hs.timer.absoluteTime = clock
			helpers.assert_eq({ ok, err }, { true })
			helpers.assert_eq(paths, { "/scratch/TapHoldConfigPath.tap_holds-77-1.bak",
				"/scratch/TapHoldConfigPath.tap_holds-77-2.bak" })
		end)
	end)
end)

helpers.describe("a delay at its edges", function()
	helpers.it("is written to the tenth of a second past the minute", function()
		run(function(world)
			world.formats[HOLD] = "Hold %s"
			world.values.tap_hold_timeout = 60500
			helpers.assert_eq(World.find(World.rows(world), "Hold ").title, "Hold 60,5 s")
		end)
	end)

	helpers.it("goes back to the module's own default on a blank answer", function()
		run(function(world)
			world.native.DEFAULT_TAP_HOLD_TIMEOUT_MS = 2000
			world.answer = ""
			World.find(World.rows(world), HOLD).fn()
			helpers.assert_eq(world.writes, { { "set_tap_hold_timeout", 2000 } })
		end)
	end)

	for name, row in pairs({ ["the global delay"] = function(world) return World.find(World.rows(world), HOLD) end,
		["a key's delay"] = key_delay }) do
		helpers.it("refuses a word typed for " .. name .. " with one alert, and tries nothing", function()
			run(function(world)
				world.answer = "soon"
				row(world).fn()
				helpers.assert_eq(#world.alerts, 1)
				helpers.assert_eq(world.writes, {})
				helpers.assert_eq(World.lines(world, "error"), {})
			end)
		end)
	end

	helpers.it("ignores a key dialog that answers without a text", function()
		run(function(world)
			world.answer = {}
			helpers.assert_eq(key_delay(world).fn(), false)
			helpers.assert_eq({ world.writes, world.alerts }, { {}, {} })
			helpers.assert_eq(World.lines(world, "error"), {})
		end)
	end)
end)

helpers.describe("the key and pair rows at their edges", function()
	helpers.it("read the shared key catalogue once", function()
		run(function(world)
			local FileHead = require("core.fs.engine.file_head")
			local read, reads = FileHead.read, 0
			FileHead.read = function(path, ...)
				if tostring(path):find("tap_hold/data/defaults.toml", 1, true) then reads = reads + 1 end
				return read(path, ...)
			end
			local ok, err = pcall(function()
				World.rows(world)
				world.menu._reset_picker_cache()
				World.rows(world)
			end)
			FileHead.read = read
			helpers.assert_eq({ ok, err }, { true })
			helpers.assert_eq(reads, 1)
		end)
	end)

	helpers.it("lose a key whose rows cannot be drawn, not the delays", function()
		run(function(world)
			local manifest = require("menu.engine.manifest_menu")
			local template_rows = manifest.template_rows
			manifest.template_rows = function(section, ...)
				if section == "tap_hold_key_rows" then return nil end
				return template_rows(section, ...)
			end
			local rows = World.rows(world)
			helpers.assert_nil(World.find(rows, "key_name.tab"))
			helpers.assert_true(World.find(rows, HOLD) ~= nil)
		end)
	end)

	helpers.it("pass over a pair without its first key", function()
		run(function(world)
			world.native.MOD_COMBOS = { { id = "headless", from = { simultaneous = { [2] = { key_code = "tab" } } } }, PAIR }
			helpers.assert_true(World.find(World.combos(world), "menu.shortcuts.key_combinations_hold_tap") ~= nil)
			helpers.assert_eq(World.lines(world, "error"), {
				"Modifier combo 'headless' begins on a key missing from [tap_hold.catalog] — it has no menu row." })
		end)
	end)

	helpers.it("follow the global delay with no key listed, and tell « ab, c » from « a, bc »", function()
		run(function(world)
			local function fingerprint() return world.menu._picker_fingerprint(world.native, true) end
			world.values.tap_action, world.values.hold_action = { tab = "ab" }, { tab = "c" }
			local before = fingerprint()
			world.values.tap_action, world.values.hold_action = { tab = "a" }, { tab = "bc" }
			helpers.assert_true(fingerprint() ~= before)
			world.native.TAP_HOLD_KEYS = {}
			before = fingerprint()
			world.values.tap_hold_timeout = 300
			helpers.assert_true(fingerprint() ~= before)
		end)
	end)

	helpers.it("are kept from before the menu opened while Karabiner is off", function()
		run(function(world)
			world.values.enabled = false
			world.menu.prime(world.ctx)
			World.rows(world)
			helpers.assert_eq(World.lines(world, "debug"),
				{ "Picker trees rebuilt (binding fingerprint changed).", "Picker trees served from cache.",
					"Picker trees served from cache." })
		end)
	end)

	helpers.it("refresh the menu after a pick in rows built before it opened", function()
		run(function(world)
			world.menu.prime(world.ctx)
			World.find(tab_row(world).menu, "tap_hold.picker.tap").fn()
			world.picked[1].confirm("cut")
			helpers.assert_eq(world.writes, { { "set_tap_action", "tab", "cut" } })
			helpers.assert_eq(world.refreshes, 1)
			helpers.assert_eq(World.lines(world, "error"), {})
		end)
	end)
end)

helpers.describe("the pair pickers", function()
	helpers.it("name the chord when it is offered what no chord runs", function()
		run(function(world)
			world.native.MOD_COMBOS = { PAIR }
			World.find(World.combos(world), "menu.shortcuts.key_combinations_chord").fn()
			helpers.assert_eq(world.picked[1].confirm("unknown"), false)
			helpers.assert_eq(World.lines(world, "error"),
				{ "The combo slot of 'pair_one' does not offer the picked action 'unknown'." })
		end)
	end)
end)

helpers.describe("the submenu's context", function()
	helpers.it("gives the headers the driver's own words", function()
		run(function(world)
			world.ctx.section_label = function(key) return "header of " .. key end
			helpers.assert_true(World.find(World.rows(world), "header of menu.tapholds.left_hand_tap_hold") ~= nil)
		end)
	end)

	helpers.it("draws no status dot while Ergopti is paused", function()
		run(function(world)
			world.native.lease_phase = answers("active")
			local running = world.menu.build(world.ctx).label
			world.ctx.paused = true
			local paused = world.menu.build(world.ctx).label
			helpers.assert_eq(running:sub(1, #paused), paused)
			helpers.assert_true(#running > #paused, "the running title carries its dot")
		end)
	end)

	helpers.it("watches the status only when the menu can be refreshed", function()
		run(function(world)
			local scheduler = require("core.events.timer_scheduler")
			local every, armed = scheduler.every, 0
			scheduler.every = function(...) armed = armed + 1 return every(...) end
			local ok, err = pcall(function()
				world.menu.build({ karabiner = world.native })
				helpers.assert_eq(armed, 0)
				world.menu.build(world.ctx)
				helpers.assert_eq(armed, 1)
			end)
			scheduler.every = every
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("logs which status it repaints from and to, the runtime beside it", function()
		run(function(world)
			world.native.lease_phase = answers("starting")
			world.menu.build(world.ctx)
			world.native.lease_phase = answers("active")
			world.menu._status_watch.check()
			helpers.assert_eq(world.refreshes, 1)
			local runtime = tostring(require("menu.engine.capabilities").read("remap_runtime"))
			helpers.assert_true(World.logged(world, "debug", ("Tap-Holds status changed from warming|%s to ready|%s: "
				.. "repainting its title."):format(runtime, runtime)))
		end)
	end)

	helpers.it("saves the switch of a facade that deploys on its own", function()
		run(function(world)
			world.native.regenerate = nil
			helpers.assert_eq(world.menu.set_feature_enabled(world.native, false, world.ctx.updateMenu), true)
			helpers.assert_eq(world.writes, { { "set_tap_holds_enabled", false } })
			helpers.assert_eq(World.lines(world, "error"), {})
		end)
	end)
end)

helpers.describe("the editor windows of the submenu", function()
	local EDITORS = {
		{ row = "menu.tapholds.home_row", module = "tap_hold.ui.home_row", label = "Home row modifiers" },
		{ row = "menu.tapholds.keyboards", module = "tap_hold.ui.keyboards_editor", label = "Keyboards editor" },
	}
	for _, editor in ipairs(EDITORS) do
		helpers.it("save " .. editor.label .. " through the menu's commit, and answer what it did", function()
			run(function(world)
				helpers.with_stub_scope({ editor.module }, function()
					local saved
					package.loaded[editor.module] = { open = function(remap, commit)
						helpers.assert_true(remap == world.native)
						saved = { commit(answers(true)), commit(answers(false)) }
						return "the window"
					end }
					helpers.assert_eq(World.find(World.rows(world), editor.row).fn(), "the window")
					helpers.assert_eq(saved, { true, false })
					helpers.assert_eq({ world.regenerations, world.refreshes }, { 1, 1 })
					helpers.assert_eq(World.lines(world, "error"), { editor.label .. " setting mutation failed: false." })
				end)
			end)
		end)
	end

	helpers.it("open the layer editor on the navigation layer, over the remap facade", function()
		run(function(world)
			helpers.with_stub_scope({ "layouts.ui.layout_manager" }, function()
				package.loaded["layouts.ui.layout_manager"] = { open_editor_on_nav = function(options)
					return options.karabiner == world.native and "the studio"
				end }
				helpers.assert_eq(World.find(World.rows(world), "menu.tapholds.edit_nav_layer").fn(), "the studio")
			end)
		end)
	end)
end)
