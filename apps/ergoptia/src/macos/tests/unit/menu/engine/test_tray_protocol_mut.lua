--- tests/unit/menu/engine/test_tray_protocol_mut.lua

--- ==============================================================================
--- MODULE: Tray Icon Resolution Contract
--- DESCRIPTION:
--- The exact icon path of each pause state, the missing report and the handle
--- being closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Protocol = require("tray.protocol")

--- Runs body with io.open answering for the paths in `present`; records calls.
local function with_files(present, body)
	local real = io.open
	local opened, closed = {}, {}
	io.open = function(path, mode)
		opened[#opened + 1] = { path, mode }
		if not present[path] then return nil, "no such file" end
		return { close = function() closed[#closed + 1] = path end }
	end
	local ok, err = pcall(body, opened, closed)
	io.open = real
	if not ok then error(err, 0) end
end

helpers.describe("tray icon resolution", function()

	local active = "/root/tray/data/ergopti_tray.png"
	local paused = "/root/tray/_generated/ergopti_tray_paused.png"

	helpers.it("answers the running icon and closes it", function()
		with_files({ [active] = true, [paused] = true }, function(opened, closed)
			for _, state in ipairs({ false }) do
				local path, missing = Protocol.resolve_tray_icon("/root", state)
				helpers.assert_eq(path, active)
				helpers.assert_nil(missing)
			end
			local path, missing = Protocol.resolve_tray_icon("/root", nil)
			helpers.assert_eq(path, active)
			helpers.assert_nil(missing)
			helpers.assert_eq(opened, { { active, "rb" }, { active, "rb" } })
			helpers.assert_eq(closed, { active, active })
		end)
	end)

	helpers.it("answers the paused icon", function()
		with_files({ [active] = true, [paused] = true }, function()
			local path, missing = Protocol.resolve_tray_icon("/root", true)
			helpers.assert_eq(path, paused)
			helpers.assert_nil(missing)
		end)
	end)

	helpers.it("names the missing file and never falls back to the other state", function()
		with_files({ [active] = true }, function()
			local path, missing = Protocol.resolve_tray_icon("/root", true)
			helpers.assert_eq(path, "")
			helpers.assert_eq(missing, paused)
		end)
		with_files({ [paused] = true }, function()
			local path, missing = Protocol.resolve_tray_icon("/root", false)
			helpers.assert_eq(path, "")
			helpers.assert_eq(missing, active)
		end)
	end)

	helpers.it("looks nowhere without a shared root", function()
		with_files({}, function(opened)
			for _, root in ipairs({ "", 5, false }) do
				local path, missing = Protocol.resolve_tray_icon(root, true)
				helpers.assert_eq(path, "")
				helpers.assert_nil(missing)
			end
			local path, missing = Protocol.resolve_tray_icon(nil, false)
			helpers.assert_eq(path, "")
			helpers.assert_nil(missing)
			helpers.assert_eq(opened, {})
		end)
	end)

	helpers.it("finds the bundled icons of the real shared tree", function()
		local shared = require("core.fs.engine.paths").shared
		local root = shared("tray/data/ergopti_tray.png"):gsub("/tray/data/ergopti_tray%.png$", "")
		helpers.assert_eq(Protocol.resolve_tray_icon(root, false), root .. "/tray/data/ergopti_tray.png")
		helpers.assert_eq(Protocol.resolve_tray_icon(root, true), root .. "/tray/_generated/ergopti_tray_paused.png")
	end)
end)
