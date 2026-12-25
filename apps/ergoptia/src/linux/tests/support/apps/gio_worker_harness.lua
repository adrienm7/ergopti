--- tests/support/apps/gio_worker_harness.lua

--- ==============================================================================
--- MODULE: Gio Lookup Worker Harness
--- DESCRIPTION:
--- Runs the one-shot desktop entry worker over a fake runtime, FFI and output,
--- and restores the process globals it replaced.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_modules = require("tests.support.apps.module_overrides").with

local M = {}

--- Runs the worker file over a fake runtime, FFI and output.
--- @return table seen { status, out, loaded, asked, released, declared, runtime_path }
function M.run(case, WORKER)
	local path = assert(package.searchpath(WORKER, package.path))
	local chunk
	if case.chunkname then
		chunk = assert(loadstring(helpers.read_module_source(WORKER), case.chunkname))
	else
		chunk = assert(loadfile(path))
	end
	local seen = { out = {}, loaded = {}, released = {} }
	local info = { "info" }
	local ffi = {
		cdef = function(text)
			if case.cdef_fails then error("cdef") end
			seen.declared = text
		end,
		load = function(name)
			seen.loaded[#seen.loaded + 1] = name
			if case.missing == name then error("missing library") end
			if name == "gio.so" then
				return {
					g_desktop_app_info_new = function(desktop_id)
						seen.asked = desktop_id
						if case.new_fails then error("new") end
						if case.no_info then return nil end
						return info
					end,
					g_desktop_app_info_get_filename = function(value)
						assert(value == info, "the opened entry is read")
						if case.read_fails then error("read") end
						if case.filename == false then return nil end
						return { case.filename or "/a/e.desktop" }
					end,
				}
			end
			return { g_object_unref = function(value)
				if case.unref_fails then error("unref") end
				seen.released[#seen.released + 1] = value == info
			end }
		end,
		string = function(value) return value[1] end,
	}
	local runtime = case.runtime
	if runtime == nil then
		runtime = { network_runtime = { libraries = { gio = "gio.so", gobject = "gobject.so" } } }
	end
	local real = { arg = arg, exit = os.exit, write = io.write, flush = io.flush, loadfile = loadfile }
	rawset(_G, "arg", case.arg == nil and { "org.e" } or case.arg)
	rawset(_G, "loadfile", function(wanted)
		seen.runtime_path = wanted
		if case.runtime_missing then return nil, "no such file" end
		return function() return runtime end
	end)
	os.exit = function(code) seen.status = code; error("exit-sentinel", 0) end
	io.write = function(...)
		if case.write_raises then error("closed") end
		if case.write_fails then return nil, "full" end
		seen.out[#seen.out + 1] = table.concat({ ... })
		return true
	end
	io.flush = function()
		if case.flush_raises then error("flush") end
		if case.flush_fails then return nil, "full" end
		return true
	end
	local ok, err
	local provided = ffi
	if case.no_ffi then provided = false end
	with_modules({ ffi = provided }, function()
		ok, err = pcall(chunk)
	end)
	rawset(_G, "arg", real.arg)
	rawset(_G, "loadfile", real.loadfile)
	os.exit, io.write, io.flush = real.exit, real.write, real.flush
	if not ok and err ~= "exit-sentinel" then error(err, 0) end
	seen.root = path:match("^(.*)/apps/ui/[^/]+$")
	return seen
end

return M
