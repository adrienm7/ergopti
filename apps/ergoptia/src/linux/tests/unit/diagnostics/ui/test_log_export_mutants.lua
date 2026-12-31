--- tests/unit/diagnostics/ui/test_log_export_mutants.lua

--- ==============================================================================
--- MODULE: Log Export Reasons (Linux)
--- DESCRIPTION:
--- The exact logged reason of an unlistable folder and of a raising build, the
--- log tag, and the range of the temporary file's random suffix.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")
local Tagged = require("tests.support.diagnostics.tagged_logger")

local TAG = "diagnostics.ui.log_export"
local FAILED = "error|" .. TAG .. "|The logs could not be exported: "

--- Runs one export over `world`; returns the logged lines.
local function export(world)
	local logger, lines = Tagged.new()
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.fs._generated.app_dirs"] = { crash_reports_dir = "crash" },
		["core.fs.engine.native_directory"] = { entries = function(dir)
			if world.listing then return world.listing(dir) end
			return {}
		end },
		["core.logger.engine.log_export"] = {
			select = function() return { { folder = "logs", name = "a.log", archive = "a.log" } } end,
			scrub_text = function(text) return text end,
			archive_name = function() return "a.zip" end,
		},
		["core.fs.engine.zip_writer"] = { build = function()
			if world.zip_raises then error("zip boom", 0) end
			return "ZIP"
		end },
		["core.fs.adapters.file_system"] = {
			read = function() return "body" end,
			write_new = function(path)
				world.temporary = path
				return true
			end,
		},
		luv = { fs_chmod = function() return true end },
		["core.fs.engine.no_replace_move"] = { move = function() return true end },
	}, { TAG }, function()
		local Export = require(TAG)
		Export._set_services({
			redactor = function() return function(line) return line end end,
			logs_dir = function() return "/l" end,
			default_dir = function() return "/d" end,
			destination_dir = function() return "/out" end,
			now = function() return {} end,
			translate = function(key) return key end,
			notify = function() return true end,
			copy = function() return true end,
			reveal = function() return true end,
		})
		Export.run()
	end)
	return lines
end

helpers.describe("log export reasons", function()
	helpers.it("names the folder and the raised or refused reason", function()
		local raised = export({ listing = function() error("boom", 0) end })
		helpers.assert_contains(raised[2], FAILED .. "cannot list /")
		helpers.assert_true(raised[2]:match("cannot list /[%a_/]+: boom%.$") ~= nil, raised[2])
		local refused = export({ listing = function() return nil, "denied", "EACCES" end })
		helpers.assert_true(refused[2]:match("cannot list /[%a_/]+: denied%.$") ~= nil, refused[2])
	end)

	helpers.it("logs what a raising build said", function()
		helpers.assert_eq(export({ zip_raises = true })[2], FAILED .. "zip boom.")
	end)

	helpers.it("draws the temporary file's suffix between one and a billion", function()
		local real = math.random
		for _, pick in ipairs({ { 1, "1" }, { 2, "1000000000" } }) do
			local world = {}
			math.random = function(low, high) return ({ low, high })[pick[1]] end
			local ok, err = pcall(export, world)
			math.random = real
			if not ok then error(err, 0) end
			helpers.assert_true(world.temporary:match("^/out/%.a%.zip%.%d+%-" .. pick[2] .. "%.partial$") ~= nil,
				world.temporary)
		end
	end)
end)
