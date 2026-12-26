--- tests/unit/platform/focus/atspi/answers/test_receipt_admission.lua

--- ==============================================================================
--- MODULE: Focus Receipt Admission Tests
--- DESCRIPTION:
--- What the isolated helper prints is admitted only as one whole record of the
--- expected shape, and the receipt the daemon keeps is its own copy of plain
--- identity fields, dropped as soon as a new question has no answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Focus = require("platform.focus.atspi_focus")
local Json = require("core.text.engine.json")

local GOOD = { role = 61, name = "Search", attributes = { id = "q" }, active_scope = true,
	native_bus_name = ":1.7", native_object_path = "/field" }
local CONTEXT = { role = 61, attributes = {}, active_scope = true, native_bus_name = ":1.7", native_object_path = "/field",
	window_bus_name = ":1.8", window_object_path = "/window", process_id = 1, app_id = "editor", window_title = "" }

--- Copies a record with some fields changed; `without` names one to remove.
local function changed(record, changes, without)
	local copy = {}
	for key, value in pairs(record) do copy[key] = value end
	for key, value in pairs(changes or {}) do copy[key] = value end
	if without then copy[without] = nil end
	return copy
end

--- Asks a question whose helper prints something, whatever the test does then.
--- @param question string Name of the query.
--- @param output any What the helper printed.
--- @param ok any|nil Its success, true unless given.
local function ask(question, output, ok)
	if type(output) == "table" then output = "FOCUS:" .. Json.encode(output) end
	Focus._set_command_runner_for_test(function() if ok == nil then return true, output end; return ok, output end)
	local called, answer, conclusive = pcall(Focus[question])
	Focus._set_command_runner_for_test(nil)
	assert(called, answer)
	return answer, conclusive
end

helpers.describe("focus receipt admission", function()
	helpers.it("admits one marked record, after any noise and before blank space", function()
		for _, output in ipairs({ GOOD, "noise\nFOCUS:" .. Json.encode(GOOD) .. "\n \n" }) do
			helpers.assert_eq({ ask("get_snapshot", output) }, { GOOD, true })
		end
		helpers.assert_eq({ ask("get_role", GOOD) }, { 61, true })
	end)

	helpers.it("refuses a failed helper and anything that is not a whole record", function()
		for _, ok in ipairs({ false, 0, "true" }) do helpers.assert_eq({ ask("get_snapshot", GOOD, ok) }, { nil, false }, tostring(ok)) end
		for _, output in ipairs({ "", Json.encode(GOOD), "FOCUS:", "FOCUS:{", "FOCUS:5", "FOCUS:null", 61,
			changed(GOOD, { role = "61" }), changed(GOOD, nil, "role"), changed(GOOD, { attributes = "id" }), changed(GOOD, nil, "attributes") }) do
			helpers.assert_eq({ ask("get_snapshot", output) }, { nil, false }, helpers.inspect(output))
			helpers.assert_eq({ ask("get_role", output) }, { nil, false })
		end
		helpers.assert_eq({ ask("get_snapshot", nil) }, { nil, false }, "no output at all")
	end)

	helpers.it("refuses every record where no decoder can be loaded", function()
		local name = "core.text.engine.json"
		local loaded, preload, output = package.loaded[name], package.preload[name], "FOCUS:" .. Json.encode(GOOD)
		package.loaded[name], package.preload[name] = nil, function() error("no decoder here") end
		local called, answer, conclusive = pcall(ask, "get_snapshot", output)
		package.loaded[name], package.preload[name] = loaded, preload
		helpers.assert_eq({ called, answer, conclusive }, { true, nil, false })
	end)

	helpers.it("copies plain identity fields and nothing else", function()
		local answer = ask("get_snapshot", { role = 5, attributes = { id = "q", class = 7 }, active_scope = "true",
			native_bus_name = 7, native_object_path = false, secret = "x" })
		helpers.assert_eq(answer, { role = 5, attributes = { id = "q" }, active_scope = false })
		helpers.assert_eq(ask("get_snapshot", { role = 5, attributes = { "first" } }).attributes, {}, "a list names nothing")
	end)
end)

helpers.describe("kept focus receipt", function()
	helpers.it("is its own copy, and goes with the first question without an answer", function()
		local answer = ask("get_snapshot", GOOD)
		answer.role, answer.attributes.id = 1, "changed"
		helpers.assert_eq(Focus.cached_snapshot(), GOOD)
		Focus.cached_snapshot().role = 2
		helpers.assert_eq(Focus.cached_snapshot(), GOOD)
		ask("get_context_snapshot", CONTEXT)
		helpers.assert_eq(Focus.cached_snapshot(), GOOD, "a context question leaves it alone")
		helpers.assert_eq({ ask("get_snapshot", "", false) }, { nil, false })
		helpers.assert_nil(Focus.cached_snapshot())
	end)

	helpers.it("takes the resident worker's field, identity only", function()
		Focus._publish_resident_snapshot({ role = 79, bus = ":1.9", path = "/kept", name = "secret", active_scope = false, selected = 4 })
		local kept = Focus.cached_snapshot()
		Focus._publish_resident_snapshot(nil)
		helpers.assert_eq(kept, { role = 79, attributes = {}, active_scope = true, native_bus_name = ":1.9", native_object_path = "/kept" })
		helpers.assert_nil(Focus.cached_snapshot())
	end)
end)

helpers.describe("focus context admission", function()
	helpers.it("needs the exact field, window and process", function()
		helpers.assert_eq({ ask("get_context_snapshot", CONTEXT) }, { CONTEXT, true })
		helpers.assert_eq({ ask("get_context_snapshot", CONTEXT, false) }, { nil, false })
		for _, output in ipairs({ changed(CONTEXT, { active_scope = false }), changed(CONTEXT, { process_id = 0 }), changed(CONTEXT, { process_id = 1.5 }),
			changed(CONTEXT, { process_id = "7" }), changed(CONTEXT, { app_id = "" }), changed(CONTEXT, { app_id = 7 }), changed(CONTEXT, { window_title = 7 }),
			changed(CONTEXT, nil, "active_scope"), changed(CONTEXT, nil, "process_id"), changed(CONTEXT, nil, "app_id"), changed(CONTEXT, nil, "window_title") }) do
			helpers.assert_eq({ ask("get_context_snapshot", output) }, { nil, false }, helpers.inspect(output))
		end
	end)

	helpers.it("needs unique bus names and absolute paths", function()
		for _, owner in ipairs({ "native_bus_name", "window_bus_name" }) do
			for _, name in ipairs({ "org.a11y.Bus", "x:1.7", ":1.7x", ":1", 7 }) do
				helpers.assert_eq({ ask("get_context_snapshot", changed(CONTEXT, { [owner] = name })) }, { nil, false }, owner .. tostring(name))
			end
			helpers.assert_eq({ ask("get_context_snapshot", changed(CONTEXT, nil, owner)) }, { nil, false }, owner)
		end
		for _, owner in ipairs({ "native_object_path", "window_object_path" }) do
			helpers.assert_eq(select(2, ask("get_context_snapshot", changed(CONTEXT, { [owner] = "/" }))), true, owner)
			for _, path in ipairs({ "field", "", 7 }) do
				helpers.assert_eq({ ask("get_context_snapshot", changed(CONTEXT, { [owner] = path })) }, { nil, false }, owner .. tostring(path))
			end
			helpers.assert_eq({ ask("get_context_snapshot", changed(CONTEXT, nil, owner)) }, { nil, false }, owner)
		end
	end)
end)
