--- platform/focus/atspi_context_worker.lua
-- The application-owned child is invoked directly, without a global Lua init.
local literal_driver = os.getenv("ERGOPTI_LITERAL_DRIVER_ROOT")
if literal_driver and literal_driver ~= "" then
	local literal_shared = assert(os.getenv("ERGOPTI_LITERAL_SHARED_ROOT"), "literal shared root unavailable")
	assert(loadfile(literal_driver .. "/core/lifecycle/engine/literal_module_loader.lua"))().install(literal_driver, literal_shared, os.getenv("ERGOPTI_RUNTIME_PREFIX"), os.getenv("ERGOPTI_LITERAL_DIRECT") == "1" and "child-direct" or (os.getenv("ERGOPTI_LITERAL_DAEMON") == "1" and "daemon" or nil))
end


--- Captures one native field/frame/application observation in an owned child.
--- The parent owns the only deadline and process group; no nested timeout exists.
local M = {}

--- Answers one selected range, or why the field itself has none to give.
--- @param field table The native field receipt.
--- @param mode string "selection" or "span".
--- @param first string|nil Original inserted span start; for a selection, how much
---   text to read around the caret when there is none.
--- @param last string|nil Expected collapsed caret and inserted span end.
--- @return boolean completed
local function answer_selection(field, mode, first, last)
	assert(mode == "selection" or mode == "span", "unknown context worker operation")
	local span = mode == "span" and { first = tonumber(first), last = tonumber(last) } or nil
	local snapshot, conclusive, reason, around = require("platform.focus.atspi_focus")
		._get_native_selection_snapshot(field, span, mode == "selection" and tonumber(first) or nil)
	if conclusive ~= true or not (snapshot or reason) then os.exit(2) end
	local answer = { field = field, selection = snapshot, reason = not snapshot and reason or nil, around = around }
	io.write("SELECTION:" .. require("core.text.engine.json").encode(answer))
	return true
end

--- Runs one private native observation only in the directly owned CLI child.
--- @param bus string Native field bus.
--- @param path string Native field path.
--- @param role string Native field role.
--- @param shared string Canonical shared Lua source directory.
--- @param parent_pid string Exact native daemon process.
--- @param mode string|nil Explicit selection capture or the original context job.
--- @param first string|nil Original inserted span start; never replacement text.
--- @param last string|nil Expected collapsed caret and inserted span end.
--- @return boolean completed
function M.run(bus, path, role, shared, parent_pid, mode, first, last)
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	local root = assert(source:match("^(.*)/platform/focus/atspi_context_worker%.lua$"), "context worker source unavailable")
	assert(type(shared) == "string" and shared:sub(1, 1) == "/", "context worker shared source unavailable")
	if literal_driver then
		local resolver = assert(package.loaded["core.lifecycle.engine.literal_module_loader"])
		resolver.prepend({ { root, ".lua" }, { root, "/init.lua" },
			{ shared, ".lua" }, { shared, "/init.lua" } })
	else
		package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. shared .. "/?.lua;" .. shared .. "/?/init.lua;" .. package.path
	end
	require("core.logger.engine.shim").set_level("error")
	local ffi = require("ffi")
	ffi.cdef([[int getppid(void); int prctl(int option, ...);]])
	parent_pid = tonumber(parent_pid)
	local PR_SET_PDEATHSIG, SIGKILL = 1, 9
	-- Bind before native RPCs, then close the race where the original parent died.
	assert(parent_pid and parent_pid > 0 and parent_pid % 1 == 0, "context worker parent unavailable")
	assert(ffi.C.prctl(PR_SET_PDEATHSIG, ffi.cast("unsigned long", SIGKILL), 0, 0, 0) == 0, "parent lifetime binding failed")
	assert(tonumber(ffi.C.getppid()) == parent_pid, "context worker parent already exited")
	local Json = require("core.text.engine.json")
	local field = { bus = bus, path = path, role = tonumber(role) }
	if mode ~= nil then return answer_selection(field, mode, first, last) end
	local ok, context = pcall(function()
		local snapshot, conclusive = require("platform.focus.atspi_focus")._get_native_context_snapshot()
		if conclusive ~= true then return nil end
		return require("platform.focus.window_info")._privacy_context_from_snapshot(field, snapshot)
	end)
	if not ok or not context then os.exit(2) end
	io.write("CONTEXT:" .. Json.encode({ field = field, context = context }))
	return true
end

-- Requiring the adapter must not run a CLI job or change native ownership.
local invoked_source = debug.getinfo(1, "S").source:gsub("^@", "")
if type(arg) == "table" and arg[0] == invoked_source then M.run(arg[1], arg[2], arg[3], arg[4], arg[5], arg[6], arg[7], arg[8]) end

return M
