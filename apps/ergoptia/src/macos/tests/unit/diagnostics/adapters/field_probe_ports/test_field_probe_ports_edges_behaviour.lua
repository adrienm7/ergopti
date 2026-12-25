--- tests/unit/diagnostics/adapters/field_probe_ports/test_field_probe_ports_edges_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Probe Ports Edges
--- DESCRIPTION:
--- Names that only resemble the app's, equal sort keys, the exact reply times
--- of the typing step and what a closed window never logs or retracts.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_probe_ports_world")
local Scratch = require("tests.support.diagnostics.field_probe_scratch_world")

local with_ports = World.with_ports
local app = World.app





-- ====================================
-- ====================================
-- ======= 1/ Names & Sort Keys =======
-- ====================================
-- ====================================

local NOW = 2000000
local MAC_DIR = "/Users/u/Library/Logs/DiagnosticReports"

--- Runs crash_counts over one system folder of reports of the given ages.
local function counted(files)
	local counts
	local names, ages = {}, {}
	for _, file in ipairs(files) do
		names[#names + 1] = file[1]
		ages[MAC_DIR .. "/" .. file[1]] = file[2]
	end
	with_ports({
		env = { HOME = "/Users/u" },
		modules = {
			["core.logger.engine.logger"] = { crash_reports_dir = function() return "/logs" end },
			["core.fs.adapters.file_system"] = { exists = function(dir) return dir == MAC_DIR end },
			["core.fs.engine.dir"] = { entries = function() return names end },
			["core.timing.engine.timings"] = { count = function() return 64 end },
		},
		hs = { fs = { attributes = function(path)
			return { mode = "file", modification = NOW - ages[path] }
		end } },
		globals = { { os, "time", function() return NOW end }, { io, "open", function() return nil end } },
	}, function(ports) counts = ports.crash_counts(nil) end)
	return counts
end

helpers.describe("field probe ports: crash report owners", function()
	helpers.it("does not own a report that only contains the engine's name", function()
		local counts = counted({ { "not-" .. app.engine_executable .. "-1.ips", 1 } })
		helpers.assert_eq(counts.owned, {})
		helpers.assert_eq(counts.other, 1)
	end)

	helpers.it("lists many reports written in the same second", function()
		local files = {}
		for index = 1, 40 do files[index] = { "python-" .. index .. ".ips", 5 } end
		helpers.assert_eq(#counted(files).owned, 40)
	end)
end)

helpers.describe("field probe ports: models of one size", function()
	helpers.it("lists every model of an equally sized catalogue", function()
		local models = {}
		for index = 1, 40 do
			models[index] = { name = "m" .. index, hardware_requirements = { mlx = { download_gb = 2 } } }
		end
		local asked = 0
		with_ports({ modules = {
			["core.fs.engine.paths"] = { shared_llm_path = function() return "/shared/models.json" end },
			["core.fs.adapters.file_system"] = { read = function() return "BYTES" end },
			["core.text.engine.json"] = { decode = function() return { { families = { { models = models } } } } end },
			["ai.engine.local_servers.model_catalogue"] = { runtime_name = function(model) return model.name end },
			["ai.engine.ollama.binary"] = { resolve = function() return "/bin/ollama" end },
			["ai.engine.local_servers.mlx_deps_checker"] = { runtime_installed = function() return true end },
			["ai.ui.menu"] = { active_models_manager = function()
				return { mlx_model_installed = function()
					asked = asked + 1
					return true
				end }
			end },
		} }, function(ports) helpers.assert_eq(ports.ai_facts().mlx_installed, 40) end)
		helpers.assert_eq(asked, 40)
	end)
end)

--- The icon facts of a runtime at the given bundle path, whose plists name no
--- icon file and where every path looks like a file.
local function icon_facts(path)
	local facts
	with_ports({ hs = {
		processInfo = { bundlePath = path },
		plist = { read = function() return { CFBundleIconFile = "" } end },
		fs = { attributes = function() return "file" end },
	} }, function(ports) facts = ports.engine_icon_facts() end)
	return facts
end

helpers.describe("field probe ports: engine bundle", function()
	local inside = "/Contents/Frameworks/" .. app.engine_bundle

	helpers.it("counts no icon file for an empty icon name", function()
		local facts = icon_facts("/Applications/" .. app.bundle .. inside)
		helpers.assert_eq(facts.embedded, true)
		helpers.assert_eq(facts.icns_present, false)
	end)

	helpers.it("is not embedded in an app whose name only ends like this one", function()
		helpers.assert_eq(icon_facts("/Applications/Old" .. app.bundle .. inside), { embedded = false })
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ The Typing Step ========
-- ===================================
-- ===================================

--- Asserts two times within a tenth of a microsecond.
local function exact(actual, expected)
	helpers.assert_true(type(actual) == "number" and math.abs(actual - expected) < 1e-7,
		"expected " .. expected .. " ms, got " .. tostring(actual))
end

helpers.describe("field probe ports: the typing step's record", function()
	helpers.it("measures from the first and the last key in whole milliseconds", function()
		local r = Scratch.run({ keys = { "a", "b" }, options = { until_text = "ab", wait_seconds = 1 } })
		exact(r.outcome.latency_ms, 160)
		exact(r.outcome.effect_ms, 80)
		helpers.assert_eq(r.errors, {}, "a window that was retracted logs nothing")
		helpers.assert_eq(r.retracted, 7)
	end)

	helpers.it("retracts nothing when nothing was published", function()
		local r = Scratch.run({ silent_focus = true, retract_error = true })
		helpers.assert_nil(r.published)
		helpers.assert_nil(r.outcome.gate_refusal)
		helpers.assert_eq(r.errors, {})
	end)
end)
