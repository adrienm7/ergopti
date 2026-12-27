--- tests/unit/diagnostics/ui/test_webview_binding_probe.lua

--- ==============================================================================
--- MODULE: WebView Binding Probe Refusal Controls
--- DESCRIPTION:
--- Runs the whole supervised WebKit binding script against controlled ports. A
--- healthy world must publish one exact receipt; every native fault must publish
--- an error naming it, never a success, and leave no timer or callback behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.webview_binding_world")

--- Runs a faulted world to the end and returns its receipt.
local function outcome(faults)
	local world = World.start(faults)
	World.run(world)
	return World.receipt(world), world
end

--- Requires an error receipt whose field names the expected reason.
local function refused(faults, reason, field)
	local receipt, world = outcome(faults)
	helpers.assert_not_nil(receipt, "no receipt for " .. reason)
	helpers.assert_eq(receipt.status, "error", "a fault was reported as success: " .. reason)
	local text = tostring(receipt[field or "error"])
	helpers.assert_true(text:find(reason, 1, true) ~= nil, "expected '" .. reason .. "', said " .. text)
	return receipt, world
end

--- Answers only for the named window.
local function on(title, value) return function(_, record) if record.title == title then return value end end end

--- Renders a table in a stable order for one exact comparison.
local function flat(value)
	if type(value) ~= "table" then return type(value) .. ":" .. tostring(value) end
	local keys = {}
	for key in pairs(value) do keys[#keys + 1] = tostring(key) end
	table.sort(keys)
	local parts = {}
	for index, key in ipairs(keys) do parts[index] = key .. "=" .. flat(value[key]) end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function no_leftover(world)
	for _, entry in ipairs(world.controllers) do helpers.assert_nil(entry.state.callback, "callback left bound") end
	for _, entry in ipairs(world.queue) do helpers.assert_true(entry.stopped == true, "timer left running") end
	for _, record in ipairs(world.records) do
		helpers.assert_true(getmetatable(record.view) == nil, "window left open: " .. record.title)
	end
end

local HEALTHY = {
	schema_version = 3, contract = "native.webview-binding", nonce = "nonce-1", status = "ok",
	pid = 4242, version = "1.2.3", source_revision = "rev-1", runtime = "native Hammerspoon",
	window_identity = { explicit = 101, user = 102, host_pid = 4242 },
	scope = "production ui.ui_builder.show_webview; native WebView/UCC bindings",
	cleanup = { windows_consumed = true, callbacks_detached = true, timers_stopped = true, console_checked = true },
	ucc_userdata_gc = "unmeasured; controllers deliberately retained",
	features = {
		callback_release = { held_before_detach = true, collected_after_detach = true, detach_acknowledged = true },
		explicit_product_close = { visible_before = true, native_auto_delete_disabled = true,
			exact_close_count = 1, userdata_consumed = true, runloop_continued = true, sibling_survived = true },
		user_product_close = { visible_before = true, native_auto_delete_disabled = true,
			native_close_button_requested = true, exact_close_count = 1, userdata_consumed = true },
		message_identity = { initial_a_exact = true, current_b_exact = true, rebound_b_callback = true,
			b_after_a_gc_source_exact = true, b_after_a_gc_accepted = true, b_after_a_gc_evaluated = true,
			stale_a_rejected = true, current_b_accepted = true, a_close_preserved_b = true, a_closes = 1,
			b_closes = 1 },
	},
}

helpers.describe("webview binding probe healthy run", function()
	helpers.it("publishes one exact receipt with its console and evaluations, and leaves nothing", function()
		local receipt, world = outcome()
		helpers.assert_eq(flat(receipt), flat(HEALTHY))
		helpers.assert_nil(world.written["/out/result.json.tmp"])
		helpers.assert_eq(world.text["/out/console.txt"], "clean console\n")
		helpers.assert_eq(table.concat(world.posts, ","), "initial-a,stale-a,current-b,current-b-after-a-gc")
		local kinds = {}
		for _, entry in ipairs(world.written["/out/evaluations.json"]) do
			helpers.assert_eq(entry.result, true)
			helpers.assert_eq(entry.result_type, "boolean")
			helpers.assert_eq(entry.value_type, "table")
			helpers.assert_eq(entry.metatable_type, "nil")
			helpers.assert_eq(entry.value.code, 0)
			kinds[#kinds + 1] = entry.kind
		end
		helpers.assert_eq(table.concat(kinds, ","), "initial-a,stale-a,current-b,current-b-after-a-gc")
		no_leftover(world)
		helpers.assert_eq(world.env.package.path, World.ROOT .. "/macos/?.lua;" .. World.ROOT
			.. "/macos/?/init.lua;" .. World.ROOT .. "/_shared/?.lua;" .. World.ROOT .. "/_shared/?/init.lua;kept")
		helpers.assert_eq(flat(world.privacy), flat({ "redaction policy" }))
		helpers.assert_not_nil(world.env.ERGOPTI_WEBVIEW_BINDING_PROBE)
	end)

	helpers.it("asks the product factory for unfocused owned windows in four separate places", function()
		local _, world = outcome()
		local places = {}
		for _, record in ipairs(world.records) do
			local options = record.options
			helpers.assert_eq(options.focus, false)
			helpers.assert_eq(options.inject_i18n, false)
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_eq(table.concat(options.style_masks, ","), "titled,closable")
			places[#places + 1] = options.frame.x
			helpers.assert_eq(options.frame.y, 80)
			helpers.assert_eq(options.frame.w, 260)
			helpers.assert_eq(options.frame.h, 160)
		end
		helpers.assert_eq(table.concat(places, ","), "80,360,80,360")
	end)

	helpers.it("arms one 45 s deadline that turns a silent run into an error", function()
		local receipt, world = refused({ drop = function() return true end }, "native binding deadline exceeded")
		helpers.assert_eq(world.clock >= 45 and world.clock < 46, true)
		helpers.assert_eq(receipt.cleanup.windows_consumed, true)
		no_leftover(world)
	end)

	helpers.it("cleans up from the shutdown callback while windows are still open", function()
		local world = World.start()
		world.env.hs.shutdownCallback()
		for _, record in ipairs(world.records) do helpers.assert_true(getmetatable(record.view) == nil) end
		for _, entry in ipairs(world.queue) do helpers.assert_true(entry.stopped == true) end
	end)
end)

local START_FAULTS = {
	{ "factory did not load from frozen production source", { builder_source = function() return "@/foreign.lua" end } },
	{ "close owner did not load from frozen production source", { owner_source = function() return "@/foreign.lua" end } },
	{ "unexpected native runtime", { config = function(_, config) config.expected_version = "9" end } },
	{ "no native GUI screen", { screen = function() return true end } },
	{ "assertion failed", { config = function(_, config) config.production_root = nil end } },
	{ "refused", { open = function(_, path) return path:find("redaction.json", 1, true) ~= nil end } },
	{ "refused", { read = function() return true end } },
	{ "assertion failed", { close_file = function(_, path) return path:find("redaction.json", 1, true) ~= nil end } },
	{ "actual product WebView unavailable", { candidate = function() return {} end } },
	{ "factory left recursive native GC enabled", { delete_on_close = on("Product explicit close", true) } },
	{ "product factory did not publish its exact candidate", { created = function() return true end } },
	{ "native timer construction refused", { timer = function(_, delay) return delay == 0.1 end } },
}

local CLOSE_FAULTS = {
	{ "product windows were not visibly presented", { deleted = function() end,
		created = function(_, record) record.visible = record.title ~= "Product explicit close" end } },
	{ "product windows were not visibly presented", { created = function(_, record)
		record.visible = record.title ~= "Product native close button" end } },
	{ "explicit native window identity missing", { window_id = on("Product explicit close", "101") } },
	{ "explicit native window identity missing", { window_id = on("Product explicit close", 0) } },
	{ "native user window identity missing or aliased", { window_id = on("Product native close button", "102") } },
	{ "native user window identity missing or aliased", { window_id = on("Product native close button", 0) } },
	{ "native user window identity missing or aliased", { window_id = on("Product native close button", 101) } },
	{ "foreign native window host", { window_pid = on("Product explicit close", 1) } },
	{ "foreign native window host", { window_pid = on("Product native close button", 1) } },
	{ "explicit close damaged its successor", { deleted = function(world, record)
		if record.title == "Product explicit close" then world.records[2].visible = false end end } },
	{ "explicit close damaged its successor", { deleted = function(world, record)
		if record.title == "Product explicit close" then world.records[2].options.on_close() end end } },
	{ "explicit close damaged its successor", { deleted = function(_, record)
		if record.title == "Product explicit close" then record.options.on_close() end end } },
	{ "native close-button request refused", { close = function() return false end } },
	{ "native close-button request refused", { close = function() return 1 end } },
	{ "native user close callback was not exact-once", { deleted = function(_, record)
		if record.title == "Product native close button" then record.options.on_close() end end } },
}

local RELEASE_FAULTS = {
	{ "assertion failed", { usercontent = function() return true end } },
	{ "native callback bind refused", { set_callback = function(_, _, callback, state)
		if callback and state.binds == 1 then return false end end } },
	{ "native registry did not retain the callback control", { set_callback = function(_, object, callback, state)
		if callback and state.binds == 1 then return object end end } },
	{ "native callback removal refused", { set_callback = function(_, _, callback, state)
		if not callback and state.binds == 2 then return false end end } },
	{ "native callback registry still retains detached closure", { set_callback = function(_, object, callback, state)
		if not callback and state.binds == 2 then return object end end } },
	{ "shared controller binding refused", { set_callback = function(_, _, _, state)
		if state.binds == 3 then return false end end } },
	{ "initial callback detach refused", { set_callback = function(_, _, _, state)
		if state.binds == 4 then return false end end } },
	{ "successor callback bind refused", { set_callback = function(_, _, _, state)
		if state.binds == 5 then return false end end } },
}

--- Alters the message of one posted kind.
local function alter(kind, change)
	return { message = function(world, message, posted)
		if posted == kind then change(message, world) end
	end }
end

local MESSAGE_FAULTS = {
	{ "foreign message port", alter("initial-a", function(m) m.name = "other" end) },
	{ "initial native message did not originate in A", alter("initial-a", function(m, w) m.webView = w.records[4].view end) },
	{ "assertion failed", alter("initial-a", function(m) m.body = nil end) },
	{ "foreign initial native message", alter("initial-a", function(m) m.body.nonce = "stale" end) },
	{ "foreign initial native message", alter("initial-a", function(m) m.body.kind = "current-b" end) },
	{ "foreign rebound message port", alter("current-b", function(m) m.name = "other" end) },
	{ "rebound message source was neither A nor B", alter("current-b", function(m, w) m.webView = w.records[1].view end) },
	{ "assertion failed", alter("current-b", function(m) m.body = nil end) },
	{ "foreign B message", alter("current-b", function(m) m.body.nonce = "stale" end) },
	{ "foreign B message", alter("current-b", function(m) m.body.kind = "initial-a" end) },
	{ "B post arrived before exact A consumption", alter("current-b", function(m) m.body.kind = "current-b-after-a-gc" end) },
	{ "native JavaScript message failed: details",
		{ evaluation = function() return { value = true, failure = { code = 5 } } end } },
	{ "native error serialization refused", { evaluation = function() return { value = true, failure = { code = 5 } } end,
		encode = function(_, value) if value.value then return false end end } },
	{ "native JavaScript completion did not return primitive true",
		{ evaluation = function() return { value = 1, failure = { code = 0 } } end } },
	{ "A hide refused", { hide = on("Binding a", false) } },
	{ "A close callback affected the B owner", { delete = on("Binding a", true) } },
	{ "A close callback affected the B owner", { deleted = function(_, record)
		if record.title == "Binding a" then record.options.on_close() end end } },
	{ "A close callback affected the B owner", { deleted = function(world, record)
		if record.title == "Binding a" then world.by_title["Binding b"].options.on_close() end end } },
	{ "A close callback affected the B owner", { deleted = function(world, record)
		if record.title == "Binding a" then world.by_title["Binding b"].visible = false end end } },
	{ "B hide refused", { hide = on("Binding b", false) } },
	{ "B close callback affected the A owner", { delete = on("Binding b", true) } },
	{ "B close callback affected the A owner", { deleted = function(_, record)
		if record.title == "Binding b" then record.options.on_close() end end } },
	{ "B close callback affected the A owner", { deleted = function(world, record)
		if record.title == "Binding b" then world.by_title["Binding a"].options.on_close() end end } },
}

--- Changes an owner after A was consumed, while the last B post is in flight.
local function after_gc(change)
	return { delivered = function(world, kind)
		if kind == "current-b-after-a-gc" then change(world.by_title["Binding a"], world.by_title["Binding b"]) end
	end }
end

for _, fault in ipairs({
	function(a) a.options.on_close() end,
	function(_, b) b.options.on_close() end,
	function(_, b) b.visible = false end,
}) do
	MESSAGE_FAULTS[#MESSAGE_FAULTS + 1] = { "post-GC B delivery changed exact window owners", after_gc(fault) }
end

for _, kind in ipairs({ "a", "b" }) do
	MESSAGE_FAULTS[#MESSAGE_FAULTS + 1] = { "B post arrived before exact A consumption",
		{ message = function(world, _, posted)
			if posted == "current-b-after-a-gc" then world.by_title["Binding " .. kind].options.on_close() end
		end } }
end
-- A B message forged while A is being consumed, before the probe posted it.
MESSAGE_FAULTS[#MESSAGE_FAULTS + 1] = { "B post arrived before exact A consumption",
	{ deleted = function(world, record)
		if record.title ~= "Binding a" then return end
		world.controllers[#world.controllers].state.callback({ name = "ergopti_binding",
			webView = world.by_title["Binding b"].view,
			body = { nonce = "nonce-1", kind = "current-b-after-a-gc" } })
	end } }
MESSAGE_FAULTS[#MESSAGE_FAULTS + 1] = { "product factory rearmed recursive native GC",
	{ delete_on_close = function(_, record)
		record.queries = (record.queries or 0) + 1
		return record.queries == 2
	end } }

for name, cases in pairs({ startup = START_FAULTS, ["window close"] = CLOSE_FAULTS,
	["callback registry"] = RELEASE_FAULTS, ["message identity"] = MESSAGE_FAULTS }) do
	helpers.describe("webview binding probe refuses a " .. name .. " fault", function()
		for index, case in ipairs(cases) do
			helpers.it(index .. " " .. case[1], function() refused(case[2], case[1]) end)
		end
	end)
end

local SIGNALS = { "navigation Binding a", "navigation Binding b" }
for _, kind in ipairs({ "initial-a", "stale-a", "current-b", "current-b-after-a-gc" }) do
	SIGNALS[#SIGNALS + 1] = "message " .. kind
	SIGNALS[#SIGNALS + 1] = "completion " .. kind
end

helpers.describe("webview binding probe waits for native signals", function()
	for _, signal in ipairs(SIGNALS) do
		helpers.it("waits for a late " .. signal .. " before judging", function()
			local receipt, world = outcome({ delay = function(_, asked) if asked == signal then return 0.75 end end })
			helpers.assert_eq(flat(receipt), flat(HEALTHY))
			helpers.assert_eq(#world.written["/out/evaluations.json"], 4)
		end)
	end

	helpers.it("accepts the lowest native window numbers", function()
		for _, ids_in_order in ipairs({ { 1, 2 }, { 2, 1 } }) do
			local receipt = outcome({ window_id = function(_, record) return ids_in_order[record.id - 100] end })
			helpers.assert_eq(receipt.status, "ok")
			helpers.assert_eq(receipt.window_identity.user, ids_in_order[2])
		end
	end)

	helpers.it("keeps only pending timers while it runs", function()
		local world = World.start()
		World.run(world, 9)
		local held, pending = 0, {}
		for _, entry in ipairs(world.queue) do if not entry.stopped then pending[entry.handle] = true end end
		for timer in pairs(world.env.ERGOPTI_WEBVIEW_BINDING_PROBE.timers) do
			held = held + 1
			helpers.assert_true(pending[timer] == true, "a fired timer is still held")
		end
		helpers.assert_true(held > 0)
	end)

	helpers.it("runs nothing more after a failure raised while it was still posting", function()
		local receipt, world = refused({ synchronous = function() return true end,
			evaluation = function() return { value = false, failure = { code = 0 } } end },
			"native JavaScript completion did not return primitive true")
		helpers.assert_eq(#world.queue, 0)
		helpers.assert_not_nil(receipt)
	end)

	helpers.it("expects the product window to hold an HTML document", function()
		local _, world = outcome()
		for _, record in ipairs(world.records) do
			helpers.assert_true(record.options.html_string:find("<!doctype html>", 1, true) == 1)
		end
	end)

	helpers.it("reports a detach refused once every check has passed", function()
		local receipt = refused({ set_callback = function(_, _, callback, state)
			if not callback and state.binds > 5 then return false end
		end }, "native callback detach refused")
		helpers.assert_true(receipt.cleanup_error:find("native callback detach refused", 1, true) ~= nil)
	end)

	for _, case in ipairs({
		{ "JavaScript completion evidence publication refused", "json_write", "evaluations.json" },
		{ "result staging refused", "json_write", "result.json.tmp" },
		{ "result publication refused", "rename", "result.json.tmp" },
	}) do
		helpers.it("raises out of the deadline when " .. case[1], function()
			local world = World.start({ drop = function() return true end, [case[2]] = function(_, path)
				if path:find(case[3], 1, true) then return false ~= (case[2] == "rename") end
			end })
			local ok, detail = pcall(World.run, world)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find(case[1], 1, true) ~= nil, tostring(detail))
			helpers.assert_nil(World.receipt(world))
		end)
	end
end)

helpers.describe("webview binding probe console and cleanup", function()
	for _, line in ipairs({ "NOREF/REFNIL seen", "error invoking _gc", "NSInternalInconsistencyException",
		"12 ERROR builder" }) do
		helpers.it("refuses a console that reports " .. line, function()
			local receipt = refused({ console = function() return line end },
				line:find("ERROR", 1, true) and "production factory reported an error" or "native console reported",
				"console_error")
			helpers.assert_eq(receipt.cleanup.console_checked, false)
		end)
	end

	helpers.it("accepts words that merely contain ERROR", function()
		local receipt = outcome({ console = function() return "TERROR ERRORS\n" end })
		helpers.assert_eq(receipt.status, "ok")
	end)

	helpers.it("refuses an unreadable or unsaved console", function()
		refused({ console = function() return 7 end }, "native console observation unavailable", "console_error")
		local function console_file(_, path) return path == "/out/console.txt" end
		for _, fault in ipairs({ "open", "write", "close_file" }) do
			local receipt = refused({ [fault] = console_file }, "", "console_error")
			helpers.assert_eq(receipt.cleanup.console_checked, false)
		end
	end)

	local silent = function() return true end
	for _, case in ipairs({
		{ "native callback detach refused", { set_callback = function(_, _, callback, state)
			if not callback and state.binds > 3 then return false end end } },
		{ "product cleanup rearmed recursive native GC", { drop = silent,
			delete_on_close = function(world) if world.clock >= 45 then return true end end } },
		{ "cleanup hide refused", { drop = silent, hide = function() return false end } },
		{ "cleanup window is still visible", { drop = silent, hide = function(_, record) return record.view end } },
		{ "cleanup retained native window userdata", { drop = silent,
			delete = function(world) return world.clock >= 45 end } },
	}) do
		helpers.it("reports the cleanup failure: " .. case[1], function()
			local receipt = refused(case[2], case[1], "cleanup_error")
			helpers.assert_eq(receipt.cleanup.windows_consumed, false)
			helpers.assert_eq(receipt.cleanup.callbacks_detached, false)
		end)
	end

	for _, case in ipairs({
		{ "json_write", "evaluations.json" }, { "json_write", "result.json.tmp" }, { "rename", "result.json.tmp" },
	}) do
		helpers.it("publishes no receipt when " .. case[1] .. " of " .. case[2] .. " is refused", function()
			local world = World.start({ [case[1]] = function(_, path)
				if path:find(case[2], 1, true) then return false ~= (case[1] == "rename") end
			end })
			World.run(world)
			helpers.assert_nil(World.receipt(world))
		end)
	end

	helpers.it("publishes the first outcome only", function()
		local world = World.start({ console = function() return "NOREF/REFNIL" end })
		World.run(world)
		local first = World.receipt(world)
		world.written["/out/result.json"] = nil
		for _, record in ipairs(world.records) do record.options.on_close() end
		World.run(world)
		helpers.assert_nil(World.receipt(world))
		helpers.assert_eq(first.status, "error")
	end)
end)
