--- tests/unit/platform/input/synthetic_input/test_clipboard_picture.lua

--- A picture on the clipboard (clipboard/adapters/picture.lua): its file first, then
--- itself, or the file alone where the session knows one format per copy.
local helpers = require("tests.helpers")

local PICTURE = "clipboard.adapters.picture"

--- Runs body(copy, world) over a clipboard and a disk in memory.
local function with_picture(body)
	local world = { disk = {}, removed = {}, owner = true, taken = true, wayland = true, order = {} }
	local modules = {
		[PICTURE] = false,
		["core.ui.engine.display_server"] = { is_wayland = function() return world.wayland end },
		["clipboard.adapters.owed_restore"] = { settle = function() world.order[#world.order + 1] = "settled" end },
		["clipboard.adapters.owner"] = {
			available = function() return world.owner end,
			write = function(targets)
				world.order[#world.order + 1] = "written"
				world.targets = targets
				return world.taken
			end,
		},
		["core.fs.engine.private_file"] = { replace = function(path, bytes)
			if world.full then return nil, "disk full" end
			world.disk[path] = bytes
			return true
		end },
		["core.process.adapters.shell_runner"] = {
			with_exact_stdin = function(command, input) return { command, input } end,
			run = function(command)
				world.command = command
				return world.tool ~= false
			end,
		},
		["core.process.engine.system_commands"] = { path = function(tool) return "/usr/bin/" .. tool end },
		["settings.engine.paths"] = { state = function() return "/state/ergopti/" end },
	}
	local saved, getenv, remove = {}, os.getenv, os.remove
	for name, module in pairs(modules) do
		saved[name] = package.loaded[name] or false
		package.loaded[name] = module or nil
	end
	os.getenv = function(name)
		if name == "XDG_RUNTIME_DIR" then return world.session end
		return getenv(name)
	end
	os.remove = function(path)
		world.removed[path], world.disk[path] = true, nil
		return true
	end
	local ok, detail = xpcall(function() body(require(PICTURE).copy, world) end, debug.traceback)
	os.getenv, os.remove = getenv, remove
	for name, module in pairs(saved) do package.loaded[name] = module or nil end
	if not ok then error(detail, 0) end
end

helpers.describe("a picture on the clipboard (gif-search)", function()
	helpers.it("offers the file and the picture together, after what a paste borrowed went back", function()
		with_picture(function(copy, world)
			world.session = "/run/user/my name"
			helpers.assert_eq(copy("one", "gif", "ergopti-picture"), true)
			helpers.assert_eq(copy("two", "webp", "ergopti-picture"), true)
			helpers.assert_eq(world.disk, { ["/run/user/my name/ergopti-picture.webp"] = "two" }, "one file at most")
			local address = "file:///run/user/my%20name/ergopti-picture.webp"
			helpers.assert_eq(world.targets, {
				{ name = "text/uri-list", data = address .. "\r\n" },
				{ name = "x-special/gnome-copied-files", data = "copy\n" .. address },
				{ name = "image/webp", data = "two" },
			})
			helpers.assert_eq({ world.order[1], world.order[2] }, { "settled", "written" })
			helpers.assert_nil(world.command, "no other tool")
		end)
	end)

	helpers.it("offers the file alone through the tool of the session when several formats cannot be", function()
		with_picture(function(copy, world)
			world.owner = false
			helpers.assert_eq(copy("one", "gif", "ergopti-picture"), true)
			helpers.assert_eq(world.command, { "/usr/bin/wl-copy --type text/uri-list >/dev/null 2>&1",
				"file:///state/ergopti/ergopti-picture.gif\r\n" })
			world.owner, world.taken, world.wayland = true, false, false
			helpers.assert_eq(copy("one", "gif", "ergopti-picture"), true)
			helpers.assert_true(world.command[1]:find("xclip", 1, true) ~= nil)
			world.tool = false
			helpers.assert_eq(copy("one", "gif", "ergopti-picture"), false)
		end)
	end)

	helpers.it("copies nothing when its file cannot be written", function()
		with_picture(function(copy, world)
			world.full = true
			helpers.assert_eq(copy("one", "gif", "ergopti-picture"), false)
			helpers.assert_eq(world.order, {})
		end)
	end)
end)
