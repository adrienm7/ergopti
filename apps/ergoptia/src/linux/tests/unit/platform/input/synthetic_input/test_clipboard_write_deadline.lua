--- tests/unit/platform/input/synthetic_input/test_clipboard_write_deadline.lua

--- ==============================================================================
--- MODULE: Clipboard Write Deadlines
--- DESCRIPTION:
--- Runs genuine shell commands against private clipboard executables. A stalled
--- display must refuse writes without losing exact stdin or acknowledging an
--- outstanding restoration. These are process tests, not desktop GUI tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local ClipboardTargets = require("tests.support.platform.input.synthetic_input.clipboard_targets")
local uv, Shell = require("luv"), require("core.process.adapters.shell_runner")
-- Complete native constructors before replacing the session-specific ports.
require("clipboard.adapters.clipboard")

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = assert(file:read("*a")); assert(file:close())
	return text
end

local function write(path, text)
	local file = assert(io.open(path, "wb")); assert(file:write(text)); assert(file:close())
end

--- Keeps controlled backend processes local without replacing the shell owner.
--- @param route string Desktop clipboard executable.
--- @param body function Receives clipboard and the private process state.
local function with_backend(route, body)
	local names = { "clipboard.adapters.clipboard", "clipboard.adapters.backends", "core.process.adapters.shell_runner", "core.ui.engine.display_server",
		"core.process.engine.system_commands" }
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-clipboard-bound-XXXXXX"))
	local state = { commands = {}, root = root }
	local private = root .. "/" .. route
	local command = route == "wl-copy" and private
		or route == "xclip" and private .. " -selection clipboard -in" or private .. " --clipboard --input"
	local okay, detail = xpcall(function()
		write(root .. "/current", "saved")
		write(root .. "/" .. route, "#!/bin/sh\nset -eu\n/bin/cat > " .. Shell.quote(root .. "/stdin")
			.. "\nif [ -f " .. Shell.quote(root .. "/delayed") .. " ]; then /bin/sleep 2; fi\n"
			.. helpers.program("cat") .. " " .. Shell.quote(root .. "/stdin") .. " > " .. Shell.quote(root .. "/current")
			.. "\nprintf done > " .. Shell.quote(root .. "/completed") .. "\n")
		assert(Shell.run(helpers.program("chmod") .. " 700 " .. Shell.quote(root .. "/" .. route)))
		package.loaded["core.process.adapters.shell_runner"] = {
			has_command = function(name)
				return name == route or (route == "wl-copy" and name == "wl-paste")
			end,
			exec_checked = function(command)
				if ClipboardTargets.is_listing(command) then return true, ClipboardTargets.TEXT_ONLY end
				return true, assert(read(root .. "/current"))
			end,
			with_exact_stdin = function(selected, text)
				state.commands[#state.commands + 1] = selected
				return Shell.with_exact_stdin(selected, text)
			end,
			run = function(selected) return Shell.run(selected) end,
		}
		-- The trusted resolver names the private backend; nothing reads PATH.
		local resolver = previous["core.process.engine.system_commands"]
		package.loaded["core.process.engine.system_commands"] = setmetatable({
			path = function(name) if name == route then return private end; return resolver.path(name) end,
		}, { __index = resolver })
		package.loaded["core.ui.engine.display_server"] = {
			is_wayland = function() return route == "wl-copy" end,
			is_x11 = function() return route ~= "wl-copy" end,
		}
		package.loaded["clipboard.adapters.clipboard"], package.loaded["clipboard.adapters.backends"] = nil, nil
		state.expected = "/usr/bin/timeout 1 " .. command
		state.delay = function(enabled)
			if enabled then write(root .. "/delayed", "yes") else os.remove(root .. "/delayed") end
		end
		state.current = function() return read(root .. "/current") end
		state.input = function() return read(root .. "/stdin") end
		body(require("clipboard.adapters.clipboard"), state)
	end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	local cleaned = Shell.run(helpers.program("rm") .. " -rf " .. Shell.quote(root))
	if not okay then error(detail, 0) end
	assert(cleaned, "private clipboard process files must be removed")
end

helpers.describe("bounded clipboard backend writes", function()
	for _, route in ipairs({ "wl-copy", "xclip", "xsel" }) do
		helpers.it("preserves exact stdin and successful " .. route .. " acknowledgement", function()
			with_backend(route, function(clipboard, state)
				local text = "emoji 🌿\n' $HOME $(false) `false`\n\n"
				helpers.assert_eq(clipboard.write(text), true)
				helpers.assert_eq(state.input(), text)
				helpers.assert_eq(state.current(), text)
				helpers.assert_eq(state.commands, { state.expected }, "the deadline wraps the backend before stdin framing")
			end)
		end)
		helpers.it("refuses a stalled " .. route .. " setter without publishing success", function()
			with_backend(route, function(clipboard, state)
				state.delay(true)
				helpers.assert_eq(clipboard.write("replacement\n\n"), false, "an expired backend cannot acknowledge a write")
				helpers.assert_eq(state.input(), "replacement\n\n")
				helpers.assert_eq(state.current(), "saved")
				helpers.assert_nil(read(state.root .. "/completed"))
			end)
		end)
		if route == "xsel" then
			-- xsel cannot list the clipboard's formats, so nothing proves its
			-- text is all a restore would have to put back (LCP-001).
			helpers.it("refuses an xsel preparation before any write", function()
				with_backend(route, function(clipboard, state)
					local stage = clipboard.new_paste_stage("replacement", function() return true end, 47)
					helpers.assert_eq(stage.prepare(), false)
					helpers.assert_eq(state.commands, {}, "nothing is borrowed without a format listing")
					helpers.assert_eq(state.current(), "saved")
					helpers.assert_eq(stage.close(), true)
				end)
			end)
		else
			helpers.it("gives up a timed-out " .. route .. " restoration once instead of keeping debt", function()
				with_backend(route, function(clipboard, state)
					local stage = clipboard.new_paste_stage("replacement", function() return true end, 47)
					helpers.assert_eq(stage.prepare(), true)
					state.delay(true)
					local settled, restored = stage.close()
					helpers.assert_eq({ settled, restored }, { true, false },
						"a timed-out restoration is reported and settled, never retained")
					helpers.assert_eq(state.current(), "replacement")
					state.delay(false)
					helpers.assert_eq(stage.close(), true)
					helpers.assert_eq(#state.commands, 2, "a given-up restoration is never retried")
				end)
			end)
			helpers.it("settles a refused " .. route .. " preparation after one restore attempt", function()
				with_backend(route, function(clipboard, state)
					state.delay(true)
					local stage = clipboard.new_paste_stage("replacement", function() return true end, 47)
					helpers.assert_eq(stage.prepare(), false)
					helpers.assert_eq(state.commands, { state.expected, state.expected }, "the failed setter is compensated once")
					state.delay(false)
					helpers.assert_eq(stage.close(), true)
					helpers.assert_eq(#state.commands, 2)
				end)
			end)
		end
	end
end)
