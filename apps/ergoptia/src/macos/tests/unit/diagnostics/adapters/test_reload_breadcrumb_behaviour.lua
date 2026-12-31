--- tests/unit/diagnostics/adapters/test_reload_breadcrumb_behaviour.lua

--- ==============================================================================
--- MODULE: Reload Breadcrumb — refused writes and boundaries
--- DESCRIPTION:
--- Drives the trail through recording handles: open modes, every refusal of the
--- write sequence, the size bound at its edge, the stamp fallbacks and the
--- production defaults for the path and clock.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppDirs = require("core.fs._generated.app_dirs")

--- A freshly loaded adapter.
local function load_breadcrumb()
	package.loaded["diagnostics.adapters.reload_breadcrumb"] = nil
	return require("diagnostics.adapters.reload_breadcrumb")
end

--- An opener over recording handles; `fault` names the step that refuses.
--- @return function open, table state
local function fake_open()
	local state = { opens = {}, text = {}, closes = 0, size = 0, stamps = 0 }
	return function(path, mode)
		state.opens[#state.opens + 1] = { path, mode }
		if state.fault == "open nil" then return nil, "denied" end
		if state.fault == "open throw" then error("denied") end
		return {
			write = function(_, ...)
				if state.fault == "write" then return nil, "full" end
				state.text[#state.text + 1] = table.concat({ ... })
				return true
			end,
			flush = function()
				if state.fault == "flush" then return nil, "full" end
				return true
			end,
			seek = function(_, whence)
				state.whence = whence
				if state.fault == "seek" then error("unseekable") end
				if state.fault == "seek nil" then return nil end
				return state.size
			end,
			close = function()
				state.closes = state.closes + 1
				if state.fault == "close nil" then return nil end
				if state.fault == "close throw" then error("close") end
				return true
			end,
		}
	end, state
end

--- The adapter over a fake opener and a fixed clock.
local function scripted()
	local breadcrumb = load_breadcrumb()
	local open, state = fake_open()
	breadcrumb.configure_for_tests({ path = "/t/trail", open = open,
		clock = function() state.stamps = state.stamps + 1; return 1234567 end })
	return breadcrumb, state
end

helpers.describe("reload breadcrumb: write sequence", function()
	helpers.it("publishes its vocabulary and bound", function()
		local breadcrumb = load_breadcrumb()
		helpers.assert_eq({ breadcrumb.ACCEPTED, breadcrumb.BOOT, breadcrumb.TRAIL_MAX_BYTES },
			{ "accepted", "boot", 8192 })
	end)

	helpers.it("truncates on acceptance, appends afterwards and closes each handle", function()
		local breadcrumb, state = scripted()
		helpers.assert_eq(breadcrumb.record("reload", "accepted"), true)
		helpers.assert_eq(breadcrumb.record(nil, "accepted"), true)
		helpers.assert_eq(state.opens, { { "/t/trail", "wb" }, { "/t/trail", "ab" } })
		helpers.assert_eq(state.text, { "accepted 1.235\n", "accepted 1.235\n" })
		helpers.assert_eq(state.closes, 2)
	end)

	helpers.it("answers false for every refused step and still closes an opened handle", function()
		for _, fault in ipairs({ "open nil", "open throw", "write", "flush", "close nil", "close throw" }) do
			local breadcrumb, state = scripted()
			state.fault = fault
			helpers.assert_eq(breadcrumb.record("reload", "accepted"), false, fault)
			helpers.assert_eq(state.closes, fault:match("^open") and 0 or 1, fault)
			helpers.assert_eq(state.stamps, fault:match("^open") and 0 or 1, fault .. ": no time is read without a trail")
			state.fault = nil
			helpers.assert_eq(breadcrumb.record("reload", "later"), false, "no trail after " .. fault)
			helpers.assert_eq(#state.opens, 1, fault)
		end
	end)

	helpers.it("closes the previous trail when a new acceptance is refused", function()
		local breadcrumb, state = scripted()
		breadcrumb.record("reload", "accepted")
		state.fault = "write"
		breadcrumb.record("reload", "accepted")
		state.fault = nil
		helpers.assert_eq(breadcrumb.record("reload", "later"), false)
	end)

	helpers.it("forgets the open trail when the seams are replaced", function()
		local breadcrumb, state = scripted()
		breadcrumb.record("reload", "accepted")
		breadcrumb.configure_for_tests({ path = "/t/trail", open = function() error("unexpected") end })
		helpers.assert_eq(breadcrumb.record("reload", "later"), false)
		helpers.assert_eq(#state.opens, 1)
	end)

	helpers.it("stamps unknown when the clock raises or answers no number", function()
		for _, clock in ipairs({ function() error("no clock") end, function() return "12" end }) do
			local breadcrumb = load_breadcrumb()
			local open, state = fake_open()
			breadcrumb.configure_for_tests({ path = "/t/trail", open = open, clock = clock })
			helpers.assert_eq(breadcrumb.record("reload", "accepted"), true)
			helpers.assert_eq(state.text, { "accepted unknown\n" })
		end
	end)

	helpers.it("defaults to the native monotonic clock", function()
		local breadcrumb = load_breadcrumb()
		local open, state = fake_open()
		breadcrumb.configure_for_tests({ path = "/t/trail", open = open })
		local native = hs.timer.absoluteTime
		hs.timer.absoluteTime = function() return 42500000 end
		local ok = breadcrumb.record("reload", "accepted")
		hs.timer.absoluteTime = native
		helpers.assert_eq(ok, true)
		helpers.assert_eq(state.text, { "accepted 42.500\n" })
	end)
end)

helpers.describe("reload breadcrumb: boot line bound", function()
	helpers.it("appends at exactly the bound and refuses one byte more", function()
		local breadcrumb, state = scripted()
		state.size = 8192
		helpers.assert_eq(breadcrumb.record_boot(), true)
		helpers.assert_eq(state.opens, { { "/t/trail", "rb" }, { "/t/trail", "ab" } })
		helpers.assert_eq(state.whence, "end")
		helpers.assert_eq(state.text, { "boot 1.235\n" })
		helpers.assert_eq(state.closes, 2)
		state.size = 8193
		helpers.assert_eq(breadcrumb.record_boot(), false)
		helpers.assert_eq(#state.text, 1)
		helpers.assert_eq(state.closes, 3, "the probe handle is closed on refusal")
	end)

	helpers.it("writes nothing when the trail cannot be opened or measured", function()
		for _, fault in ipairs({ "open nil", "open throw", "seek", "seek nil" }) do
			local breadcrumb, state = scripted()
			state.fault = fault
			helpers.assert_eq(breadcrumb.record_boot(), false, fault)
			helpers.assert_eq(#state.opens, 1, fault)
		end
	end)

	helpers.it("opens no trail of its own", function()
		local breadcrumb = scripted()
		breadcrumb.record_boot()
		helpers.assert_eq(breadcrumb.record("reload", "later"), false)
	end)
end)

helpers.describe("reload breadcrumb: stage names and path", function()
	helpers.it("accepts 64 characters and refuses the other shapes with the caller's position", function()
		local breadcrumb = scripted()
		helpers.assert_eq(breadcrumb.record("reload", string.rep("a", 64)), false)
		for _, stage in ipairs({ "1abc", "_abc", "-abc", "abC", "a.b", 7, string.rep("a", 65) }) do
			local ok, err = pcall(function()
				local written = breadcrumb.record("reload", stage)
				return written
			end)
			helpers.assert_eq(ok, false, tostring(stage))
			helpers.assert_contains(err, "reload breadcrumb: invalid stage name " .. tostring(stage))
			helpers.assert_contains(err, "test_reload_breadcrumb_behaviour")
		end
	end)

	helpers.it("derives the default path from the home variable and writes nothing without it", function()
		local breadcrumb = load_breadcrumb()
		local opened = 0
		breadcrumb.configure_for_tests({ open = function() opened = opened + 1 end })
		local native, asked, home = os.getenv, nil, "/Users/someone/"
		os.getenv = function(name) asked = name; return home end
		local ok, err = pcall(function()
			helpers.assert_eq(breadcrumb.path(), "/Users/someone/" .. AppDirs.macos.relative .. "/"
				.. AppDirs.macos.reload_breadcrumb)
			helpers.assert_eq(asked, AppDirs.macos.base_env)
			home = nil
			helpers.assert_nil(breadcrumb.path())
			helpers.assert_eq(breadcrumb.record("reload", "accepted"), false)
			helpers.assert_eq(breadcrumb.record_boot(), false)
			helpers.assert_eq(opened, 0)
		end)
		os.getenv = native
		if not ok then error(err, 0) end
	end)
end)
