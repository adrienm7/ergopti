--- tests/unit/diagnostics/ui/test_notification_constructor_fixture.lua

--- ==============================================================================
--- MODULE: Notification Constructor Fixture Refusal Controls
--- DESCRIPTION:
--- Runs the constructor-only notification fixture whole against controlled
--- ports. A wrong runtime, getter, registry or any delivery must fail its case
--- and exit 1, and the fixture must restore what it guarded and unregister only
--- the callbacks it registered itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local PathTable = require("tests.support.diagnostics.path_table")
local Ports = require("tests.support.diagnostics.controlled_ports")
local driver = helpers.driver_root():gsub("[/\\]$", "")
local RepoPaths = require("core.text._generated.repo_paths")
local ids = RepoPaths.ids
local repo = driver:sub(1, #driver - #ids["ergoptia.macos"] - 1)
local SCRIPT = repo .. "/" .. ids.tools .. "/diagnostics/native_notification_constructors/fixture.lua"
local APP = RepoPaths.products["app.display"]

local CASES = {
	"authenticated_native_notify_runtime", "exact_source_pins_before", "native_callback_caption_body_options",
	"native_nil_callback_empty_label", "native_default_label_and_payload",
	"callback_registry_preserves_exact_function", "owned_callback_unregister_readback",
	"constructor_only_no_delivery", "exact_source_pins_after",
}
-- Digest of the packaged hs.notify Lua source of the pinned runtime.
local NOTIFY_DIGEST = "e1559c20e0b695dfd185807575e4ecb9accce0dabdfd7a0bff87066bf10f34d1"
local GUARDED = { "send", "schedule", "withdraw", "show", "withdrawAll", "withdrawAllScheduled", "unregisterall" }

--- Builds hs.notify: its registry, its object metatable and its constructor.
local function notify_port(world)
	local registry = { n = 1, [1] = { "foreign-tag", function() end } }
	world.foreign = registry[1]
	local metatable = {}
	metatable.__index = metatable
	local getters = { title = "title", subTitle = "subTitle", informativeText = "informativeText",
		autoWithdraw = "autoWithdraw", alwaysPresent = "alwaysPresent", withdrawAfter = "withdrawAfter",
		getFunctionTag = "tag" }
	for method, field in pairs(getters) do
		metatable[method] = Ports.native(function(note) return world.fault("read", note, field, world.notes[note][field]) end)
	end
	metatable.delivered = Ports.native(function(note) return world.fault("delivered", world.notes[note]) or false end)
	for _, name in ipairs({ "send", "schedule", "withdraw" }) do metatable[name] = function() return "native " .. name end end
	local notify = { registry = registry, _new = Ports.native(function() end) }
	for _, name in ipairs({ "show", "withdrawAll", "withdrawAllScheduled", "unregisterall" }) do
		notify[name] = function() return "native " .. name end
	end
	notify.unregister = function(tag)
		world.unregistered[#world.unregistered + 1] = tag
		if world.fault("unregister", tag) then return end
		for key, entry in pairs(registry) do
			if key ~= "n" and entry[1] == tag then registry[key] = nil end
		end
	end
	local construct = function(callback, properties)
		local value = assert(io.tmpfile()); assert(value:close())
		debug.setmetatable(value, metatable)
		local count = #world.order + 1
		local note = { tag = "tag-" .. count, userdata = value }
		for key, field in pairs(properties) do note[key] = field end
		world.order[count], world.notes[value] = note, note
		registry.n = registry.n + 1
		registry[registry.n] = { note.tag, callback }
		world.fault("registered", note, callback)
		return value
	end
	notify.new = assert(load("local body = ... return function(...) local note = body(...) return note end",
		"@/runtime/notify.lua"))(construct)
	return notify, metatable
end

--- Doubles the product notifier: caption, defaults and the one constructor call.
local function notifier(world)
	return { new = function(callback, properties)
		local payload = { autoWithdraw = true, alwaysPresent = true, withdrawAfter = 5 }
		for key, value in pairs(properties) do payload[key] = value end
		local label = properties.title or ""
		payload.title = label == "" and APP or APP .. " — " .. label
		world.fault("payload", payload, properties)
		local note = world.env.hs.notify.new(callback, payload)
		return world.fault("returned", note, callback) or note
	end }
end

local function run(faults)
	local world = { faults = faults or {}, notes = {}, order = {}, unregistered = {}, files = {}, sealed = {} }
	world.fault = function(name, ...)
		local hook = world.faults[name]
		if hook then return hook(world, ...) end
		-- A read hook that is absent keeps the native value.
		if name == "read" then return select(3, ...) end
	end
	world.input = { source_root = "/frozen", receipt = "/own/receipt.json", source_sha = "sha-1", nonce = "n-1",
		native_notify_source = "/runtime/notify.lua", source_hashes = { ["one.lua"] = "digest of /frozen/one.lua" } }
	world.fault("input", world.input)
	local notify, metatable = notify_port(world)
	world.notify, world.metatable, world.new = notify, metatable, notify.new
	world.originals = {}
	for _, name in ipairs(GUARDED) do world.originals[name] = metatable[name] or notify[name] end
	local hs = { notify = notify, processInfo = { processID = 31 },
		getObjectMetatable = function(name) assert(name == "hs.notify"); return metatable end,
		fs = { pathToAbsolute = function(path) return path end },
		hash = { SHA256 = function(bytes)
			if bytes == "notify bytes" then return NOTIFY_DIGEST end
			return "digest of " .. bytes
		end },
		json = {
			decode = function() return world.input end,
			encode = function(value) world.sealed[#world.sealed + 1] = value; return tostring(#world.sealed) end,
		},
		timer = { doAfter = function(delay, callback) world.later = { delay = delay, callback = callback } end } }
	local env = setmetatable({ hs = hs, __INPUT_JSON__ = "input", _VERSION = "Lua 5.4" }, { __index = _G })
	env._G, world.env = env, env
	env.dofile = PathTable.dofile(world.input.source_root)
	env.io = { open = function(path, mode)
		assert(mode == "rb" or mode == "wb", "invalid native file mode")
		if world.fault("open", path) then return nil end
		return {
			read = function(_, format)
				assert(format == "*a" or format == "a", "invalid native read format")
				return path == "/runtime/notify.lua" and "notify bytes" or path
			end,
			write = function(self, text)
				if world.fault("write", path) then return nil end
				world.files[path] = text
				return self
			end,
			close = function()
				if world.fault("close", path) then return nil end
				return true
			end,
		}
	end }
	env.os = {
		rename = function(from, to)
			if world.fault("rename", from) then return false end
			world.files[to], world.files[from] = world.files[from], nil
			return true
		end,
		exit = function(code) world.exit = code end,
	}
	env.package = { path = "kept" }
	env.require = function(name)
		if name == "core.text._generated.repo_paths" then return RepoPaths end
		assert(name == "platform.focus.application_notifier", "unexpected module " .. name)
		return notifier(world)
	end
	world.fault("prepare", env)
	assert(loadfile(SCRIPT, "t", env))()
	local text = world.files["/own/receipt.json"]
	return text and world.sealed[tonumber(text)], world
end

--- Lists the cases a run reports as failed.
local function failed(receipt)
	local names = {}
	for _, entry in ipairs(receipt.cases) do
		if entry.status ~= "passed" then names[#names + 1] = entry.id end
	end
	return names
end

local function exit_code(world)
	helpers.assert_eq(world.later.delay, 0.01)
	helpers.assert_nil(world.exit)
	world.later.callback()
	return world.exit
end

helpers.describe("notification constructor fixture healthy run", function()
	helpers.it("publishes every case passed without delivering anything, and exits 0", function()
		local receipt, world = run()
		helpers.assert_eq(failed(receipt), {})
		local names = {}
		for index, entry in ipairs(receipt.cases) do names[index] = entry.id end
		helpers.assert_eq(names, CASES)
		receipt.cases = nil
		helpers.assert_eq(receipt, {
			schema = 1, contract = "macos-native-application-notification-constructors", source_sha = "sha-1",
			nonce = "n-1", pid = 31, source_hashes = world.input.source_hashes,
			counts = { passed = 9, failed = 0, skipped = 0 },
			scope = { constructor_only = true, notification_delivery = false, callback_invocation = false,
				gc_native_destruction_verified = false, user_configuration_modified = false },
			forbidden_attempts = 0, callback_invocations = 0, owned_tags_remaining = 0,
			input_properties_unchanged = true,
		})
		helpers.assert_eq(exit_code(world), 0)
		helpers.assert_nil(world.files["/own/receipt.json.partial"])
	end)

	helpers.it("restores the constructor and every guarded delivery port", function()
		local _, world = run()
		helpers.assert_true(world.notify.new == world.new)
		for _, name in ipairs(GUARDED) do
			helpers.assert_true((world.metatable[name] or world.notify[name]) == world.originals[name], name)
		end
		local frozen = "/frozen/" .. ids["ergoptia.macos"]:match("^(.*/)")
		helpers.assert_eq(world.env.package.path, frozen .. "macos/?.lua;" .. frozen .. "common/?.lua;kept")
	end)

	helpers.it("leaves a registration it did not make where it is", function()
		local _, world = run()
		helpers.assert_true(world.notify.registry[1] == world.foreign)
		for _, tag in ipairs(world.unregistered) do helpers.assert_true(tag ~= "foreign-tag") end
		-- A constructor without a callback registers nothing this fixture owns.
		for key, entry in pairs(world.notify.registry) do
			if key ~= "n" then helpers.assert_true(entry == world.foreign or entry[2] == nil) end
		end
	end)
end)

--- Alters what one getter of one constructed notification reports.
local function reads(number, field, value)
	return { read = function(world, note, asked, actual)
		if world.notes[note] == world.order[number] and asked == field then return value end
		return actual
	end }
end

local CAPTION, NIL_CASE, DEFAULT = CASES[3], CASES[4], CASES[5]

--- Delivery attempted from inside the product constructor.
local function delivers(port, name)
	return { payload = function(world)
		local container = port == "object" and world.metatable or world.notify
		pcall(container[name])
	end }
end

local FAULTS = {
	-- A constructor that is the runtime's main chunk is not the packaged function.
	{ { CASES[1] }, { prepare = function(world, env)
		local inner = env.hs.notify.new
		env.construct = inner
		env.hs.notify.new = assert(load("return construct(...)", "@/runtime/notify.lua", "t", env))
		world.new = env.hs.notify.new
	end } },
	{ { CASES[1] }, { prepare = function(_, env) env._VERSION = "Lua 5.3" end } },
	{ { CASES[1] }, { prepare = function(_, env) env.hs.notify._new = function() end end } },
	{ { CASES[1] }, { prepare = function(_, env) env.hs.fs.pathToAbsolute = function() return "/other" end end } },
	{ { CASES[1] }, { open = function(_, path) return path == "/runtime/notify.lua" end } },
	{ { CASES[1] }, { close = function(_, path) return path == "/runtime/notify.lua" end } },
	{ { CASES[1] }, { input = function(world) world.fault_digest = true end,
		prepare = function(_, env) env.hs.hash.SHA256 = function(bytes) return "digest of " .. bytes end end } },
	{ { CASES[2], CASES[9] }, { input = function(_, input) input.source_hashes["one.lua"] = "other" end } },
	{ { CASES[2], CASES[9] }, { close = function(_, path) return path == "/frozen/one.lua" end } },
	{ { CASES[2], CASES[9] }, { open = function(_, path) return path == "/frozen/one.lua" end } },
	{ { CAPTION }, reads(1, "title", "Other") },
	{ { CAPTION }, reads(1, "subTitle", "Other") },
	{ { CAPTION }, reads(1, "informativeText", "Other") },
	{ { CAPTION }, reads(1, "autoWithdraw", true) },
	{ { CAPTION }, reads(1, "alwaysPresent", true) },
	{ { CAPTION }, reads(1, "withdrawAfter", 5) },
	{ { NIL_CASE }, reads(2, "title", APP .. " — ") },
	{ { NIL_CASE }, reads(2, "informativeText", "x") },
	{ { NIL_CASE }, reads(2, "autoWithdraw", false) },
	{ { NIL_CASE }, reads(2, "alwaysPresent", false) },
	{ { NIL_CASE }, reads(2, "withdrawAfter", 5) },
	{ { NIL_CASE }, reads(2, "tag", "tag-1") },
	{ { DEFAULT }, reads(3, "title", "Other") },
	{ { DEFAULT }, reads(3, "informativeText", "Other") },
	{ { DEFAULT }, reads(3, "subTitle", "Other") },
	{ { DEFAULT }, reads(3, "autoWithdraw", false) },
	{ { DEFAULT }, reads(3, "alwaysPresent", false) },
	{ { DEFAULT }, reads(3, "withdrawAfter", 11) },
}

for _, getter in ipairs({ "title", "subTitle", "informativeText", "autoWithdraw", "alwaysPresent",
	"withdrawAfter", "getFunctionTag", "delivered" }) do
	FAULTS[#FAULTS + 1] = { { CASES[1] }, { prepare = function(_, env)
		local metatable = env.hs.getObjectMetatable("hs.notify")
		local inner = metatable[getter]
		metatable[getter] = function(...) return inner(...) end
	end } }
end

helpers.describe("notification constructor fixture refusals", function()
	for index, case in ipairs(FAULTS) do
		helpers.it(index .. " fails " .. table.concat(case[1], " and "), function()
			local receipt, world = run(case[2])
			helpers.assert_eq(failed(receipt), case[1])
			helpers.assert_eq(receipt.counts, { passed = 9 - #case[1], failed = #case[1], skipped = 0 })
			helpers.assert_eq(exit_code(world), 1)
		end)
	end

	helpers.it("refuses a construction that changes the caller's properties", function()
		for _, change in ipairs({
			function(properties) properties.added = true end,
			function(properties) properties.informativeText = "changed" end,
		}) do
			local receipt = run({ payload = function(_, _, properties) change(properties) end })
			helpers.assert_eq(receipt.input_properties_unchanged, false)
			helpers.assert_eq(failed(receipt), { CAPTION, NIL_CASE, DEFAULT, "callback_registry_preserves_exact_function",
				"constructor_only_no_delivery" })
		end
	end)

	helpers.it("refuses a note that is not the one native receipt", function()
		for label, faults in pairs({
			["a copy"] = { returned = function(world)
				local copy = assert(io.tmpfile()); assert(copy:close())
				debug.setmetatable(copy, world.metatable)
				world.notes[copy] = world.order[#world.order]
				return copy
			end },
			["a table"] = { returned = function() return {} end },
			["a second construction"] = { payload = function(world, payload)
				world.env.hs.notify.new(nil, payload)
			end },
			["another metatable"] = { returned = function(_, note)
				debug.setmetatable(note, { __index = getmetatable(note) })
			end },
			["an already delivered note"] = { delivered = function(_, note) return note ~= nil end },
		}) do
			local receipt, world = run(faults)
			helpers.assert_true(receipt.counts.failed >= 3, label)
			helpers.assert_eq(receipt.cases[3].status, "failed", label)
			helpers.assert_eq(exit_code(world), 1)
		end
	end)

end)

helpers.describe("notification constructor fixture delivery refusals", function()
	for _, port in ipairs({ { "object", "send" }, { "object", "schedule" }, { "object", "withdraw" },
		{ "module", "show" }, { "module", "withdrawAll" }, { "module", "withdrawAllScheduled" },
		{ "module", "unregisterall" } }) do
		helpers.it("counts and refuses a delivery through " .. port[2], function()
			local refusals, faults = {}, delivers(port[1], port[2])
			faults.payload = function(world)
				local container = port[1] == "object" and world.metatable or world.notify
				refusals[#refusals + 1] = select(2, pcall(container[port[2]]))
			end
			local receipt, world = run(faults)
			helpers.assert_eq(refusals[1], "notification_dispatch_forbidden")
			helpers.assert_eq(receipt.forbidden_attempts, 3)
			helpers.assert_eq(failed(receipt), { "constructor_only_no_delivery" })
			helpers.assert_eq(exit_code(world), 1)
		end)
	end

	helpers.it("refuses an invoked callback", function()
		local receipt = run({ registered = function(_, _, callback) if callback then callback() end end })
		helpers.assert_eq(receipt.callback_invocations, 1)
		helpers.assert_eq(failed(receipt), { "callback_registry_preserves_exact_function",
			"constructor_only_no_delivery" })
	end)

	helpers.it("refuses a note delivered only after its construction", function()
		local seen = {}
		local receipt = run({ delivered = function(_, note)
			seen[note] = (seen[note] or 0) + 1
			return seen[note] > 1
		end })
		helpers.assert_eq(failed(receipt), { "constructor_only_no_delivery" })
	end)

end)

helpers.describe("notification constructor fixture registry refusals", function()
	helpers.it("refuses a registry that wraps or repeats the callback", function()
		for _, change in ipairs({
			function(world) world.notify.registry[2][2] = function() end end,
			function(world) world.notify.registry[99] = { "tag-1", world.notify.registry[2][2] } end,
		}) do
			local receipt, world = run({ payload = function(world, payload)
				if payload.informativeText == "Independent body" then change(world) end
			end })
			-- The tag it recorded at construction is still unregistered.
			helpers.assert_eq(world.unregistered[1], "tag-1")
			helpers.assert_true(receipt.counts.failed >= 1)
			helpers.assert_eq(receipt.cases[6].status, "failed")
		end
	end)

	helpers.it("refuses an owned callback left registered, and exits 1 for it", function()
		local receipt, world = run({ unregister = function() return true end })
		helpers.assert_eq(receipt.owned_tags_remaining, 1)
		helpers.assert_eq(failed(receipt), { "owned_callback_unregister_readback" })
		helpers.assert_eq(exit_code(world), 1)
	end)

	helpers.it("refuses a disturbed foreign registration", function()
		local receipt = run({ unregister = function(world) world.notify.registry[1] = nil end })
		helpers.assert_eq(failed(receipt), { "owned_callback_unregister_readback" })
	end)

	helpers.it("unregisters the callback even after its first checks failed", function()
		local receipt, world = run(reads(1, "title", "Other"))
		helpers.assert_eq(receipt.owned_tags_remaining, 0)
		helpers.assert_true(world.notify.registry[2] == nil)
	end)

	helpers.it("unregisters a callback registered by a constructor that then raised", function()
		local receipt, world = run({ registered = function(_, _, callback)
			if callback then error("native constructor failed") end
		end })
		helpers.assert_eq(receipt.owned_tags_remaining, 0)
		for _, tag in ipairs(world.unregistered) do helpers.assert_eq(tag, "tag-1") end
		helpers.assert_true(#world.unregistered >= 1)
		helpers.assert_eq(receipt.cases[3].status, "failed")
	end)

	helpers.it("publishes no receipt and schedules no exit when it cannot be saved", function()
		for _, fault in ipairs({ "open", "write", "close", "rename" }) do
			local world
			local ok, detail = pcall(run, setmetatable({ prepare = function(_, env) world = env end }, { __index = {
				[fault] = function(_, path) return path == "/own/receipt.json.partial" end } }))
			helpers.assert_eq(ok, false, fault)
			if fault ~= "open" then helpers.assert_eq(detail, "constructor_case_refused") end
			helpers.assert_nil(world.exit)
		end
	end)
end)

helpers.describe("notification constructor fixture owned registry", function()
	--- Registers the owned callback once more, at a later moment of the run.
	local function late(tag, moment)
		local done = false
		return function(world, asked, field)
			if done or not moment(world, asked, field) then return end
			done = true
			world.notify.registry[50] = { tag, world.notify.registry[2][2] }
		end
	end

	helpers.it("unregisters a registration the runtime made after construction", function()
		local asked = 0
		-- The third tag read belongs to the registry case, after every construction.
		local register = late("late-tag", function(_, _, field)
			if field == "tag" then asked = asked + 1 end
			return asked == 3
		end)
		local receipt = run({ read = function(world, note, field, actual)
			register(world, note, field)
			return actual
		end })
		helpers.assert_eq(failed(receipt), {})
		helpers.assert_eq(receipt.owned_tags_remaining, 0)
	end)

	helpers.it("unregisters a registration made while the last sources are read", function()
		local reads_of_source = 0
		local own
		local receipt = run({
			registered = function(_, _, callback) own = own or callback end,
			open = function(world, path)
				if path ~= "/frozen/one.lua" then return end
				reads_of_source = reads_of_source + 1
				if reads_of_source == 2 then world.notify.registry[50] = { "late-tag", own } end
			end,
		})
		helpers.assert_eq(receipt.owned_tags_remaining, 0)
		helpers.assert_eq(failed(receipt), {})
	end)

	helpers.it("refuses an owned callback left under a tag that is no text", function()
		local register = late(7, function(_, _, field) return field == "tag" end)
		local receipt, world = run({ read = function(world, note, field, actual)
			register(world, note, field)
			return actual
		end })
		helpers.assert_eq(failed(receipt), { "owned_callback_unregister_readback" })
		helpers.assert_eq(receipt.owned_tags_remaining, 1)
		helpers.assert_eq(exit_code(world), 1)
	end)

	helpers.it("refuses a tag still registered after it was unregistered", function()
		local receipt = run({ unregister = function(world, tag)
			for key, entry in pairs(world.notify.registry) do
				if key ~= "n" and entry[1] == tag then world.notify.registry[key] = { tag, function() end } end
			end
			return true
		end })
		helpers.assert_eq(failed(receipt), { "owned_callback_unregister_readback" })
	end)

	helpers.it("tries again after a first unregistration that did nothing", function()
		local calls = 0
		local receipt, world = run({ unregister = function() calls = calls + 1; return calls == 1 end })
		helpers.assert_eq(receipt.owned_tags_remaining, 0)
		helpers.assert_eq(failed(receipt), { "owned_callback_unregister_readback" })
		helpers.assert_eq(exit_code(world), 1)
	end)
end)
