--- tests/meta/architecture/test_installed_source_reload_takeover.lua

--- ==============================================================================
--- MODULE: Installed Source Reload Takeover Guard
--- DESCRIPTION:
--- Pins how the native installed-source module hands its process-global owner
--- from one Lua VM to the next. The module cannot be compiled off macOS, so this
--- guard reads its source: each VM is stamped with a generation, a collected
--- owner is orphaned, and acquisition reclaims an earlier VM's owner once that
--- capture child is proven gone, naming every refusal.
---
--- ROOT CAUSE ENCODED: field report 2026-12-09 (v1.1.3). The owner lived in a
--- process-global that only a strict retirement released: its capture child had
--- to exit 0, 74 or 77. A child that ended otherwise after a reload (exit 70 or
--- a signal) kept the owner unreleased for the whole process, so every later
--- reload refused it, without a reason, and Karabiner stayed unadmitted.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Reads the native module source.
--- @return string source
local function native_source()
	local path = helpers.driver_root() .. "/" .. require("core.text.engine.repo_root").id_from_tree("tools.build", "owned-runtime-native/installed_physical_source.mm")
	local file = assert(io.open(path, "rb"), path)
	local text = file:read("*a")
	file:close()
	return text
end

--- Returns the body of one C function, from its signature to the next top-level brace.
--- @param source string Native source.
--- @param signature string Exact signature prefix.
--- @return string body
local function body(source, signature)
	local start = assert(source:find(signature, 1, true), signature)
	local finish = assert(source:find("\n}\n", start, true), signature .. " has no end")
	return source:sub(start, finish)
end

helpers.describe("installed source module: owner takeover across reloads", function()
	helpers.it("stamps each Lua VM once with a generation", function()
		local opener = body(native_source(), "extern \"C\" int luaopen_ergopti_installed_source_native(lua_State *state) {")
		helpers.assert_true(opener:find("LUA_REGISTRYINDEX, generation_key", 1, true) ~= nil)
		helpers.assert_true(opener:find("++generations", 1, true) ~= nil)
		helpers.assert_true(opener:find("if (!stamped)", 1, true) ~= nil, "a second open in one VM keeps its stamp")
	end)

	helpers.it("orphans an owner when its Lua handle is collected", function()
		local collect = body(native_source(), "int collect(lua_State *state)")
		helpers.assert_true(collect:find("orphan]", 1, true) ~= nil)
	end)

	helpers.it("reclaims an earlier VM's owner instead of refusing it forever", function()
		local acquire = body(native_source(), "int acquire(lua_State *state)")
		helpers.assert_true(acquire:find("active_owner.generation == generation", 1, true) ~= nil)
		helpers.assert_true(acquire:find("[active_owner reclaim]", 1, true) ~= nil)
		helpers.assert_true(acquire:find('lua_pushstring(state, "identity");', 1, true) ~= nil)
		-- Field report 2026-12-16: the identity refusal names the proof that failed, as a third value.
		helpers.assert_true(acquire:find("acquireRefusing:&check", 1, true) ~= nil)
		helpers.assert_true(acquire:find("lua_pushstring(state, check);", 1, true) ~= nil)
		helpers.assert_true(acquire:find("lua_pushnil(state); return 1;", 1, true) == nil,
			"every refusal names its reason")
	end)

	helpers.it("drops custody only once the exact capture child is gone", function()
		local reclaim = body(native_source(), "- (const char *)reclaim {")
		helpers.assert_true(reclaim:find("same_birth(now, _taskIdentity)", 1, true) ~= nil)
		helpers.assert_true(reclaim:find('return "retiring"', 1, true) ~= nil)
		helpers.assert_true(reclaim:find("_publisher->release()", 1, true) ~= nil)
	end)

	helpers.it("asks for the final retirement from hs.shutdownCallback before its inert return", function()
		local init = helpers.read_module_source("init")
		local callback = assert(init:find("local function shutdown_all_resources()", 1, true))
		local release = init:find("installed_source.shutdown_all", callback, true)
		local inert = assert(init:find("if _controlled_terminal_finalized then return end", callback, true))
		helpers.assert_true(release ~= nil and release < inert)
	end)
end)
