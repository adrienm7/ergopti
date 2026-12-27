--- tests/unit/diagnostics/bench/test_layout_export_steps.lua

--- ==============================================================================
--- MODULE: Layout Export Step Scripts Unit Tests
--- DESCRIPTION:
--- Runs the two repository scripts that perform one layout export step over the
--- shared tree they are given (tools/lib/layouts), with a synthetic shared tree:
--- what they read, what they write and how they refuse.
--- ==============================================================================

local helpers = require("tests.helpers")
local Spawned = require("tests.lua.tools.spawned_script")

local checkout = Spawned.checkout(helpers.driver_root(), "ergoptia.linux")
local ADAPTER = Spawned.tool(checkout, "lib/layouts/layout_source_export.lua")
local HOST = Spawned.tool(checkout, "lib/layouts/layout_export_host_step.lua")

local JSON = [==[
return {
	decode = function(text)
		if text == "" then return nil end
		return { text = text }
	end,
	encode = function(value) return "encoded:" .. value end,
}
]==]

local ADAPTER_FILES = {
	["core/text/engine/json.lua"] = JSON,
	["layouts/engine/composer/source_export/init.lua"] = [==[
local function step(name)
	return function(input)
		if input.text == "boom" then error("no " .. name .. " of that", 0) end
		return name .. " of " .. input.text
	end
end
return { read = step("read"), xkb = step("xkb") }
]==],
}

local HOST_FILES = {
	["layouts/data/defaults.json"] = "the bounds",
	["core/text/engine/json.lua"] = JSON,
	["core/lifecycle/engine/compat/utf8.lua"] = "return { install = function() SHIM = 'installed' end }",
	["layouts/engine/composer/export_step.lua"] = [==[
return {
	settings = function(decoded)
		if BAD_SETTINGS then return nil, "refused" end
		return { from = decoded.text }
	end,
	run = function(settings, step, input)
		if input == "refused" then return { ok = false, code = "too_large", detail = "40 MiB" } end
		return { ok = true, output = table.concat({ settings.from, step, input, tostring(SHIM) }, "|") }
	end,
}
]==],
	["layouts/engine/manager_bridge/init.lua"] = [==[
local M = {}
function M.new(ports)
	assert(ports.editor_window == true, "the editor window")
	local registry = ports.registry
	assert(registry.snapshot().platform == "test" and next(registry.snapshot().installed) == nil, "snapshot")
	local refreshed
	registry.refresh(function(answer) refreshed = answer end)
	assert(refreshed and next(refreshed) == nil, "refresh answers nothing")
	assert(next(ports.strings()) == nil, "no strings")
	ports.open_url("x")
	ports.close()
	ports.log("x")
	return { on_message = function(message)
		assert(message.action == "lua_export" and message.request == 1, "the export request")
		if message.input == "unhandled" then return false end
		if message.input == "silent" then return true end
		registry.source_export_step({ step = message.step, input = message.input }, function(payload)
			local name = message.input == "misnamed" and "other" or "luaExportResult"
			assert(ports.push(name, payload) == true, "the page takes the push")
		end)
		return true
	end }
end
return M
]==],
}

local function run(script, files, args, stdin, setup)
	local tree = Spawned.tree(files)
	local call = {}
	for index, value in ipairs(args) do call[index] = value == "ROOT" and tree.root or value end
	local result = Spawned.run({ script = script, args = call, stdin = stdin, setup = setup })
	tree.remove()
	return result
end

helpers.describe("layout source export adapter", function()
	helpers.it("writes the named step's result of the input read from stdin", function()
		for _, step in ipairs({ "read", "xkb" }) do
			local result = run(ADAPTER, ADAPTER_FILES, { "ROOT", step }, "a layout\nof two lines")
			helpers.assert_eq(result.status, 0, result.err)
			helpers.assert_eq(result.out, "encoded:" .. step .. " of a layout\nof two lines")
			helpers.assert_eq(result.err, "")
		end
	end)

	helpers.it("answers a failed step on stderr with status 2", function()
		local result = run(ADAPTER, ADAPTER_FILES, { "ROOT", "read" }, "boom")
		helpers.assert_eq(result.status, 2)
		helpers.assert_eq(result.err, "no read of that\n")
		helpers.assert_eq(result.out, "")
		local undecoded = run(ADAPTER, ADAPTER_FILES, { "ROOT", "read" }, "")
		helpers.assert_eq(undecoded.status, 2)
		helpers.assert_true(undecoded.err:find("assertion failed", 1, true) ~= nil, undecoded.err)
	end)

	helpers.it("refuses any other command line with its usage", function()
		for _, args in ipairs({ {}, { "ROOT" }, { "ROOT", "write" }, { "ROOT", "read", "more" } }) do
			local result = run(ADAPTER, ADAPTER_FILES, args, "x")
			helpers.assert_eq(result.status, 3, table.concat(args, " "))
			-- The usage stands alone, without the script's own position.
			helpers.assert_eq(result.err:match("^[^\n]*"),
				"usage: lua layout_source_export.lua <shared root> <read|xkb>")
			helpers.assert_eq(result.out, "")
		end
	end)
end)

helpers.describe("layout export step as the app hosts run it", function()
	helpers.it("writes what the bridge pushed for the step, with the shipped bounds", function()
		local result = run(HOST, HOST_FILES, { "ROOT", "xkb" }, "keys\nand layers")
		helpers.assert_eq(result.status, 0, result.err)
		helpers.assert_eq(result.out, "the bounds|xkb|keys\nand layers|installed")
	end)

	helpers.it("installs no UTF-8 shim where the interpreter has the library", function()
		local result = run(HOST, HOST_FILES, { "ROOT", "read" }, "keys", "utf8 = {}")
		helpers.assert_eq(result.status, 0, result.err)
		helpers.assert_eq(result.out, "the bounds|read|keys|nil")
	end)

	helpers.it("fails when the bridge does not answer the step", function()
		for _, input in ipairs({ "unhandled", "silent", "misnamed" }) do
			local result = run(HOST, HOST_FILES, { "ROOT", "read" }, input)
			helpers.assert_eq(result.status, 1, input .. result.err)
			helpers.assert_eq(result.err, "the bridge refused the export step\n", input)
			helpers.assert_eq(result.out, "", input)
		end
		local refused = run(HOST, HOST_FILES, { "ROOT", "read" }, "refused")
		helpers.assert_eq(refused.status, 1)
		helpers.assert_eq(refused.err, "too_large: 40 MiB\n")
		helpers.assert_eq(refused.out, "")
	end)

	helpers.it("refuses shipped bounds the step cannot use", function()
		local result = run(HOST, HOST_FILES, { "ROOT", "read" }, "keys", "BAD_SETTINGS = true")
		helpers.assert_eq(result.status, 3)
		helpers.assert_true(result.err:find("refused", 1, true) ~= nil, result.err)
	end)

	helpers.it("refuses a missing root or step with its usage", function()
		for _, args in ipairs({ {}, { "ROOT" } }) do
			local result = run(HOST, HOST_FILES, args, "x")
			helpers.assert_eq(result.status, 2)
			helpers.assert_eq(result.err, "usage: layout_export_host_step.lua <shared root> <read|xkb> < input.json\n")
		end
	end)
end)
