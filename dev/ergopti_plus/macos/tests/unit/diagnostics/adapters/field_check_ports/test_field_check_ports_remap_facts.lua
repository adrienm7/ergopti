--- tests/unit/diagnostics/adapters/field_check_ports/test_field_check_ports_remap_facts.lua

--- ==============================================================================
--- MODULE: Field Check Ports Remap Facts (macOS)
--- DESCRIPTION:
--- The facts diagnostics/adapters/field_check_ports.lua reads from the remap
--- engine: phase and admission, tap-hold thresholds and tap-copy eligibility.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_check_ports_fixture")

local with_ports = Fixture.with_ports





-- ===============================
-- ===============================
-- ======= 1/ Driver Facts =======
-- ===============================
-- ===============================

--- Fakes for the facts read from the remap engine.
--- @param remap table Fake keyboard.engine.
--- @param runtime string "owned" or "shared".
--- @param extra table|nil More fakes.
--- @return table fakes
local function remap_fakes(remap, runtime, extra)
	local fakes = {
		["keyboard.engine"] = remap,
		["keyboard.adapters.karabiner.ke_paths"] = { RUNTIME_OWNED = "owned",
			selected_runtime = function() return runtime end,
			config_file_for = function(which) return "~/karabiner-" .. which .. ".json" end },
		["keyboard.adapters.karabiner.lease_controller"] = {
			status = function() return "leased", "extra" end,
			guardian_registration_note = function() return "developer_adhoc_reset", "ok" end,
		},
		["keyboard.adapters.karabiner.lease_contract"] = { MANAGED_TAG_LABEL = "managed-tag" },
	}
	for name, fake in pairs(extra or {}) do fakes[name] = fake end
	return fakes
end

helpers.describe("field check ports: remap facts", function()
	local function remap(status)
		return { get_enabled = function() return true end, guardian_state = function() return "armed" end,
			owned_runtime_status = function() return status end }
	end

	helpers.it("reads the phase, the guardian and no admission for the shared runtime", function()
		with_ports(remap_fakes(remap({ state = "ready" }), "shared"), function(module)
			helpers.assert_eq(module.new().remap_facts(), { enabled = true, phase = "leased", guardian = "armed" })
		end)
	end)

	helpers.it("admits the owned runtime only when its owner reports ready", function()
		for state, expected in pairs({ ready = true, starting = false }) do
			with_ports(remap_fakes(remap({ state = state }), "owned"), function(module)
				helpers.assert_eq(module.new().remap_facts().owned_admitted, expected)
			end)
		end
		with_ports(remap_fakes(remap(nil), "owned"), function(module)
			helpers.assert_eq(module.new().remap_facts().owned_admitted, false)
		end)
	end)

	helpers.it("reports an unknown phase when the lease cannot say", function()
		for _, status in ipairs({ function() error("no lease") end, function() return 5 end }) do
			with_ports(remap_fakes(remap(nil), "shared", {
				["keyboard.adapters.karabiner.lease_controller"] = { status = status },
			}), function(module)
				helpers.assert_eq(module.new().remap_facts().phase, "unknown")
			end)
		end
	end)

	helpers.it("reads the guardian registration note, or nothing when it fails", function()
		with_ports(remap_fakes(remap(nil), "shared"), function(module)
			local note, status = module.new().guardian_registration_note()
			helpers.assert_eq(note, "developer_adhoc_reset")
			helpers.assert_eq(status, "ok")
		end)
		with_ports(remap_fakes(remap(nil), "shared", {
			["keyboard.adapters.karabiner.lease_controller"] = {
				guardian_registration_note = function() error("boom") end },
		}), function(module)
			local note, status = module.new().guardian_registration_note()
			helpers.assert_nil(note)
			helpers.assert_nil(status)
		end)
	end)
end)

--- Runs the thresholds port.
--- @param spec table { runtime, status, exists, text, decoded, deployed, enabled }.
--- @return table facts, table seen
local function thresholds(spec)
	local seen = {}
	local remap = {
		get_enabled = function() return spec.enabled end,
		get_tap_hold_timeout = function() return 200 end,
		get_tap_timeout = function(id) return ({ a = 150, b = 0, c = nil, d = 300 })[id] end,
		owned_runtime_status = function() return spec.status end,
		TAP_HOLD_KEYS = { { id = "a", from = { key_code = "kc_a" } }, { id = "b", from = { key_code = "kc_b" } },
			{ id = "c", from = { key_code = "kc_c" } }, { id = "d", from = { key_code = "kc_d" } },
			{ id = "e", from = "no table" }, { id = "f", from = { key_code = 7 } } },
	}
	local facts
	with_ports(remap_fakes(remap, spec.runtime or "shared", {
		["keyboard.engine.runtime.generator"] = { last_tap_timeouts = function() return spec.deployed end },
		["core.fs.adapters.file_system"] = {
			expand_path = function(path) seen.expanded = path; return "/expanded" end,
			exists = function(path) seen.exists = path; return spec.exists end,
			read = function(path) seen.read = path; return spec.text end,
		},
		["core.fs.adapters.json_codec"] = { decode = function(text) seen.decoded = text; return spec.decoded end },
	}), function(module)
		facts = module.new().tap_hold_threshold_facts()
	end)
	return facts, seen
end

helpers.describe("field check ports: tap-hold threshold facts", function()
	helpers.it("gives each key its own delay, the global one, and the deployed window", function()
		local facts = thresholds({ enabled = true, exists = true, text = "{}", decoded = { rules = 1 },
			deployed = { d = 450 } })
		helpers.assert_eq(facts.expected, {
			kc_a = { id = "a", ms = 150, term_ms = 150 },
			kc_b = { id = "b", ms = 200, term_ms = 200 },
			kc_c = { id = "c", ms = 200, term_ms = 200 },
			kc_d = { id = "d", ms = 450, term_ms = 300 },
		})
		helpers.assert_eq(facts.enabled, true)
		helpers.assert_eq(facts.tag, "managed-tag")
		helpers.assert_eq(facts.config, { rules = 1 })
		helpers.assert_nil(facts.reason)
	end)

	helpers.it("counts only the literal true as enabled and tolerates an empty deployment", function()
		local facts = thresholds({ enabled = 1, exists = false })
		helpers.assert_eq(facts.enabled, false)
		helpers.assert_eq(facts.expected.kc_d.ms, 300)
	end)

	helpers.it("reads the expanded path of the selected runtime and names each way it fails", function()
		local facts, seen = thresholds({ exists = false })
		helpers.assert_eq(facts.reason, "not_deployed")
		helpers.assert_eq(seen.expanded, "~/karabiner-shared.json")
		helpers.assert_eq(seen.exists, "/expanded")
		helpers.assert_nil(seen.read)
		facts, seen = thresholds({ exists = true, text = nil })
		helpers.assert_eq(facts.reason, "unreadable")
		helpers.assert_eq(seen.read, "/expanded")
		facts, seen = thresholds({ exists = true, text = "garbage", decoded = nil })
		helpers.assert_eq(facts.reason, "not_json")
		helpers.assert_eq(seen.decoded, "garbage")
		helpers.assert_nil(facts.config)
	end)

	helpers.it("reads no configuration of an owned runtime its owner has not admitted", function()
		for _, status in ipairs({ false, { state = "starting" } }) do
			local facts, seen = thresholds({ runtime = "owned", status = status or nil, exists = true })
			helpers.assert_eq(facts.reason, "owned_runtime_not_ready")
			helpers.assert_nil(seen.expanded)
		end
		local facts, seen = thresholds({ runtime = "owned", status = { state = "ready" }, exists = true, text = "{}",
			decoded = { ok = 1 } })
		helpers.assert_eq(facts.config, { ok = 1 })
		helpers.assert_eq(seen.expanded, "~/karabiner-owned.json")
	end)
end)

--- Runs the tap-copy port.
--- @param deployed table|nil
--- @return table facts
local function copy_facts(deployed)
	local facts
	local remap = {
		get_lone_modifier_tap_max_ms = function() return 650 end,
		get_tap_action = function(id) return id == "paste" and "paste" or "copy" end,
		get_hold_action = function(id) return id == "nohold" and "none" or "shift" end,
		TAP_HOLD_KEYS = { { id = "plain" }, { id = "paste" }, { id = "nohold" }, { id = "roll" } },
	}
	with_ports(remap_fakes(remap, "shared", {
		["keyboard.engine.runtime.generator"] = { last_tap_timeouts = function() return deployed end },
		["keyboard.engine.runtime.defaults"] = { rollover_keys = { roll = true } },
		["clipboard.adapters.clipboard"] = { _change_count = function() return 41, "extra" end },
		["hotstrings.engine.expander"] = { tap_copy_statistics = function() return { copies = 2 } end },
	}), function(module) facts = module.new().tap_copy_facts() end)
	return facts
end

helpers.describe("field check ports: tap-copy facts", function()
	helpers.it("lists only the copy keys with their deployed delay and eligibility", function()
		local facts = copy_facts({ plain = 120, roll = 90 })
		helpers.assert_eq(facts.keys, {
			{ id = "plain", deployed_ms = 120, eligible = true },
			{ id = "nohold", eligible = false },
			{ id = "roll", deployed_ms = 90, eligible = false },
		})
		helpers.assert_eq(facts.window_ms, 650)
		helpers.assert_eq(facts.change_count, 41)
		helpers.assert_eq(facts.stats, { copies = 2 })
		helpers.assert_eq(facts.deployed, true)
	end)

	helpers.it("says nothing was deployed without timeouts", function()
		helpers.assert_eq(copy_facts(nil).deployed, false)
		helpers.assert_eq(copy_facts({}).deployed, false)
	end)
end)
