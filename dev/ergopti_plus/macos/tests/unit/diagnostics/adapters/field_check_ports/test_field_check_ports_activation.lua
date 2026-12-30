--- tests/unit/diagnostics/adapters/field_check_ports/test_field_check_ports_activation.lua

--- ==============================================================================
--- MODULE: Field Check Ports Owned Activation (macOS)
--- DESCRIPTION:
--- The activation port of diagnostics/adapters/field_check_ports.lua: selection,
--- pause and resume, fetch, install and driver judgement.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_check_ports_fixture")
local swapped = require("tests.support.diagnostics.swapped_fields")

local with_ports = Fixture.with_ports

--- @param remap table
--- @param extra table|nil
--- @param body function fn(port, world)
local function activation(remap, extra, body)
	local fakes = { ["keyboard.engine"] = remap }
	for name, fake in pairs(extra or {}) do fakes[name] = fake end
	with_ports(fakes, function(module, world) body(module.new().owned_activation, world) end)
end





-- ===================================
-- ===================================
-- ======= 1/ Owned Activation =======
-- ===================================
-- ===================================

helpers.describe("field check ports: owned activation", function()
	helpers.it("reads the selection, the owner state and the install reasons", function()
		local owner = { status = function() return { state = "ready", reason = "none" } end }
		activation({ owned_runtime_selected = function() return true end, _owned = { owner = owner },
			OWNED_INSTALL_REASONS = { a = true } }, nil, function(port)
			helpers.assert_eq(port.selected(), true)
			helpers.assert_eq(port.owner_state(), "ready")
			helpers.assert_eq(port.owner_reason(), "none")
			helpers.assert_eq(port.install_reasons(), { a = true })
		end)
		activation({ owned_runtime_selected = function() return "yes" end, _owned = {} }, nil, function(port)
			helpers.assert_eq(port.selected(), false)
			helpers.assert_eq(port.owner_state(), "unbound")
			helpers.assert_nil(port.owner_reason())
		end)
		activation({}, nil, function(port)
			helpers.assert_eq(port.selected(), false)
			helpers.assert_eq(port.owner_state(), "unbound")
		end)
	end)

	helpers.it("pauses and resumes through the script control, as the pause key does", function()
		local log = {}
		activation({}, { ["shortcuts.engine.script_control"] = {
			is_paused = function() return log.paused end,
			pause_all = function() log[#log + 1] = "pause"; return "paused!" end,
			resume_all = function() log[#log + 1] = "resume"; return "resumed!" end,
		} }, function(port)
			log.paused = "yes"
			helpers.assert_eq(port.paused(), false)
			log.paused = true
			helpers.assert_eq(port.paused(), true)
			helpers.assert_eq(port.pause(), "paused!")
			helpers.assert_eq(port.resume(), "resumed!")
			helpers.assert_eq({ log[1], log[2] }, { "pause", "resume" })
		end)
	end)
end)

helpers.describe("field check ports: owned driver", function()
	helpers.it("forwards the fetch, the detection and the marker", function()
		activation({}, {
			["diagnostics.adapters.runtime_owner_ports"] = {
				fetch_artifact = function(cb) cb(true, "payload") end,
				marker = function() return { get = function() return "marked" end } end },
			["keyboard.adapters.karabiner.coexistence"] = { new = function()
				return { detect = function(cb) cb(2) end } end },
		}, function(port)
			local got = {}
			port.fetch(function(ok, payload) got.fetch = { ok, payload } end)
			port.other_active(function(count_active) got.active = count_active end)
			helpers.assert_eq(got, { fetch = { true, "payload" }, active = 2 })
			helpers.assert_eq(port.marker(), "marked")
		end)
	end)

	helpers.it("reports an install the engine does not offer", function()
		local offered = {}
		activation({ install_owned_runtime = function(cb) offered.callback = cb; return true end }, nil, function(port)
			local answers = {}
			local callback = function(...) answers[#answers + 1] = { ... } end
			port.install(callback)
			helpers.assert_true(rawequal(offered.callback, callback))
			helpers.assert_eq(#answers, 0)
		end)
		activation({ install_owned_runtime = function() return nil end }, nil, function(port)
			local answers = {}
			port.install(function(ok, reason) answers[#answers + 1] = { ok, reason } end)
			helpers.assert_eq(answers, { { false, "install_not_offered" } })
		end)
	end)

	helpers.it("judges the driver from the listing against the pinned version", function()
		local function driver(code, version, ok)
			local answer, seen = "never", {}
			activation({}, {
				["diagnostics.adapters.runtime_owner_ports"] = { virtual_hid_extension_version = function() return version end },
				["keyboard.adapters.runtime.vhid"] = {
					parse = function(output) seen.output = output; return "parsed" end,
					assess = function(report, wanted) seen.assess = { report, wanted }; return { ok = ok } end },
			}, function(port, world)
				port.driver_active(function(value) answer = value end)
				seen.spawn = world.spawns[1]
				seen.deadline = world.timers[1].seconds
				world.spawns[1].done(code, "listing", "")
			end)
			return answer, seen
		end
		local answer, seen = driver(0, "1.8.0", true)
		helpers.assert_eq(answer, true)
		helpers.assert_eq(seen.spawn.executable, "/usr/bin/systemextensionsctl")
		helpers.assert_eq(seen.spawn.args, { "list" })
		helpers.assert_eq(seen.deadline, 5)
		helpers.assert_eq(seen.output, "listing")
		helpers.assert_eq(seen.assess, { "parsed", "1.8.0" })
		helpers.assert_eq((driver(0, "1.8.0", "maybe")), false)
		helpers.assert_nil((driver(1, "1.8.0", true)))
		helpers.assert_nil((driver(0, nil, true)))
	end)

	helpers.it("opens the extension settings pane", function()
		local opened
		activation({}, { ["keyboard.adapters.karabiner.ke_paths"] = { EXTENSIONS_SETTINGS_URL = "x-settings:ext" } },
			function(port)
				swapped(hs, { urlevent = { openURL = function(url) opened = url; return "opened" end } }, function()
					helpers.assert_eq(port.open_driver_pane(), "opened")
				end)
				helpers.assert_eq(opened, "x-settings:ext")
			end)
	end)
end)
