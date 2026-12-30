--- _shared/tests/lua/settings_scope/scope_script_runtime_mutation_contract.lua

--- ==============================================================================
--- MODULE: Script Scope Runtime Boundary Contract
--- DESCRIPTION:
--- Replays the capture, publication, inverse and release of the direct script rows
--- against a logged settings store and logged field owners: the exact call order,
--- the refusal of each step, and the withdrawal of the whole runtime once any
--- captured module, method or declaration is another one.
--- ==============================================================================

local Runtime = require("settings.engine.scope.script_scope_runtime")

local MODULES = { manifest = "menu.engine.manifest_reader", storage = "core.fs.adapters.storage", files = "core.fs.adapters.file_system" }
local STORAGE_METHODS = { "acquire_owned", "release_owned", "capture_owned", "publish_owned", "restore_owned", "forget_owned" }
local FIELD_METHODS = { "scope_acquire", "scope_release", "scope_capture", "scope_apply", "scope_restore", "scope_forget" }
local FILE_METHODS = { "read_with_status", "write", "write_if_unchanged", "delete" }

local helpers

local eq
--- The refusal text without the source position the runtime puts before it.
local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end
local function refuses(message, call, label)
	eq(reason(helpers.assert_throws(call, label)), message, label)
end

--- Builds the two owned rows `script.size` (enum) and `script.switch` (boolean).
local function build()
	local world = { calls = {}, refuse = {}, token = {}, saved = { size_alias = { present = true, value = "large" },
		switch_alias = { present = false } } }
	local function log(...)
		local parts = { ... }
		for index, part in ipairs(parts) do parts[index] = tostring(part) end
		world.calls[#world.calls + 1] = table.concat(parts, " ")
		if world.hook then world.hook(parts[1]) end
	end
	local function answer(key)
		if world.refuse[key] ~= nil then return world.refuse[key] end
		return true
	end
	world.entries = {
		["script.size"] = { path = "script.size", type = "enum", enum_values = { "standard", "large" }, platforms = { "mac", "tux" } },
		["script.switch"] = { path = "script.switch", type = "boolean", platforms = { "tux" } },
		["script.elsewhere"] = { path = "script.elsewhere", type = "boolean", platforms = { "win" } },
	}
	world.defaults = { ["script.size"] = "standard", ["script.switch"] = true, ["script.elsewhere"] = true }
	world.rows = {
		{ section = "script", key = "switch", delete = true }, { section = "script", key = "elsewhere", delete = true },
		{ section = "script", key = "size", value = "large" },
	}
	world.manifest = {
		direct_scope_plan = function(scope, mode)
			world.planned = { scope, mode }
			local rows = {}
			for index, row in ipairs(world.rows) do rows[index] = row end
			return { scope = scope, mode = mode, operations = rows, presets = { "preset" } }
		end,
		default_for = function(path) return world.defaults[path] end,
		find_declared_entry_by_path = function(path) return world.entries[path] end,
		find_entry_by_path = function() error("the declared lookup wins") end,
	}
	local receipt = { "storage receipt" }
	world.storage_receipt = receipt
	world.storage = {
		acquire_owned = function(owner, keys) log("storage.acquire", table.concat(keys, ",")); world.acquirer = owner; return answer("storage.acquire") end,
		release_owned = function(owner) log("storage.release"); world.releaser = owner; return answer("storage.release") end,
		capture_owned = function(token)
			log("storage.capture", token == world.token)
			if world.uncaptured then return world.uncaptured[1], world.uncaptured[2] end
			return receipt, world.saved
		end,
		publish_owned = function(token, held, cells, backup, files)
			log("storage.publish", token == world.token, held == receipt, backup, files == world.files)
			world.cells = cells
			return answer("storage.publish")
		end,
		restore_owned = function(token, held) log("storage.restore", token == world.token, held == receipt); return answer("storage.restore") end,
		forget_owned = function(token, held) log("storage.forget", token == world.token, held == receipt); return answer("storage.forget") end,
	}
	world.files = {}
	for _, method in ipairs(FILE_METHODS) do world.files[method] = function() error("the runtime reads no file") end end
	local function field(name)
		local held = { name .. " receipt" }
		return {
			scope_acquire = function() log(name .. ".acquire"); return answer(name .. ".acquire") end,
			scope_release = function() log(name .. ".release"); return answer(name .. ".release") end,
			scope_capture = function(token)
				log(name .. ".capture", token == world.token)
				if world.refuse[name .. ".capture"] ~= nil then return world.refuse[name .. ".capture"] end
				return held
			end,
			scope_apply = function(token, receipt_held, value)
				log(name .. ".apply", token == world.token, receipt_held == held, value)
				return answer(name .. ".apply")
			end,
			scope_restore = function(token, receipt_held) log(name .. ".restore", token == world.token, receipt_held == held); return answer(name .. ".restore") end,
			scope_forget = function(token, receipt_held) log(name .. ".forget", token == world.token, receipt_held == held); return answer(name .. ".forget") end,
		}
	end
	world.aliases = { ["script.size"] = { alias = "size_alias", native = field("size") },
		["script.switch"] = { alias = "switch_alias", native = field("switch") } }
	world.options = { token = world.token, storage_backup_path = function() return "settings.bak" end, manifest = world.manifest,
		platform = "tux", aliases = world.aliases, storage = world.storage, files = world.files }
	function world.take() local calls = world.calls; world.calls = {}; return calls end
	return world
end

--- Runs body with the world's modules registered as the live ones.
local function with_runtime(body, change)
	local world, previous = build(), {}
	if change then change(world) end
	for field, name in pairs(MODULES) do previous[name] = package.loaded[name]; package.loaded[name] = world[field] end
	local called, failure = pcall(function() body(Runtime.new(world.options), world) end)
	for _, name in pairs(MODULES) do package.loaded[name] = previous[name] end
	if not called then error(failure, 0) end
end

--- The plan of the direct rows.
local function plan_cases()
	helpers.describe("script scope plan (boundaries)", function()
		local function plan(world, only, aliases) return Runtime.plan(world.manifest, "tux", aliases or world.aliases, "clear", only) end

		helpers.it("keeps the direct rows this platform owns, and their sorted paths", function()
			local world = build()
			local planned, paths = plan(world)
			eq(planned, { scope = "global", mode = "clear", presets = { "preset" }, operations = { world.rows[1], world.rows[3] } })
			eq({ paths, world.planned }, { { "script.size", "script.switch" }, { "global", "clear" } })
			planned, paths = plan(world, { ["script.size"] = true, ["script.switch"] = 1 }, { ["script.size"] = world.aliases["script.size"] })
			eq({ planned.operations, planned.presets, paths }, { { world.rows[3] }, {}, { "script.size" } })
		end)

		helpers.it("lists the owned paths in order whatever the plan's own order is", function()
			local world, expected = build(), {}
			world.rows, world.aliases = {}, {}
			for _, key in ipairs({ "f", "b", "e", "a", "d", "c" }) do
				local path = "script." .. key
				world.rows[#world.rows + 1] = { section = "script", key = key, value = true }
				world.entries[path] = { path = path, type = "boolean", platforms = { "tux" } }
				world.aliases[path] = { alias = key, native = {} }
			end
			for _, key in ipairs({ "a", "b", "c", "d", "e", "f" }) do expected[#expected + 1] = "script." .. key end
			local planned, paths = plan(world)
			eq({ planned.operations, paths }, { world.rows, expected })
		end)

		helpers.it("refuses a row, an alias or a declaration without its counterpart", function()
			local function case(message, change, only)
				local world = build()
				change(world)
				refuses(message, function() plan(world, only) end)
			end
			refuses("script scope needs its native alias map", function() Runtime.plan(build().manifest, "tux", nil, "clear") end)
			case("script scope needs declaration metadata", function(world)
				world.manifest.find_declared_entry_by_path, world.manifest.find_entry_by_path = nil, nil
			end)
			case("script scope needs explicit platform metadata", function(world) world.entries["script.size"] = nil end)
			case("script scope needs explicit platform metadata", function(world) world.entries["script.size"].platforms = "tux" end)
			local unowned = "available direct scope row has no native owner: script.size"
			case(unowned, function(world) world.aliases["script.size"] = nil end)
			for _, alias in ipairs({ "", 3 }) do case(unowned, function(world) world.aliases["script.size"].alias = alias end) end
			case(unowned, function(world) world.aliases["script.size"].native = "size" end)
			local outside = "native script alias is outside the available direct declaration: "
			case(outside .. "script.elsewhere", function(world) world.aliases["script.elsewhere"] = world.aliases["script.size"] end)
			case(outside .. "script.size", function() end, { ["script.switch"] = true })
			local mismatch = "script scope value does not match its declaration: "
			case(mismatch .. "script.size", function(world) world.rows[3].value = "huge" end)
			case(mismatch .. "script.size", function(world) world.rows[3].value = 3 end)
			case(mismatch .. "script.switch", function(world) world.defaults["script.switch"] = "true" end)
			local undeclared = "script enum declaration has no explicit values"
			case(undeclared, function(world) world.entries["script.size"].enum_values = nil end)
			case(undeclared, function(world) world.entries["script.size"].enum_values = {} end)
			case("script scalar owner has unsupported declaration metadata", function(world) world.entries["script.size"].type = "number" end)
		end)

		helpers.it("accepts a string row and a reader without the declared lookup", function()
			local world = build()
			world.entries["script.size"] = { path = "script.size", type = "string", platforms = { "tux" } }
			world.manifest.find_entry_by_path, world.manifest.find_declared_entry_by_path = world.manifest.find_declared_entry_by_path, nil
			eq(#plan(world).operations, 2)
			world.entries["script.size"] = { path = "script.size", type = "enum", enum_values = { "large" }, platforms = { "tux" } }
			eq(#plan(world).operations, 2, "one declared value is enough")
		end)
	end)
end

--- Every way the captured context can become another one.
local function changes()
	local list = {}
	for field, name in pairs(MODULES) do
		list["module " .. field] = function(world)
			local copy = {}
			for key, value in pairs(world[field]) do copy[key] = value end
			package.loaded[name] = copy
		end
	end
	local function replaced(label, owner_of, methods)
		for _, method in ipairs(methods) do
			list[label .. " " .. method] = function(world)
				local owner = owner_of(world)
				local original = owner[method]
				owner[method] = function(...) return original(...) end
			end
		end
	end
	replaced("files", function(world) return world.files end, FILE_METHODS)
	replaced("storage", function(world) return world.storage end, STORAGE_METHODS)
	replaced("manifest", function(world) return world.manifest end,
		{ "direct_scope_plan", "default_for", "find_declared_entry_by_path", "find_entry_by_path" })
	replaced("field", function(world) return world.aliases["script.switch"].native end, FIELD_METHODS)
	local function copied(source)
		local copy = {}
		for key, value in pairs(source) do copy[key] = value end
		return copy
	end
	list.descriptor = function(world) world.aliases["script.size"] = copied(world.aliases["script.size"]) end
	list.alias = function(world) world.aliases["script.size"].alias = "other_alias" end
	list.native = function(world) world.aliases["script.size"].native = copied(world.aliases["script.size"].native) end
	list.entry = function(world) world.entries["script.size"] = copied(world.entries["script.size"]) end
	list.kind = function(world) world.entries["script.size"].type = "string" end
	list.path = function(world) world.entries["script.size"].path = "script.other" end
	list.platform_added = function(world) table.insert(world.entries["script.switch"].platforms, "mac") end
	list.platform_removed = function(world) table.remove(world.entries["script.size"].platforms, 1) end
	list.platform_dropped = function(world) table.remove(world.entries["script.size"].platforms) end
	list.platforms_gone = function(world) world.entries["script.size"].platforms = nil end
	list.platforms_number = function(world) world.entries["script.size"].platforms = 3 end
	list.platforms_text = function(world) world.entries["script.size"].platforms = "tux" end
	list.values_added = function(world) world.entries["script.size"].enum_values[3] = "largest" end
	list.values_changed = function(world) world.entries["script.size"].enum_values[2] = "huge" end
	list.values_invented = function(world) world.entries["script.switch"].enum_values = {} end
	list.values_gone = function(world) world.entries["script.size"].enum_values = nil end
	list.default = function(world) world.defaults["script.size"] = "large" end
	return list
end

--- Owners, fences and the plan of the runtime.
local function owner_cases()
	helpers.it("refuses incomplete native owners", function()
		local owner = "script scope needs its native token and backup owner"
		refuses(owner, function() Runtime.new("options") end)
		local function case(message, change)
			local world = build()
			change(world)
			refuses(message, function() Runtime.new(world.options) end, message)
		end
		case(owner, function(world) world.options.token = "token" end)
		case(owner, function(world) world.options.storage_backup_path = "settings.bak" end)
		case("script scope needs its native file owner", function(world) world.options.files = nil end)
		for _, method in ipairs(STORAGE_METHODS) do
			case("script settings owner lacks " .. method, function(world) world.storage[method] = nil end)
		end
		for _, method in ipairs(FIELD_METHODS) do
			case("script field owner lacks " .. method, function(world) world.aliases["script.switch"].native[method] = nil end)
		end
		case("script settings alias belongs to multiple declared rows",
			function(world) world.aliases["script.switch"].alias = "size_alias" end)
	end)

	helpers.it("fences the store first, then each field in path order", function()
		with_runtime(function(runtime, world)
			eq({ #runtime.fences, world.planned }, { 3, { "global", "clear" } }, "the owned rows are those of a clear")
			local claimant = {}
			for index = 1, 3 do eq(runtime.fences[index].acquire(claimant), true) end
			for index = 3, 1, -1 do eq(runtime.fences[index].release(claimant), true) end
			eq({ rawequal(world.acquirer, claimant), rawequal(world.releaser, claimant) }, { true, true })
			eq(world.take(), { "storage.acquire size_alias,switch_alias", "size.acquire", "switch.acquire", "switch.release", "size.release",
				"storage.release" })
			world.refuse["storage.acquire"] = false
			eq(runtime.fences[1].acquire(claimant), false)
		end)
	end)

	helpers.it("plans only its own scope and edits", function()
		with_runtime(function(runtime, world)
			local planned, paths = runtime.manifest.scope_plan("global", "recommended")
			eq({ #planned.operations, #planned.presets, paths, world.planned }, { 2, 1, { "script.size", "script.switch" }, { "global", "recommended" } })
			refuses("script owner cannot acquire another scope", function() runtime.manifest.scope_plan("llm", "clear") end)
		end)
		with_runtime(function(runtime)
			local planned = runtime.manifest.scope_plan("global", "clear")
			eq({ #planned.operations, #planned.presets }, { 1, 0 })
		end, function(world)
			world.aliases["script.switch"], world.options.only = nil, { ["script.size"] = true }
		end)
	end)
end

--- The order of a capture, its publication and its inverse.
local function order_cases()
	helpers.it("captures, publishes, restores and forgets in one exact order", function()
		with_runtime(function(runtime, world)
			eq(runtime.forget(), true, "nothing is captured yet")
			eq(runtime.apply(nil, {}), false)
			local snapshot = runtime.capture(nil, { content = '[script]\nsize = "large"\n' })
			eq(snapshot, { storage = world.storage_receipt, fields = { ["script.size"] = { "size receipt" }, ["script.switch"] = { "switch receipt" } } })
			eq(world.take(), { "storage.capture true", "size.capture true", "switch.capture true" })
			eq(runtime.apply(nil, world.rows and { world.rows[1], world.rows[3] }), true)
			eq(world.cells, { size_alias = { present = true, value = "large" }, switch_alias = { present = true, value = true } })
			eq(world.take(), { "storage.publish true true settings.bak true", "size.apply true true large", "switch.apply true true true" })
			eq(runtime.apply(nil, { { section = "script", key = "switch", value = false } }), true)
			eq({ world.cells, world.take() }, { { switch_alias = { present = true, value = false } },
				{ "storage.publish true true settings.bak true", "switch.apply true true false" } }, "an unselected field is not written")
			eq(runtime.restore(snapshot), true)
			eq(world.take(), { "switch.restore true true", "size.restore true true", "storage.restore true true" })
			eq(runtime.forget(), true)
			eq(world.take(), { "size.forget true true", "switch.forget true true", "storage.forget true true" })
			eq({ runtime.forget(), runtime.apply(nil, {}), world.take() }, { true, false, {} }, "a forgotten capture is spent")
		end)
	end)

	helpers.it("stops at the first step its owner does not acknowledge", function()
		for _, refusal in ipairs({ false, 1 }) do
			with_runtime(function(runtime, world)
				local snapshot = runtime.capture(nil, nil)
				local rows = { world.rows[1], world.rows[3] }
				world.take()
				world.refuse = { ["storage.publish"] = refusal }
				eq({ runtime.apply(nil, rows), #world.take() }, { false, 1 })
				world.refuse = { ["size.apply"] = refusal }
				eq({ runtime.apply(nil, rows), #world.take() }, { false, 2 })
				world.refuse = { ["switch.restore"] = refusal }
				eq({ runtime.restore(snapshot), world.take() }, { false, { "switch.restore true true" } })
				world.refuse = { ["storage.restore"] = refusal }
				eq({ runtime.restore(snapshot), #world.take() }, { false, 3 })
				world.refuse = { ["size.forget"] = refusal }
				eq({ runtime.forget(), world.take() }, { false, { "size.forget true true" } })
				world.refuse = { ["storage.forget"] = refusal }
				eq({ runtime.forget(), #world.take() }, { false, 3 })
				world.refuse = {}
				eq({ runtime.forget(), #world.take() }, { true, 3 }, "a refused release stays owed")
			end)
		end
		with_runtime(function(runtime, world)
			eq({ runtime.restore(nil), runtime.restore({}), runtime.restore({ fields = 3 }) }, { false, false, false })
			eq(world.take(), {})
		end)
	end)

	helpers.it("refuses an unacknowledged capture and keeps the former one", function()
		with_runtime(function(runtime, world)
			for _, uncaptured in ipairs({ { nil, world.saved }, { {}, nil }, { "receipt", world.saved }, { {}, "stored" } }) do
				world.uncaptured = uncaptured
				eq(runtime.capture(nil, nil), nil)
			end
			eq(world.take(), { "storage.capture true", "storage.capture true", "storage.capture true", "storage.capture true" })
			world.uncaptured, world.refuse["size.capture"] = nil, false
			eq({ runtime.capture(nil, nil) == nil, world.take() }, { true, { "storage.capture true", "size.capture true" } })
			eq(runtime.apply(nil, {}), false, "no capture was completed")
		end)
	end)
end

--- Refused sources and rows.
local function refusal_cases()
	helpers.it("refuses an incomplete or invalid source before any field", function()
		local function case(message, content, change, allowed)
			with_runtime(function(runtime, world)
				if change then change(world) end
				if message then refuses(message, function() runtime.capture(nil, { content = content }) end, content)
				else eq(type(runtime.capture(nil, { content = content })), "table", content) end
			end, function(world) world.options.allow_invalid_source = allowed end)
		end
		local mismatch = "script scope value does not match its declaration: "
		case("script source is not valid TOML", "[script\n")
		case("script scope source crosses a scalar", "script = 3\n")
		case(mismatch .. "script.size", '[script]\nsize = "huge"\n')
		case(mismatch .. "script.switch", "[script]\nswitch = 1\n")
		case(mismatch .. "script.size", "", function(world) world.saved.size_alias.value = "huge" end)
		case("script native source is incomplete", "", function(world) world.saved.size_alias = nil end)
		case("script native source is incomplete", "", function(world) world.saved.switch_alias = { present = 1 } end)
		case(nil, "", function(world) world.saved.size_alias = { present = false, value = "huge" } end)
		case(nil, "[other]\nkey = 1\n")
		case(nil, "[script]\nswitch = false\n")
		case(nil, '[script]\nsize = "huge"\n', function(world) world.saved.size_alias.value = "huge" end, true)
	end)

	helpers.it("refuses a row it does not own, a repeated one and an invalid value", function()
		with_runtime(function(runtime, world)
			runtime.capture(nil, nil)
			world.take()
			local size = { section = "script", key = "size", value = "large" }
			refuses("script transaction attempted an unowned row", function() runtime.apply(nil, { { section = "script", key = "elsewhere", value = true } }) end)
			refuses("script transaction repeated an owned row", function() runtime.apply(nil, { size, size }) end)
			refuses("script scope value does not match its declaration: script.size",
				function() runtime.apply(nil, { { section = "script", key = "size", value = "huge" } }) end)
			eq(world.take(), {}, "nothing is published")
		end)
	end)
end

--- A captured owner or declaration replaced.
local function withdrawal_cases()
	helpers.it("withdraws every entry once a captured owner or declaration is another one", function()
		for label, change in pairs(changes()) do
			with_runtime(function(runtime, world)
				runtime.capture(nil, nil)
				world.take()
				change(world)
				eq({ runtime.fences[1].acquire({}), runtime.capture(nil, nil) == nil, runtime.apply(nil, {}) }, { false, true, false }, label)
				eq(world.take(), {}, label)
			end)
		end
	end)

	helpers.it("notices a change made while the store or a field answers", function()
		local function during(call, port, expected)
			with_runtime(function(runtime, world)
				runtime.capture(nil, nil)
				world.take()
				world.hook = function(seen)
					if seen == port then world.hook = nil; world.defaults["script.size"] = "large" end
				end
				local rows = { { section = "script", key = "size", value = "large" }, { section = "script", key = "switch", value = true } }
				local answer
				if call == "capture" then answer = runtime.capture(nil, nil) == nil else answer = runtime.apply(nil, rows) == false end
				eq({ answer, #world.take() }, { true, expected }, call .. " " .. port)
			end)
		end
		during("capture", "storage.capture", 1)
		during("capture", "size.capture", 2)
		during("capture", "switch.capture", 3)
		during("apply", "storage.publish", 1)
		during("apply", "size.apply", 2)
		during("apply", "switch.apply", 3)
	end)

	helpers.it("keeps the captures of two runtimes apart", function()
		with_runtime(function(first, world)
			first.capture(nil, nil)
			local second = Runtime.new(world.options)
			eq({ second.apply(nil, {}), second.forget() }, { false, true })
			eq(first.apply(nil, {}), true)
		end)
	end)
end

--- The captured runtime.
local function runtime_cases()
	helpers.describe("script scope runtime (boundaries)", function()
		owner_cases()
		order_cases()
		refusal_cases()
		withdrawal_cases()
	end)
end

--- Registers the vectors in a driver suite.
--- @param driver table Driver test API.
return function(driver)
	helpers = driver
	eq = helpers.assert_eq
	plan_cases()
	runtime_cases()
end
