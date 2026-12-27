--- tests/unit/metrics/ui/wpm/test_unreadable_color_sources.lua

--- A readout keeps working without a color when one of the files its colors
--- come from is missing, and the log names the readout as the reporter.
local helpers = require("tests.helpers")

local CATALOGUE = "hotstrings.engine.catalogue.config"

--- Loads the shared helpers over chosen catalogue, ledger and canon reads.
local function with_shared(doubles, callback)
	helpers.with_fresh_modules({ "metrics.ui.wpm.shared", "metrics.engine.wpm.ledger", CATALOGUE,
		"core.logger.engine.logger", "core.fs.adapters.file_system" }, function()
		local errors = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, message, ...) errors[#errors + 1] = { tag, string.format(message, ...) } end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = { read = function() return nil end }
		package.loaded["metrics.engine.wpm.ledger"] = { get = function() return doubles.owners end }
		package.loaded[CATALOGUE] = doubles.catalogue
		callback(helpers.load_with_stubs("metrics.ui.wpm.shared"), errors)
	end)
end

helpers.describe("WPM colors without their sources", function()
	helpers.it("answers no color without the dictionary ledger, and asks the catalogue nothing", function()
		local asked = 0
		local catalogue = { resolve = function() asked = asked + 1; return { color = "#AB0000" } end }
		with_shared({ catalogue = catalogue }, function(shared)
			helpers.assert_nil(shared.resolve_group_hex("autocorrection"))
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("answers no color when the catalogue loads as nothing or not at all", function()
		local previous = package.preload[CATALOGUE]
		for _, loader in ipairs({ function() return false end, function() error("broken catalogue") end,
			function() error({ resolve = print }) end }) do
			package.preload[CATALOGUE] = loader
			local ok, failure = pcall(with_shared, { owners = {} }, function(shared)
				helpers.assert_nil(shared.resolve_group_hex("autocorrection"))
			end)
			package.preload[CATALOGUE] = previous
			helpers.assert_true(ok, tostring(failure))
		end
	end)

	helpers.it("reports an unreadable canon under the readouts' own name", function()
		with_shared({ owners = {} }, function(shared, errors)
			helpers.assert_nil(shared.canon())
			helpers.assert_eq(#errors, 1)
			helpers.assert_eq(errors[1][1], "wpm_shared")
			helpers.assert_contains(errors[1][2], "WPM canon is unusable")
		end)
	end)
end)
