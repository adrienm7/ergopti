--- tests/unit/hotstrings/engine/common/personal/test_editor_model_fields.lua

--- ==============================================================================
--- MODULE: Personal Row Fields and Refusals
--- DESCRIPTION:
--- Which fields a saved row carries or loses, how the writer's normalisation
--- reaches them and which editor models or sources are refused, with the reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local Model = require("hotstrings.engine.catalogue.personal_model")
local Codec = require("core.text.engine.toml_codec")

local function row(trigger, overrides)
	local entry = { trigger = trigger, output = trigger .. "!", is_word = true, auto_expand = false,
		is_case_sensitive = false, final_result = false, is_case_sensitive_strict = false }
	for key, value in pairs(overrides or {}) do entry[key] = value end
	return entry
end

local function one(entries, name)
	name = name or "one"
	return { sections_order = { name }, sections = { [name] = { entries = entries } } }
end

local function from(content) return content and { status = "ok", content = content } or { status = "absent" } end

--- The stored table of the only row after a save.
local function stored(content, entry, normalize)
	local candidate, refusal = Model.prepare(from(content), one({ entry }), normalize)
	helpers.assert_nil(refusal)
	return Codec.decode(candidate).one[1][entry.trigger], candidate
end

local FULL = '[[one]]\n"a" = { output = "a!", template = true, alternatives = ["z"], pick = "cycle", '
	.. 'priority = 4, action = "run_workflow", workflow = "w1", erase_trigger = false, enabled = false }\n'

helpers.describe("common personal row: fields written", function()
	local function full()
		return row("a", { template = true, alternatives = { "z" }, pick = "cycle", priority = 4,
			action = "run_workflow", workflow = "w1", erase_trigger = false, enabled = false })
	end

	helpers.it("removes every optional field the editor cleared", function()
		local value = stored(FULL, row("a"))
		for _, field in ipairs({ "template", "alternatives", "pick", "priority", "action", "workflow",
			"erase_trigger", "enabled" }) do
			helpers.assert_nil(value[field], field)
		end
	end)

	helpers.it("adds every optional field to a row that had none", function()
		local value = stored('[[one]]\n"a" = { output = "a!" }\n', full())
		helpers.assert_eq({ value.template, value.alternatives, value.pick, value.priority, value.action,
			value.workflow, value.erase_trigger, value.enabled },
			{ true, { "z" }, "cycle", 4, "run_workflow", "w1", false, false })
	end)

	helpers.it("rewrites an action row whose action, workflow or erasing changed", function()
		for _, change in ipairs({ { "workflow", "w2" }, { "erase_trigger", true } }) do
			local entry = full()
			entry[change[1]] = change[2]
			local value = stored(FULL, entry)
			helpers.assert_eq(value.workflow, entry.workflow)
			helpers.assert_eq(value.erase_trigger == false, entry.erase_trigger == false, change[1])
		end
		local source = '[[one]]\n"a" = { output = "", action = "open_url" }\n'
		local value = stored(source, row("a", { output = "", action = "lock_screen" }))
		helpers.assert_eq(value.action, "lock_screen")
	end)

	helpers.it("stores a new action or workflow on a row where nothing else changed", function()
		local source = '[[one]]\n"a" = { output = "", action = "run_workflow", workflow = "w1", is_word = true }\n'
		local value = stored(source, row("a", { output = "", action = "run_workflow", workflow = "w2" }))
		helpers.assert_eq(value.workflow, "w2")
		value = stored(source, row("a", { output = "", action = "lock_screen" }))
		helpers.assert_eq({ value.action, value.workflow }, { "lock_screen" })
		value = stored(source, row("a", { output = "", action = "run_workflow", workflow = "w1",
			erase_trigger = false }))
		helpers.assert_eq(value.erase_trigger, false)
	end)

	helpers.it("writes no template or erasing on a plain text row", function()
		local value = stored(nil, row("a", { erase_trigger = false, template = false }))
		helpers.assert_eq({ value.template, value.erase_trigger, value.action }, {})
		value = stored('[[one]]\n"a" = { output = "a!" }\n', row("a", { erase_trigger = false }))
		helpers.assert_nil(value.erase_trigger)
	end)

	helpers.it("normalises the output as text and each other result as a template", function()
		local value = stored(nil, row("a", { alternatives = { "z", "y" }, pick = "cycle" }),
			function(text, is_template) return (is_template and "T:" or "P:") .. text end)
		helpers.assert_eq({ value.output, value.alternatives, value.pick }, { "P:a!", { "T:z", "T:y" }, "cycle" })
	end)

	helpers.it("keeps fields it does not know in a stable order", function()
		local _, candidate = stored('[[one]]\n"a" = { output = "a!", zeta = 1, eta = 2, theta = 3, beta = 4, '
			.. 'kappa = 5, alpha = 6, mu = 7, delta = 8 }\n', row("a", { priority = 2 }))
		helpers.assert_contains(candidate,
			"alpha = 6, beta = 4, delta = 8, eta = 2, kappa = 5, mu = 7, theta = 3, zeta = 1 }")
	end)
end)

helpers.describe("common personal row: refused models", function()
	local function refusal(content, model, normalize)
		return { Model.prepare(from(content), model, normalize) }
	end

	helpers.it("refuses a section listed twice, unnamed or unspellable", function()
		local twice = one({})
		twice.sections_order = { "one", "one" }
		for _, model in ipairs({ twice, one({}, ""), one({}, "a b"), { sections_order = { "one" }, sections = {} },
			{ sections_order = { "one" }, sections = { one = 5 } }, { sections_order = { 5 }, sections = {} } }) do
			helpers.assert_eq(refusal(nil, model), { nil, "invalid-personal-section" })
		end
	end)

	helpers.it("refuses a row it cannot store", function()
		for _, entries in ipairs({ { 5 }, { row("a", { trigger = 5 }) }, { row("") }, { row("a", { output = 5 }) },
			{ row("a"), row("a") }, { row("a", { priority = 101 }) }, { row("a", { is_word = "yes" }) },
			{ row("a", { template = "yes" }) }, { row("a", { alternatives = { x = "y" } }) },
			{ row("a", { pick = {} }) }, { row("a", { workflow = "w" }) } }) do
			helpers.assert_eq(refusal(nil, one(entries)), { nil, "invalid-personal-row" })
		end
	end)

	helpers.it("passes over the separators of the section order", function()
		local model = one({ row("a") })
		model.sections_order = { "one", "-" }
		local candidate = assert(Model.prepare(from(nil), model))
		helpers.assert_eq(Codec.decode(candidate)._meta.sections_order, { "one", "-" })
	end)

	helpers.it("takes any name a user can type for a section or a trigger", function()
		local candidate = assert(Model.prepare(from(nil), one({ row("mutated") }, "mutated")))
		helpers.assert_eq(Codec.decode(candidate).mutated[1].mutated.output, "mutated!")
		helpers.assert_eq(stored('[[one]]\n"a" = { output = "a!" }\n', row("mutated")).output, "mutated!")
	end)

	helpers.it("refuses a source that does not parse whole", function()
		local held = '"a" = { output = "a!" }\n'
		for _, content in ipairs({ "[[one\n", "[[one]]\nx = [\n", "[[one]]\n" .. held .. "[[one]]\n" .. held,
			"[[one]]\n" .. held .. "[t]\nk = 1\nk = 2\n" }) do
			helpers.assert_eq(refusal(content, one({ row("a") })), { nil, "malformed-personal-source" }, content)
		end
	end)

	helpers.it("refuses metadata spelled in another case inside an inline table", function()
		for _, sections in ipairs({ 'sections = { One = "d" }', 'sections = { one = { description = "d", Description = "e" } }' }) do
			local content = "[_meta]\n" .. sections .. '\n[[one]]\n"a" = { output = "a!" }\n'
			helpers.assert_eq(refusal(content, one({ row("a") })), { nil, "ambiguous-personal-metadata" }, sections)
		end
	end)

	helpers.it("passes the writer's reason on when it cannot place the metadata", function()
		local answer = refusal('_meta = {}\n[[one]]\n"a" = { output = "a!" }\n', one({ row("a") }))
		helpers.assert_nil(answer[1])
		helpers.assert_contains(answer[2], "ambiguous TOML keys")
	end)

	helpers.it("refuses a file that would not read back what the writer stored", function()
		local count = 0
		helpers.assert_eq(refusal(nil, one({ row("a") }), function(text)
			count = count + 1
			return text .. count
		end), { nil, "personal-projection-mismatch" })
		local candidate = Model.prepare(from(nil), one({ row("a") }), string.upper)
		helpers.assert_eq(Codec.decode(candidate).one[1].a.output, "A!")
	end)

	helpers.it("stores the description of a section whose name holds a dot", function()
		local model = one({ row("a") }, "a.b")
		model.sections["a.b"].description = "Desc"
		local candidate = assert(Model.prepare(from(nil), model))
		helpers.assert_eq(Codec.decode(candidate)._meta.sections["a.b"], "Desc")
	end)
end)
