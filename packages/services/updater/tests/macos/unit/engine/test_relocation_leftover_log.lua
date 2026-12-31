--- tests/unit/updater/engine/test_relocation_leftover_log.lua

--- ==============================================================================
--- MODULE: Relocation Leftover Notice Edges (macOS)
--- DESCRIPTION:
--- The leftover-copy notice refuses missing ports, names the root folder for a
--- copy at the root, and says in the log what it did or why it could not.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

local APP = require("core.text._generated.repo_paths").products["app.file_stem"] .. ".app"

--- A complete set of ports over one exported path.
local function ports(path, accepted)
	local shown = {}
	return {
		getenv = function() return path end,
		notify = function(_, body)
			shown[#shown + 1] = body
			if accepted == false then return false, "denied by the system" end
			return true
		end,
		i18n = {
			get = function(key) return key end,
			format = function(key, folder) return key .. "|" .. folder end,
		},
	}, shown
end

--- Runs one case against a fresh module and a recording logger.
local function with_leftover(case)
	Log.with_recorded_log({ "updater.engine.relocation_leftover" }, function(lines)
		case(require("updater.engine.relocation_leftover"), lines)
	end)
end

helpers.describe("relocation leftover notice edges", function()
	helpers.it("requires the environment, notifier and translation ports", function()
		with_leftover(function(Leftover)
			for _, missing in ipairs({ "getenv", "notify", "i18n" }) do
				local deps = ports("/Applications/" .. APP)
				deps[missing] = nil
				local ok, err = pcall(Leftover.announce, deps)
				helpers.assert_eq(ok, false, missing)
				helpers.assert_true(tostring(err):find("getenv, notify and i18n are required", 1, true) ~= nil,
					missing .. ": " .. tostring(err))
			end
			helpers.assert_eq(pcall(Leftover.announce, nil), false)
			local ok, err = pcall(Leftover.announce, "ports")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("are required", 1, true) ~= nil, tostring(err))
		end)
	end)

	helpers.it("names the root folder for a copy that sits at the root", function()
		with_leftover(function(Leftover)
			local deps, shown = ports("/" .. APP)
			helpers.assert_eq(Leftover.announce(deps), true)
			helpers.assert_eq(shown, { "updater.relocation_leftover_body|/" })
		end)
	end)

	helpers.it("logs the exported path when it is not an app path", function()
		with_leftover(function(Leftover, lines)
			helpers.assert_eq(Leftover.announce(ports("relative/" .. APP)), false)
			helpers.assert_eq(Log.texts(lines, "error"),
				{ "The launcher exported an invalid leftover copy path: relative/" .. APP .. "." })
			helpers.assert_eq(lines[1].tag, "relocation_leftover")
		end)
	end)

	helpers.it("logs a refused notification with the path and the reason", function()
		with_leftover(function(Leftover, lines)
			helpers.assert_eq(Leftover.announce(ports("/Applications/" .. APP, false)), false)
			helpers.assert_eq(Log.texts(lines, "error"), { "The notice about the copy left in /Applications/"
				.. APP .. " could not be shown: denied by the system." })
			helpers.assert_eq(#Log.texts(lines, "info"), 0)
		end)
	end)

	helpers.it("logs the copy it told the user about", function()
		with_leftover(function(Leftover, lines)
			helpers.assert_eq(Leftover.announce(ports("/Applications/" .. APP)), true)
			helpers.assert_eq(Log.texts(lines, "info"),
				{ "Told the user that an administrator can delete the copy left in /Applications/" .. APP .. "." })
		end)
	end)

	helpers.it("shows nothing and writes nothing for an empty export", function()
		with_leftover(function(Leftover, lines)
			local deps, shown = ports("")
			helpers.assert_eq(Leftover.announce(deps), false)
			helpers.assert_eq(#shown, 0)
			helpers.assert_eq(#lines, 0)
		end)
	end)
end)
