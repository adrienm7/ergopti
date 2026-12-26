--- tests/unit/diagnostics/engine/field_check/test_probe_reading_edges.lua

--- ==============================================================================
--- MODULE: Field Run Probe Reading Edges (macOS)
--- DESCRIPTION:
--- An identifier that begins with the layout's name is one of ours, and a memory
--- row without a region name is not a region.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.field_check.field_check",
	"diagnostics.engine.field_check.checks", "diagnostics.engine.field_check.probes" }

--- Runs body over freshly loaded field check modules.
local function fresh(body)
	helpers.with_stub_scope(MODULES, function()
		package.loaded[MODULES[1]] = helpers.make_logger_stub()
		for index = 2, #MODULES do package.loaded[MODULES[index]] = nil end
		body(require(MODULES[2]), require(MODULES[4]))
	end)
end

helpers.describe("field run probes: what a text is read as", function()
	helpers.it("counts an identifier that starts with the layout's name", function()
		fresh(function(Engine)
			local steps = {}
			Engine.run("input_sources", {
				input_source_facts = function() return { current = "Ergopti", enabled_ids = { "Ergopti" } } end,
				layout_files = function() return { keylayouts = {}, plists = {} } end,
			}, function(result)
				for _, step in ipairs(result.steps) do steps[step.id] = step.value end
			end)
			helpers.assert_eq({ steps.current_is_ergopti, steps.ergopti_enabled }, { "yes", "1" })
		end)
	end)

	helpers.it("takes no region from a row that names none", function()
		fresh(function(_, Probes)
			local summary = Probes.parse_vmmap_summary(table.concat({
				"Physical footprint:  1M", "=====  ===", "   2M  2M  x", "IOSurface  4M  3M  x",
			}, "\n"))
			helpers.assert_eq(summary.regions, { { name = "IOSurface", resident = 3 } })
		end)
	end)
end)
