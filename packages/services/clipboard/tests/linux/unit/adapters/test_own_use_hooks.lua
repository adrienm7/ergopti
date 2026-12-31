--- tests/unit/clipboard/adapters/test_own_use_hooks.lua

--- ==============================================================================
--- MODULE: Clipboard Own-Use Hook Tests (Linux)
--- DESCRIPTION:
--- Every way the driver's clipboard adapter writes tells the history first, so
--- that no change it causes is taken for a copy of the user's. The adapter runs
--- over a stand-in shell; each write is checked at the moment it reaches it.
--- ==============================================================================

local helpers = require("tests.helpers")
local ClipboardTargets = require("tests.support.platform.input.synthetic_input.clipboard_targets")
local OwnUse = require("clipboard.adapters.own_use")

local NAMES = { "clipboard.adapters.clipboard", "clipboard.adapters.owner", "core.process.adapters.shell_runner",
	"core.ui.engine.display_server" }

--- Runs a body with the adapter over a clipboard kept in a variable, on X11 or Wayland.
local function with_clipboard(body, wayland)
	local saved = {}
	for _, name in ipairs(NAMES) do saved[name] = package.loaded[name] end
	OwnUse.follow(true)
	local world = { value = "original", writes = {} }
	--- Another program would be told of this write now: whose is it?
	local function written(value)
		world.value = value
		world.writes[#world.writes + 1] = { value = value, kind = OwnUse.kind_of(OwnUse.digest(value)) }
	end
	package.loaded["core.process.adapters.shell_runner"] = {
		has_command = function() return true end,
		quote = function(text) return "'" .. text .. "'" end,
		exec_checked = function(command)
			if ClipboardTargets.is_listing(command) then return true, ClipboardTargets.TEXT_ONLY end
			return true, world.value
		end,
		with_exact_stdin = function(_, value)
			world.pending = value
			return "writer"
		end,
		run = function(command)
			if command == "writer" then written(world.pending) else world.picture_command = command; written(world.file) end
			return true
		end,
	}
	package.loaded["clipboard.adapters.owner"] = {
		available = function() return world.owner == true end,
		write = function(targets)
			world.targets = targets
			written(targets[1].data)
			return true
		end,
		with_private_file = function(bytes, use)
			world.file = bytes
			return use("/run/private")
		end,
	}
	package.loaded["core.ui.engine.display_server"] = { is_wayland = function() return wayland == true end,
		is_x11 = function() return not wayland end, kind = function() return wayland and "wayland" or "x11" end }
	local ok, detail = xpcall(function() body(helpers.load_module("clipboard.adapters.clipboard"), world) end, debug.traceback)
	for _, name in ipairs(NAMES) do package.loaded[name] = saved[name] end
	OwnUse._reset_for_tests()
	if not ok then error(detail, 0) end
end

helpers.describe("the driver's own clipboard use (Linux)", function()
	helpers.it("names a written text before it is on the clipboard", function()
		with_clipboard(function(Clipboard, world)
			helpers.assert_true(Clipboard.write("a result"))
			helpers.assert_true(Clipboard.write_transient("a password"))
			helpers.assert_eq(#world.writes, 2)
			helpers.assert_eq(world.writes[1].kind, OwnUse.KIND.WRITTEN)
			helpers.assert_eq(world.writes[2].kind, OwnUse.KIND.WRITTEN)
		end)
	end)

	helpers.it("names what a paste borrows the clipboard for, and what it gives back", function()
		with_clipboard(function(Clipboard, world)
			helpers.assert_true(Clipboard.paste_text("an expansion", { emit = function() return true end }, function() end, nil))
			require("clipboard.adapters.owed_restore").settle()
			helpers.assert_eq(#world.writes, 2)
			helpers.assert_eq(world.writes[1], { value = "an expansion", kind = OwnUse.KIND.WRITTEN })
			helpers.assert_eq(world.writes[2], { value = "original", kind = OwnUse.KIND.RESTORED })
		end)
	end)

	helpers.it("knows a pick given back by a later paste for its own", function()
		with_clipboard(function(Clipboard, world)
			Clipboard.write("picked")
			Clipboard.paste_text("an expansion", { emit = function() return true end }, function() end, nil)
			require("clipboard.adapters.owed_restore").settle()
			helpers.assert_eq(world.writes[3], { value = "picked", kind = OwnUse.KIND.WRITTEN })
		end)
	end)

	helpers.it("knows the answer to the Ctrl+C it sends", function()
		with_clipboard(function(Clipboard, world)
			local ok, text = Clipboard.read_selection(function()
				world.value = "the selection"
				return true
			end, function()
				helpers.assert_true(OwnUse.is_probing(), "the application answers during this wait")
			end)
			helpers.assert_true(ok)
			helpers.assert_eq(text, "the selection")
			helpers.assert_eq(world.writes[#world.writes], { value = "original", kind = OwnUse.KIND.RESTORED })
		end)
	end)

	helpers.it("compares nothing while no history follows it", function()
		with_clipboard(function(Clipboard, world)
			OwnUse.follow(false)
			helpers.assert_true(Clipboard.write("a result"))
			helpers.assert_true(Clipboard.paste_text("an expansion", { emit = function() return true end }, function() end, nil))
			require("clipboard.adapters.owed_restore").settle()
			for _, write in ipairs(world.writes) do helpers.assert_nil(write.kind) end
			helpers.assert_eq(OwnUse.generation(), 0)
		end)
	end)

	helpers.it("writes a picture under its own format, by the owner or by the session's tool", function()
		with_clipboard(function(Clipboard, world)
			world.owner = true
			helpers.assert_true(Clipboard.write_picture("PNG bytes", "image/png"))
			helpers.assert_eq(world.targets, { { name = "image/png", data = "PNG bytes" } })
			world.owner = false
			helpers.assert_true(Clipboard.write_picture("PNG bytes", "image/png"))
			helpers.assert_contains(world.picture_command, "xclip")
			helpers.assert_contains(world.picture_command, "-t 'image/png' -in")
			helpers.assert_contains(world.picture_command, "< '/run/private'")
			for _, write in ipairs(world.writes) do helpers.assert_eq(write.kind, OwnUse.KIND.WRITTEN) end
		end)
	end)

	helpers.it("writes a picture under its own format on Wayland", function()
		with_clipboard(function(Clipboard, world)
			helpers.assert_true(Clipboard.write_picture("PNG bytes", "image/png"))
			helpers.assert_contains(world.picture_command, "wl-copy --type 'image/png' < '/run/private'")
			helpers.assert_eq(world.writes[1], { value = "PNG bytes", kind = OwnUse.KIND.WRITTEN })
		end, true)
	end)
end)

helpers.describe("a private file of the clipboard (Linux)", function()
	helpers.it("holds the bytes for its use alone, then is removed", function()
		local Owner = require("clipboard.adapters.owner")
		local uv = require("luv")
		for _, answer in ipairs({ true, false }) do
			local seen
			helpers.assert_eq(Owner.with_private_file("PNG\0bytes", function(path)
				seen = path
				helpers.assert_eq(uv.fs_stat(path).mode % 512, 384, "only the user may read it")
				local file = assert(io.open(path, "rb"))
				helpers.assert_eq(file:read("*a"), "PNG\0bytes")
				file:close()
				return answer
			end), answer)
			helpers.assert_nil(uv.fs_stat(seen))
		end
	end)

	helpers.it("uses nothing when no file could be made", function()
		local Shell = require("core.process.adapters.shell_runner")
		local held = Shell.exec_checked
		Shell.exec_checked = function() return false, "" end
		local ok, used = pcall(require("clipboard.adapters.owner").with_private_file, "PNG", function() error("used") end)
		Shell.exec_checked = held
		helpers.assert_eq({ ok, used }, { true, false })
	end)
end)
