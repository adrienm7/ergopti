--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_requirements.lua

--- ==============================================================================
--- MODULE: Features That Reach Karabiner
--- DESCRIPTION:
--- The generator says which features each of its inputs feeds, which is where
--- the « needs Karabiner » of a menu row comes from. Each name must be a feature
--- of the manifest, and an input that feeds none says why.
--- ==============================================================================

local helpers = require("tests.helpers")
local Manifest = require("menu.engine.manifest_reader")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")

local Generator = RuleBench.new().Generator

--- Whether a selector names at least one feature: `a.b` itself, `a.b.*` one of
--- the section's own, `a.b.**` one anywhere under it.
local function names_a_feature(selector)
	local section = selector:match("^(.+%.)%*%*?$")
	for _, feature in ipairs(Manifest.features()) do
		if section == nil then
			if feature.path == selector then return true end
		elseif feature.path:sub(1, #section) == section then
			if selector:sub(-2) == "**" or not feature.path:find(".", #section + 1, true) then return true end
		end
	end
	return false
end

helpers.describe("the features each input of the generator feeds", function()
	helpers.it("the modules that reach Karabiner on their own are modules of the driver", function()
		for path in pairs(Generator.REQUIREMENT_FACADE_FEATURES) do
			local name = path:match("^(.+)%.lua$")
			helpers.assert_true(name ~= nil and helpers.is_driver_module(name:gsub("/init$", ""):gsub("/", ".")), "'" .. path .. "'")
		end
	end)

	for _, name in ipairs({ "REQUIREMENT_STATE_FEATURES", "REQUIREMENT_FACADE_FEATURES" }) do
		helpers.it(name .. " names features of the manifest, or says why none", function()
			local explained, mapped = 0, 0
			for input, entry in pairs(Generator[name]) do
				if entry.why ~= nil then
					helpers.assert_true(#entry.why > 20, input .. " explains itself in a sentence")
					helpers.assert_nil(entry[1])
					explained = explained + 1
				else
					helpers.assert_true(#entry > 0, input .. " names a feature")
					for _, selector in ipairs(entry) do
						helpers.assert_true(names_a_feature(selector), input .. " names no feature with '" .. selector .. "'")
						mapped = mapped + 1
					end
				end
			end
			helpers.assert_true(explained > 0 and mapped > 0)
		end)
	end
end)
