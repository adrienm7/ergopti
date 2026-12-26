--- _shared/tests/lua/workflows/workflow_model_edges_contract.lua

--- ==============================================================================
--- MODULE: User Workflow Model Edges Contract
--- DESCRIPTION:
--- What the shared Lua check answers at every bound of a workflow file (the
--- byte, count and depth limits, the UTF-8 and control-character rules, the
--- identifiers, numbers, images and loops) and how it rejects a check asked
--- with a broken catalogue or context, on the macOS and Linux runtimes.
---
--- ROOT CAUSE ENCODED:
--- A file one byte past a bound, or a broken text, must be refused with its
--- reason at its place, never half accepted by one driver.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Model = require("shortcuts.engine.workflows.model")

local M = {}

--- @param shared_path function
--- @param relative string
--- @return table
local function load_json(shared_path, relative)
	local file = assert(io.open(shared_path(relative), "rb"))
	local text = assert(file:read("*a")); assert(file:close())
	return assert(Json.decode(text), relative)
end

--- The fixtures every case shares: the shipped catalogue with small bounds.
--- @param shared_path function
--- @return table fixture
local function fixture_of(shared_path)
	local catalogue = load_json(shared_path, Model.CATALOGUE_PATH)
	local context = {
		vocabulary = load_json(shared_path, "shortcuts/data/actions/send_keys.json"),
		timings = { wait_max_ms = 1000 },
	}
	local fixture = { catalogue = catalogue, context = context }

	--- The catalogue with some limits replaced.
	function fixture.limited(limits, changes)
		local copy, merged = {}, {}
		for key, value in pairs(catalogue) do copy[key] = value end
		for key, value in pairs(catalogue.limits) do merged[key] = value end
		for key, value in pairs(limits or {}) do merged[key] = value end
		copy.limits = merged
		for key, value in pairs(changes or {}) do copy[key] = value end
		return copy
	end

	function fixture.workflow(steps, fields)
		local workflow = { id = "wf_1", name = "Mine", origin = "local", steps = Json.array(steps or {}) }
		for key, value in pairs(fields or {}) do workflow[key] = value end
		return workflow
	end

	function fixture.file(workflows)
		return { schema_version = 1, workflows = Json.array(workflows) }
	end

	--- « ok », or the refusal as « reason path », of one workflow.
	function fixture.check(workflow, limits)
		local result = Model.validate_workflow(workflow, fixture.limited(limits), context)
		return result.ok and "ok" or (result.reason .. " " .. result.path)
	end

	function fixture.steps(steps, limits, fields)
		return fixture.check(fixture.workflow(steps, fields), limits)
	end

	function fixture.check_file(doc, limits)
		local result = Model.validate_file(doc, fixture.limited(limits), context)
		return result.ok and "ok" or (result.reason .. " " .. result.path)
	end

	return fixture
end

local function notify(text) return { kind = "notify", text = text } end

--- A text field: UTF-8, controls, emptiness and size.
local function register_texts(helpers, fixture)
	local check = function(text, limits) return fixture.steps({ notify(text) }, limits) end

	helpers.describe("workflows: model text bounds", function()
		helpers.it("workflows: every well-formed UTF-8 sequence is accepted", function()
			for _, text in ipairs({ "a", "\127" == "x" and "" or "~", "\194\128", "\223\191", "\224\160\128",
				"\236\191\191", "\237\159\191", "\238\128\128", "\239\191\191", "\240\144\128\128",
				"\241\128\128\128", "\244\143\191\191", "a\195\169b", "\195\169" }) do
				helpers.assert_eq(check(text), "ok", (text:gsub(".", function(c) return c:byte() .. "," end)))
			end
		end)

		helpers.it("workflows: broken UTF-8 is refused as bad text", function()
			for _, text in ipairs({ "\128", "\191", "\192\128", "\193\191", "\224\159\191", "\240\143\191\191",
				"\244\144\128\128", "\237\160\128", "\237\191\191", "\245\128\128\128", "\255", "\194",
				"\224\160", "\240\144\128", "a\194", "\194\032", "\194\127", "\194\192", "\224\160\192",
				"\224\192\128", "ok\128", "\128\144\128\128", "\248\144\128\128", "\001a" }) do
				helpers.assert_eq(check(text), "bad_text /steps/0/text",
					(text:gsub(".", function(c) return c:byte() .. "," end)))
			end
		end)

		helpers.it("workflows: control characters are refused, newlines and tabs kept where lines are", function()
			for _, byte in ipairs({ 0, 1, 8, 11, 12, 14, 31, 127 }) do
				helpers.assert_eq(check("a" .. string.char(byte)), "bad_text /steps/0/text", tostring(byte))
			end
			helpers.assert_eq(check("a\tb\nc\rd e"), "ok")
			for _, byte in ipairs({ 9, 10, 13, 127 }) do
				local named = fixture.check(fixture.workflow({}, { name = "a" .. string.char(byte) }))
				helpers.assert_eq(named, "bad_text /name", tostring(byte))
			end
		end)

		helpers.it("workflows: a text holds its limit and not one byte more", function()
			helpers.assert_eq(check("abcd", { text_bytes = 4 }), "ok")
			helpers.assert_eq(check("abcde", { text_bytes = 4 }), "too_long /steps/0/text")
			helpers.assert_eq(check("\000abcd", { text_bytes = 4 }), "too_long /steps/0/text", "size before controls")
		end)

		helpers.it("workflows: an empty text is refused unless the field allows it", function()
			helpers.assert_eq(check(""), "bad_text /steps/0/text")
			helpers.assert_eq(fixture.steps({ { kind = "set_variable", name = "v", value = "" } }), "ok")
			helpers.assert_eq(check(12), "bad_type /steps/0/text")
		end)

		helpers.it("workflows: a note and a name hold the name limit", function()
			local limits = { name_bytes = 3 }
			local step = { kind = "wait", duration_ms = 1, note = "abc" }
			helpers.assert_eq(fixture.steps({ step }, limits, { name = "abc" }), "ok")
			step.note = "abcd"
			helpers.assert_eq(fixture.steps({ step }, limits, { name = "abc" }), "too_long /steps/0/note")
			step.note = ""
			helpers.assert_eq(fixture.steps({ step }, limits, { name = "abc" }), "bad_text /steps/0/note")
			step.note = "a\nb"
			helpers.assert_eq(fixture.steps({ step }, limits, { name = "abc" }), "bad_text /steps/0/note")
			helpers.assert_eq(fixture.check(fixture.workflow({}, { name = "abcd" }), limits), "too_long /name")
			helpers.assert_eq(fixture.check(fixture.workflow({}, { name = "" }), limits), "bad_text /name")
		end)
	end)
end

--- The typed fields of a step: identifiers, numbers, variables, actions, rows.
local function register_fields(helpers, fixture)
	local steps = fixture.steps
	local set = function(name) return { kind = "set_variable", name = name, value = "x" } end

	helpers.describe("workflows: model field bounds", function()
		helpers.it("workflows: a variable name is an identifier of at most 32 characters", function()
			for _, name in ipairs({ "a", "_", "A9_", string.rep("a", 32) }) do
				helpers.assert_eq(steps({ set(name) }), "ok", name)
			end
			for _, name in ipairs({ "", "9a", "a-b", "a b", "é", string.rep("a", 33) }) do
				helpers.assert_eq(steps({ set(name) }), "bad_identifier /steps/0/name", name)
			end
			helpers.assert_eq(steps({ set(5) }), "bad_type /steps/0/name")
		end)

		helpers.it("workflows: a workflow id is 1 to 64 letters, digits, _ or -", function()
			for _, id in ipairs({ "a", "A-b_9", string.rep("a", 64) }) do
				helpers.assert_eq(fixture.check(fixture.workflow({}, { id = id })), "ok", id)
			end
			for _, id in ipairs({ "", "a.b", "a b", string.rep("a", 65) }) do
				helpers.assert_eq(fixture.check(fixture.workflow({}, { id = id })), "bad_identifier /id", id)
			end
			helpers.assert_eq(fixture.check(fixture.workflow({}, { id = 1 })), "bad_type /id")
		end)

		helpers.it("workflows: only so many different variables are named", function()
			local limits = { variables_max = 2 }
			helpers.assert_eq(steps({ set("a"), set("b"), set("a"), set("b") }, limits), "ok")
			helpers.assert_eq(steps({ set("a"), set("b"), set("c") }, limits), "too_many_variables /steps/2/name")
		end)

	end)
end

--- The numbers, enums, grammars and menu rows of a step.
local function register_values(helpers, fixture)
	local steps = fixture.steps

	helpers.describe("workflows: model value bounds", function()
		helpers.it("workflows: a number is a whole number inside its field's bounds", function()
			local wait = function(value) return steps({ { kind = "wait", duration_ms = value } }) end
			helpers.assert_eq(wait(0), "ok")
			helpers.assert_eq(wait(1000), "ok", "the timing registry's bound")
			helpers.assert_eq(wait(1001), "out_of_range /steps/0/duration_ms")
			helpers.assert_eq(wait(-1), "out_of_range /steps/0/duration_ms")
			for _, value in ipairs({ 1.5, 0 / 0, math.huge, -math.huge, "1" }) do
				helpers.assert_eq(wait(value), "bad_type /steps/0/duration_ms", tostring(value))
			end
			local shipped = { kind = "mouse_click", x = 1, y = 2, count = 3 }
			helpers.assert_eq(steps({ shipped }), "ok")
			shipped.count = 4
			helpers.assert_eq(steps({ shipped }), "out_of_range /steps/0/count")
			shipped.count = 0
			helpers.assert_eq(steps({ shipped }), "out_of_range /steps/0/count")
		end)

		helpers.it("workflows: a limit of the catalogue wins over a timing of the same name", function()
			local wait = { { kind = "wait", duration_ms = 6 } }
			helpers.assert_eq(steps(wait, { wait_max_ms = 5 }), "out_of_range /steps/0/duration_ms")
			helpers.assert_eq(steps(wait, { wait_max_ms = 6 }), "ok")
		end)

		helpers.it("workflows: an enum, a shortcut and an action name are held to their grammar", function()
			local open = { kind = "open", target_kind = "app", value = "x" }
			helpers.assert_eq(steps({ open }), "ok")
			open.target_kind = "other"
			helpers.assert_eq(steps({ open }), "bad_enum /steps/0/target_kind")
			open.target_kind = 1
			helpers.assert_eq(steps({ open }), "bad_type /steps/0/target_kind")
			helpers.assert_eq(steps({ { kind = "send_keys", combo = "ctrl+a" } }), "ok")
			helpers.assert_eq(steps({ { kind = "send_keys", combo = "nope+a" } }), "bad_shortcut /steps/0/combo")
			helpers.assert_eq(steps({ { kind = "send_keys", combo = 3 } }), "bad_type /steps/0/combo")
			local run = function(action) return steps({ { kind = "run_action", action = action } }) end
			helpers.assert_eq(run(string.rep("a", 64)), "ok")
			helpers.assert_eq(run(string.rep("a", 65)), "bad_identifier /steps/0/action")
			helpers.assert_eq(run("Select"), "bad_identifier /steps/0/action")
			helpers.assert_eq(run(true), "bad_type /steps/0/action")
		end)

		helpers.it("workflows: a menu command names a row alone, its mode and value being its own fields", function()
			local row = function(item, fields)
				local step = { kind = "menu_command", item = item }
				for key, value in pairs(fields or {}) do step[key] = value end
				return steps({ step })
			end
			helpers.assert_eq(row("debug_menu/open_logs"), "ok")
			helpers.assert_eq(row("debug_menu/open_logs", { switch = "on" }), "ok")
			helpers.assert_eq(row("debug_menu/open_logs", { value = "v" }), "ok")
			helpers.assert_eq(row("debug_menu/open_logs", { switch = "on", value = "v" }), "bad_menu_item /steps/0/value")
			helpers.assert_eq(steps({ { kind = "notify", text = "x", switch = "on" } }), "unknown_key /steps/0/switch")
			for _, item in ipairs({ "open_logs", "debug_menu/open_logs:on", "debug_menu/open_logs=v", "" }) do
				helpers.assert_eq(row(item), "bad_menu_item /steps/0/item", item)
			end
			helpers.assert_eq(row(4), "bad_type /steps/0/item")
		end)
	end)
end

--- The shape of steps, targets and conditions.
local function register_shapes(helpers, fixture)
	local steps = fixture.steps

	helpers.describe("workflows: model step shapes", function()
		helpers.it("workflows: a step is an object of a known kind with only its own keys", function()
			for _, step in ipairs({ 1, "a", Json.null, Json.array({}) }) do
				helpers.assert_eq(steps({ step }), "not_object /steps/0")
			end
			helpers.assert_eq(steps({ {} }), "missing_field /steps/0/kind")
			helpers.assert_eq(steps({ { kind = 1 } }), "bad_type /steps/0/kind")
			helpers.assert_eq(steps({ { kind = "nope" } }), "unknown_kind /steps/0/kind")
			helpers.assert_eq(steps({ { kind = "wait", duration_ms = 1, ["a/b~c"] = 1 } }),
				"unknown_key /steps/0/a~1b~0c")
			helpers.assert_eq(steps({ { kind = "wait" } }), "missing_field /steps/0/duration_ms")
			helpers.assert_eq(steps(nil, nil, { steps = {} }), "bad_type /steps", "an object is not a list")
		end)

		helpers.it("workflows: steps are counted through every branch", function()
			local nested = { { kind = "repeat", count = 1, steps = Json.array({ notify("a"), notify("b") }) } }
			helpers.assert_eq(steps(nested, { steps_max = 3 }), "ok")
			helpers.assert_eq(steps(nested, { steps_max = 2 }), "too_many_steps /steps")
		end)

		helpers.it("workflows: nesting stops at the depth limit, siblings keep their own depth", function()
			local function loop(inner) return { kind = "repeat", count = 1, steps = Json.array(inner) } end
			local tree = { loop({ loop({ notify("a") }), notify("b") }), loop({ notify("c") }) }
			helpers.assert_eq(steps(tree, { depth_max = 3 }), "ok")
			helpers.assert_eq(steps(tree, { depth_max = 2 }), "too_deep /steps/0/steps/0/steps/0")
			local branches = { { kind = "if", condition = { type = "app_front", app = "x" },
				["else"] = Json.array({ notify("a") }), ["then"] = Json.array({ notify("b") }) } }
			helpers.assert_eq(steps(branches, { depth_max = 2 }), "ok", "one branch does not deepen the other")
		end)

		helpers.it("workflows: a condition and a target declare their type and fields", function()
			local function when(condition)
				return steps({ { kind = "if", condition = condition, ["then"] = Json.array({}) } })
			end
			for _, value in ipairs({ 1, Json.null, Json.array({}) }) do
				helpers.assert_eq(when(value), "not_object /steps/0/condition")
			end
			helpers.assert_eq(when({}), "missing_field /steps/0/condition/type")
			helpers.assert_eq(when({ type = 1 }), "bad_type /steps/0/condition/type")
			helpers.assert_eq(when({ type = "nope" }), "bad_enum /steps/0/condition/type")
			helpers.assert_eq(when({ type = "app_front", app = "x", more = 1 }), "unknown_key /steps/0/condition/more")
			local matches = { type = "matches", source = "variable", op = "equals", value = "v" }
			helpers.assert_eq(when(matches), "variable_required /steps/0/condition/variable")
			matches.variable = "v"
			helpers.assert_eq(when(matches), "ok")
			matches.value = nil
			helpers.assert_eq(when(matches), "value_required /steps/0/condition/value")
			matches.op = "empty"
			helpers.assert_eq(when(matches), "ok")
			helpers.assert_eq(when({ type = "matches", source = "clipboard", op = "empty" }), "ok")
			helpers.assert_eq(when({ type = "app_front", app = "x" }), "ok")
		end)
	end)
end

--- The embedded images and the targets that name them.
local function register_images(helpers, fixture)
	local steps = fixture.steps
	local PNG = fixture.catalogue.png_base64_prefix .. "A"
	local image_step = { kind = "click_target", target = { type = "image", image = "pic" } }

	helpers.describe("workflows: model images", function()
		helpers.it("workflows: an image target names one of the workflow's own images", function()
			helpers.assert_eq(steps({ image_step }, nil, { images = { pic = PNG .. "A" } }), "bad_image /images/pic")
			local images = { pic = fixture.catalogue.png_base64_prefix .. "A" }
			helpers.assert_eq(steps({ image_step }, nil, { images = images }), "ok")
			helpers.assert_eq(steps({ image_step }), "unknown_image /steps/0/target/image")
			local function named(name) return steps({ { kind = "click_target", target = { type = "image", image = name } } }) end
			helpers.assert_eq(named("9"), "bad_identifier /steps/0/target/image")
			helpers.assert_eq(named(9), "bad_type /steps/0/target/image")
		end)

		helpers.it("workflows: embedded images are PNG base64 within their count and size", function()
			local good = fixture.catalogue.png_base64_prefix .. "A"
			local function with(images, limits) return steps({}, limits, { images = images }) end
			helpers.assert_eq(with({ a = good, b = good }, { images_max = 2 }), "ok")
			helpers.assert_eq(with({ a = good, b = good }, { images_max = 1 }), "too_many_images /images")
			helpers.assert_eq(with({ a = good }, { image_base64_bytes = #good }), "ok")
			helpers.assert_eq(with({ a = good }, { image_base64_bytes = #good - 1 }), "too_long /images/a")
			helpers.assert_eq(with({ ["a~/"] = good }), "bad_identifier /images/a~0~1")
			helpers.assert_eq(with({ a = 1 }), "bad_type /images/a")
			for _, data in ipairs({ good .. "A", good:sub(1, -2) .. "!", "AAAA" .. good, good:sub(1, -4) .. "===" }) do
				helpers.assert_eq(with({ a = data }), "bad_image /images/a", data)
			end
			helpers.assert_eq(with({ a = good:sub(1, -2) .. "=" }), "ok", "padding")
			helpers.assert_eq(with({ a = good .. "AA==" }), "ok", "double padding")
			helpers.assert_eq({ with(1), with(false) }, { "not_object /images", "not_object /images" })
			helpers.assert_eq(with(Json.array({})), "not_object /images")
		end)
	end)
end

--- The workflow and file envelopes, and the loops between workflows.
local function register_files(helpers, fixture)
	local file, workflow = fixture.file, fixture.workflow
	local function call(id) return { kind = "run_action", action = "run_workflow", parameter = id } end

	helpers.describe("workflows: model file rules", function()
		helpers.it("workflows: a workflow and a file are objects with their required keys", function()
			for _, value in ipairs({ 1, Json.null, Json.array({}) }) do
				helpers.assert_eq(fixture.check(value), "not_object ")
				helpers.assert_eq(fixture.check_file(value), "not_object ")
				helpers.assert_eq(fixture.check_file(file({ value })), "not_object /workflows/0")
			end
			for _, key in ipairs({ "id", "name", "origin", "steps" }) do
				local broken = workflow()
				broken[key] = nil
				helpers.assert_eq(fixture.check(broken), "missing_field /" .. key)
			end
			helpers.assert_eq(fixture.check(workflow({}, { extra = 1 })), "unknown_key /extra")
			helpers.assert_eq(fixture.check(workflow({}, { origin = 1 })), "bad_type /origin")
			helpers.assert_eq(fixture.check(workflow({}, { origin = "web" })), "bad_enum /origin")
			helpers.assert_eq(fixture.check(workflow({}, { origin = "import" })), "ok")
		end)

		helpers.it("workflows: the file declares its version and its list of workflows", function()
			helpers.assert_eq(fixture.check_file({ schema_version = 2, workflows = Json.array({}) }),
				"schema_version /schema_version")
			helpers.assert_eq(fixture.check_file({ schema_version = 1 }), "missing_field /workflows")
			helpers.assert_eq(fixture.check_file({ schema_version = 1, workflows = {} }), "bad_type /workflows")
			helpers.assert_eq(fixture.check_file({ schema_version = 1, workflows = Json.array({}), x = 1 }),
				"unknown_key /x")
			local two = file({ workflow({}, { id = "a" }), workflow({}, { id = "b" }) })
			helpers.assert_eq(fixture.check_file(two, { workflows_max = 2 }), "ok")
			helpers.assert_eq(fixture.check_file(two, { workflows_max = 1 }), "too_many_workflows /workflows")
			helpers.assert_eq(fixture.check_file(file({ workflow(), workflow() })), "duplicate_id /workflows/1/id")
		end)

		helpers.it("workflows: workflows that call each other in a loop are refused", function()
			local function pair(a, b)
				return fixture.check_file(file({ workflow(a, { id = "a" }), workflow(b, { id = "b" }) }))
			end
			helpers.assert_eq(pair({ call("b") }, { notify("x") }), "ok")
			helpers.assert_eq(pair({ call("a") }, {}), "workflow_loop /workflows/0/steps/0/parameter")
			helpers.assert_eq(pair({ call("b") }, { notify("x"), call("a") }),
				"workflow_loop /workflows/0/steps/0/parameter")
			local branch = { kind = "if", condition = { type = "app_front", app = "x" },
				["then"] = Json.array({ notify("x") }), ["else"] = Json.array({ call("b") }) }
			helpers.assert_eq(pair({ branch }, { { kind = "repeat", count = 1, steps = Json.array({ call("a") }) } }),
				"workflow_loop /workflows/0/steps/0/else/0/parameter")
			local taken = { kind = "if", condition = { type = "app_front", app = "x" },
				["then"] = Json.array({ call("a") }) }
			helpers.assert_eq(pair({ taken }, {}), "workflow_loop /workflows/0/steps/0/then/0/parameter")
			helpers.assert_eq(pair({ { kind = "run_action", action = "open_url", parameter = "a" } }, {}), "ok",
				"only the run-a-workflow action calls one")
			helpers.assert_eq(pair({ { kind = "run_action", action = "run_workflow" } }, {}), "ok")
			helpers.assert_eq(pair({ call("missing") }, {}), "ok")
		end)

		helpers.it("workflows: a diamond of calls is no loop, a loop behind it is found at its start", function()
			local doc = file({
				workflow({ call("b"), call("c") }, { id = "a" }),
				workflow({ call("d") }, { id = "b" }),
				workflow({ call("d") }, { id = "c" }),
				workflow({ call("e") }, { id = "d" }),
				workflow({ call("d") }, { id = "e" }),
			})
			helpers.assert_eq(fixture.check_file(doc), "workflow_loop /workflows/3/steps/0/parameter")
		end)
	end)
end

--- A check asked with a broken catalogue or context fails loudly.
local function register_misuse(helpers, fixture)
	local catalogue, context = fixture.catalogue, fixture.context

	--- The error of one check, which must raise.
	local function failure(used_catalogue, used_context, workflow)
		local ok, err = pcall(Model.validate_workflow, workflow or fixture.workflow(), used_catalogue, used_context)
		assert(not ok, "the check must raise")
		return tostring(err)
	end

	--- The error holds this text, and says where the model raised it.
	local function says(err, text)
		helpers.assert_true(err:find(text, 1, true) ~= nil, err)
	end
	local function located(err, text)
		says(err, text)
		helpers.assert_true(err:match("model%.lua:%d+: workflows%.model") ~= nil, err)
	end

	helpers.describe("workflows: model misuse", function()
		helpers.it("workflows: a check needs the decoded catalogue", function()
			for _, broken in ipairs({ 1, { limits = {} }, { kinds = {} } }) do
				located(failure(broken, context), "workflows.model: the catalogue is not the decoded steps.json")
			end
			for _, name in ipairs({ "identifier_pattern", "workflow_id_pattern" }) do
				located(failure(fixture.limited(nil, { [name] = "^x$" }), context),
					"workflows.model: steps.json changed " .. name .. "; port the new pattern")
			end
		end)

		helpers.it("workflows: a check needs the vocabulary and the timings", function()
			for _, broken in ipairs({ false, { timings = {} }, { vocabulary = {} } }) do
				-- A broken context is the caller's mistake: the error names the caller's line.
				local ok, err = pcall(function()
					local result = Model.validate_workflow(fixture.workflow(), catalogue, broken)
					return result
				end)
				helpers.assert_eq(ok, false)
				says(tostring(err), "a check needs the send_keys vocabulary and the timings")
				says(tostring(err), "workflow_model_edges_contract.lua:")
			end
		end)

		helpers.it("workflows: a reason, a bound or a field type the catalogue lacks is an error", function()
			located(failure(fixture.limited(nil, { reasons = {} }), context, 1), "undeclared reason not_object")
			local wait = fixture.workflow({ { kind = "wait", duration_ms = 1 } })
			says(failure(catalogue, { vocabulary = context.vocabulary, timings = {} }, wait), "no bound named wait_max_ms")
			local kinds = { odd = { fields = { value = { type = "color" } } } }
			local odd = fixture.workflow({ { kind = "odd", value = "x" } })
			says(failure(fixture.limited(nil, { kinds = kinds }), context, odd), "no field type color")
		end)

		helpers.it("workflows: a failure that is no refusal reaches the caller unchanged", function()
			for _, raised in ipairs({ "the catalogue broke", { "its own error" } }) do
				local kinds = setmetatable({}, { __index = function() error(raised, 0) end })
				local ok, err = pcall(Model.validate_workflow, fixture.workflow({ { kind = "any" } }),
					fixture.limited(nil, { kinds = kinds }), context)
				helpers.assert_eq(ok, false)
				helpers.assert_true(err == raised, tostring(err))
			end
		end)
	end)
end

--- Registers the edge checks.
--- @param helpers table Driver test API.
--- @param shared_path function Driver resolver for a path under _shared/.
function M.register(helpers, shared_path)
	local fixture = fixture_of(shared_path)
	register_texts(helpers, fixture)
	register_fields(helpers, fixture)
	register_values(helpers, fixture)
	register_shapes(helpers, fixture)
	register_images(helpers, fixture)
	register_files(helpers, fixture)
	register_misuse(helpers, fixture)

	helpers.describe("workflows: placeholders", function()
		helpers.it("workflows: placeholders expand wherever they stand", function()
			helpers.assert_eq(Model.expand("", {}), "")
			helpers.assert_eq(Model.expand("{{a}}{{b}}", { a = "1", b = "2" }), "12")
			helpers.assert_eq(Model.expand("x{{a}}y{{a}}z", { a = "" }), "xyz")
			helpers.assert_eq(Model.expand("{{{a}}", { a = "1" }), "{{{a}}")
			helpers.assert_eq(Model.expand("a}}{{", {}), "a}}{{")
			helpers.assert_eq(Model.expand("{{ {{a}}", { a = "1" }), "{{ 1")
			helpers.assert_eq(Model.expand("{{}}{{a}}", { a = "1" }), "{{}}1")
		end)
	end)
end

return M
