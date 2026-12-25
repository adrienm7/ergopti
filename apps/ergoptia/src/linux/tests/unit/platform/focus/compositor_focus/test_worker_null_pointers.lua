--- tests/unit/platform/focus/compositor_focus/test_worker_null_pointers.lua

--- ==============================================================================
--- MODULE: Compositor Focus Worker, Pointers GLib Did Not Give
--- DESCRIPTION:
--- NULL is a true value in LuaJIT: a main loop or an interface description GLib
--- could not give was used all the same. Each one now ends the worker in words,
--- before anything is registered on the session bus.
--- ==============================================================================

local helpers = require("tests.helpers")
if not pcall(require, "ffi") then return end
local real = require("ffi")

--- Runs the worker over native libraries that answer one NULL.
--- @param absent string The function that answers NULL.
--- @return boolean ok, string reason, table calls
local function run_without(absent)
	local calls = {}
	local something = real.cast("void *", real.new("char[1]"))
	local library = setmetatable({}, { __index = function(_, name)
		return function()
			calls[name] = true
			if name == absent then return real.cast("void *", 0) end
			if name == "g_variant_get_uint32" then return 1 end
			return something
		end
	end })
	local restore = helpers.keep_loaded({ "ffi" })
	package.loaded.ffi = setmetatable({ load = function() return library end, string = function() return "" end,
		C = { prctl = function() return 0 end, getppid = function() return 42 end } }, { __index = real })
	local loaded, worker = pcall(helpers.fresh_module, "platform.focus.compositor_focus_worker")
	local ok, reason
	if loaded then ok, reason = pcall(worker.run, "org.gnome.Shell", 42, 1000) end
	restore()
	assert(loaded, worker)
	return ok, tostring(reason), calls
end

helpers.describe("compositor focus worker: a pointer GLib did not give", function()
	for absent, reason in pairs({ g_main_loop_new = "main loop unavailable",
		g_dbus_node_info_lookup_interface = "interface description incomplete" }) do
		helpers.it("(null-pointer-refusal) ends in words without " .. absent, function()
			local ok, said, calls = run_without(absent)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(said, reason)
			helpers.assert_eq({ calls[absent], calls.g_dbus_connection_register_object, calls.g_main_loop_run }, { true, nil, nil })
		end)
	end
end)
