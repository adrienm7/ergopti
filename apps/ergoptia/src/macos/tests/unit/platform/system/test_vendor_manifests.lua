--- tests/unit/platform/system/test_vendor_manifests.lua

--- ==============================================================================
--- MODULE: Vendor Manifest Readers
--- DESCRIPTION:
--- Two vendor folders pin the package the driver installs in a manifest.json, read
--- by the manifest.lua beside it. A reader that hid a fault would hand on an empty
--- pin, so each step that fails must stop it with what the system said.
--- ==============================================================================

local helpers = require("tests.helpers")

local CODEC, PATHS = "core.fs.adapters.json_codec", "core.fs.engine.native_path"
local READERS = {
	["karabiner-elements"] = { unplaced = "Karabiner manifest directory is unavailable", invalid = "Invalid Karabiner manifest" },
	["remap-runtime"] = { unplaced = "Runtime manifest directory is unavailable", invalid = "Invalid runtime manifest" },
}

--- Runs one reader over a scripted file and codec.
--- @param name string The vendor folder.
--- @param world table What to answer instead of succeeding.
--- @return boolean ok
--- @return any result The manifest, or the error.
local function read(name, world)
	local path = helpers.driver_root() .. "/vendor/" .. name .. "/manifest.lua"
	local chunk = assert(loadfile(path))
	local ok, result
	world.acts = {}
	local function note(act) world.acts[#world.acts + 1] = act end
	helpers.with_stub_scope({ CODEC, PATHS }, function()
		package.loaded[PATHS] = { directory_prefix = function(source)
			helpers.assert_eq(source, path)
			if not world.unplaced then return "/vendor/" end
		end }
		package.loaded[CODEC] = { decode = function(content)
			note("decode " .. content)
			return world.decoded, world.decode_error
		end }
		local native = io.open
		io.open = function(opened, mode)
			note("open " .. opened .. " " .. mode)
			if world.open_error then return nil, world.open_error end
			return {
				read = function(_, format)
					note("read " .. format)
					return not world.read_error and "bytes" or nil, world.read_error
				end,
				close = function()
					note("close")
					return not world.close_error or nil, world.close_error
				end,
			}
		end
		ok, result = pcall(chunk)
		io.open = native
	end)
	return ok, result
end

helpers.describe("the pins kept in the vendor folders", function()
	for name, messages in pairs(READERS) do
		local function refuses(world, message)
			local ok, err = read(name, world)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(tostring(err):find(message, 1, true) ~= nil, name .. ": " .. tostring(err))
		end

		helpers.it("reads the manifest beside it: " .. name, function()
			local pin = { version = "1" }
			local world = { decoded = pin }
			local ok, manifest = read(name, world)
			helpers.assert_eq(ok, true, tostring(manifest))
			helpers.assert_true(rawequal(manifest, pin))
			helpers.assert_eq(world.acts, { "open /vendor/manifest.json rb", "read *a", "close", "decode bytes" })
		end)

		helpers.it("stops with the cause of each fault: " .. name, function()
			local pin = { version = "1" }
			refuses({ unplaced = true, decoded = pin }, messages.unplaced)
			refuses({ open_error = "no such file", decoded = pin }, "no such file")
			local unread = { read_error = "input/output error", decoded = pin }
			refuses(unread, "input/output error")
			helpers.assert_eq(unread.acts[#unread.acts], "close", "a refused read still closes the file")
			refuses({ close_error = "stale handle", decoded = pin }, "stale handle")
			refuses({ decode_error = "line 3" }, "line 3")
			refuses({ decode_error = "trailing text", decoded = pin }, "trailing text")
			refuses({}, messages.invalid)
			refuses({ decoded = "text" }, messages.invalid)
		end)
	end
end)

return true
