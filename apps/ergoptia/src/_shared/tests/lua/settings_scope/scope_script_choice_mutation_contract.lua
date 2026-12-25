--- _shared/tests/lua/settings_scope/scope_script_choice_mutation_contract.lua

--- ==============================================================================
--- MODULE: Script Choice Boundary Contract
--- DESCRIPTION:
--- Pins the owner of one `script.*` menu choice: where its value comes from, the
--- exact order of the writes a change makes on each driver, and which refused
--- step leaves the published choice as it was.
--- ==============================================================================

local ScopeOwner = require("settings.engine.scope.owner")
local ScriptChoice = require("settings.engine.scope.script_choice")

local PATH = "script.sample_choice"
local SUBJECT = "tests.virtual.script_choice_boundary"

--- Registers the vectors in a driver suite.

--- The refusal text without the source position the runtime puts before it.
local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end

--- Runs body with one loaded choice; `linux` gives its script scope the
--- transactional editor, else the macOS row rewrite.
local function with_choice(entry, linux, body)
	local previous = package.loaded[SUBJECT]
	local world = { calls = {}, stored = nil, refuse = {}, entry = entry }
	local function log(...)
		local parts = { ... }
		for index, part in ipairs(parts) do parts[index] = tostring(part) end
		world.calls[#world.calls + 1] = table.concat(parts, " ")
	end
	local function answer(name)
		if world.refuse[name] ~= nil then return world.refuse[name] end
		return true
	end
	local script_scope = {}
	if linux then
		script_scope.retry_edit = function(path) log("retry_edit", path); return answer("retry_edit") end
		script_scope.edit_setting = function(path, value)
			log("edit_setting", path, value)
			world.idle = world.scope.idle()
			return answer("edit_setting")
		end
	else
		script_scope.rewrite_configured = function(path, value) log("rewrite", path, value); return answer("rewrite") end
	end
	world.owner = ScriptChoice.new(PATH, SUBJECT, {
		new_scope = function(options) world.scope = ScopeOwner.new(options); world.options = options; return world.scope end,
		find_entry = function(path) world.asked = path; return world.entry end,
		storage = function()
			return {
				get = function(path, fallback) log("get", path); assert(fallback == nil, "the manifest owns the default"); return world.stored end,
				set = function(path, value) log("set", path, value); return answer("set") end,
			}
		end,
		script_scope = function() return script_scope end,
	})
	function world.take() local calls = world.calls; world.calls = {}; return calls end
	package.loaded[SUBJECT] = world.owner
	local called, failure = xpcall(body, debug.traceback, world.owner, world)
	package.loaded[SUBJECT] = previous
	if not called then error(failure, 0) end
end

local ENUM = { type = "enum", enum_values = { "standard", "large", "largest" }, default = "standard" }

--- Where the choice's value comes from.
local function read_cases(helpers)
	local eq = helpers.assert_eq
	helpers.it("reads the stored value, else the manifest's default", function()
		with_choice(ENUM, true, function(owner, world)
			eq({ world.options.name, rawequal(world.options.module, owner) }, { SUBJECT, true })
			eq(owner.get(), "standard")
			eq({ world.asked, world.take() }, { PATH, { "get " .. PATH } })
			world.stored = "largest"
			eq(owner.get(), "largest")
			world.stored = "retired"
			eq(owner.get(), "standard", "an unknown stored value reads as the default")
		end)
		for _, default in ipairs({ true, false }) do
			with_choice({ type = "boolean", default = default }, true, function(owner, world)
				eq(owner.get(), default)
				world.stored = not default
				eq(owner.get(), not default)
				world.stored = "true"
				eq(owner.get(), default)
			end)
		end
	end)

	helpers.it("raises for a declaration that is neither a boolean nor an enum", function()
		local message = "the features manifest declares neither a boolean nor an enum with its default first for " .. PATH
		for label, entry in pairs({
			absent = false, scalar = "enum", undefaulted = { type = "boolean", default = "yes" }, untyped = { default = true },
			valueless = { type = "enum", default = "a" }, listed = { type = "enum", enum_values = "a", default = "a" },
			unordered = { type = "enum", enum_values = { "a", "b" }, default = "b" },
		}) do
			with_choice(entry or nil, true, function(owner)
				eq(reason(helpers.assert_throws(owner.get, label)), message, label)
			end)
		end
	end)
end

--- What a change writes on each driver.
local function change_cases(helpers)
	local eq = helpers.assert_eq
	helpers.it("hands a Linux change to the transactional editor", function()
		with_choice(ENUM, true, function(owner, world)
			eq(owner.set("retired"), false)
			eq(world.take(), {}, "an undeclared value reaches no store")
			eq(owner.set("large"), true)
			eq(world.take(), { "retry_edit " .. PATH, "edit_setting " .. PATH .. " large" })
			eq({ world.idle, world.scope.generation() }, { true, 1 })
			world.stored = "large"
			eq(owner.get(), "large")
			world.stored = nil
			eq(owner.get(), "standard", "only the transaction publishes the value")
			world.take()
			for _, refusal in ipairs({ false, 1 }) do
				world.refuse.edit_setting = refusal
				eq(owner.set("large"), false)
			end
			world.take()
			world.refuse.retry_edit = false
			eq(owner.set("large"), false)
			eq({ world.take(), world.scope.generation() }, { { "retry_edit " .. PATH }, 3 })
		end)
	end)

	helpers.it("rewrites the row, then stores and publishes a macOS change", function()
		with_choice(ENUM, false, function(owner, world)
			eq(owner.set("retired"), false)
			world.refuse.rewrite = false
			eq(owner.set("large"), false)
			eq({ world.take(), owner.get() }, { { "rewrite " .. PATH .. " large" }, "standard" })
			world.take()
			world.refuse.rewrite = nil
			for _, refusal in ipairs({ false, 1 }) do
				world.refuse.set = refusal
				eq(owner.set("large"), false)
				eq(world.take(), { "rewrite " .. PATH .. " large", "set " .. PATH .. " large" })
				eq(owner.get(), "standard")
				world.take()
			end
			world.refuse.set = nil
			eq({ owner.set("large"), owner.get(), world.scope.generation() }, { true, "large", 4 })
			eq(world.take(), { "rewrite " .. PATH .. " large", "set " .. PATH .. " large" }, "the published value is not read again")
			eq({ owner._reset(), owner.get() }, { true, "standard" })
		end)
		with_choice({ type = "boolean", default = true }, false, function(owner)
			eq({ owner.set(false), owner.get() }, { true, false })
		end)
	end)

	helpers.it("refuses every ordinary change while a transaction holds the choice", function()
		for _, linux in ipairs({ true, false }) do
			with_choice(ENUM, linux, function(owner, world)
				local holder = { pending = function() return false end }
				eq(owner.scope_acquire(holder), true)
				eq({ owner.set("large"), owner._reset() }, { false, false })
				eq(world.take(), linux and { "retry_edit " .. PATH } or {})
				local receipt = owner.scope_capture(holder)
				eq(owner.scope_apply(holder, receipt, "retired"), false)
				eq({ owner.scope_apply(holder, receipt, "largest"), owner.get() }, { true, "largest" })
				eq({ owner.scope_restore(holder, receipt), owner.get() }, { true, "standard" })
			end)
		end
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("script choice owner (boundaries)", function()
		read_cases(helpers)
		change_cases(helpers)
	end)
end
