--- common/tests/lua/hotstrings/template_entry_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Template Entry Contract
--- DESCRIPTION:
--- The `template = true` field of a personal hotstring entry, end to end through
--- the shared Lua layers: the TOML reader carries it (default false, so every
--- existing output with literal braces is unchanged), the writer and the personal
--- editor model write it only when set and keep the other bytes of an entry
--- exactly, and the loader hook (hotstrings.engine.template.entry) compiles a
--- template once, refusing an invalid one, one on a driver without an executor
--- and one that is also an action entry. The same cases run on macOS and Linux.
--- ==============================================================================

local M = {}

--- The other results of an entry and their mode, through the reader and the editor model.
--- @param helpers table The driver's test helpers.
--- @param Personal table The editor model module.
--- @param entries_of function (source) -> the parsed entries, by trigger.
--- @param SOURCE string A personal file with a plain and a template row.
local function several_results_case(helpers, Personal, entries_of, SOURCE)
	helpers.it("(template-entry) several results and their mode survive the reader and the editor model", function()
		local row = "\"hi\" = { output = \"Hello\", is_word = true, auto_expand = false, is_case_sensitive = false, "
			.. "final_result = false, template = true, alternatives = [\"Hi {clipboard}\", \"Hey, \\\"you\\\"\"], pick = \"random\" }"
		local source = SOURCE .. row .. "\n"
		local read = entries_of(source)
		helpers.assert_eq(table.concat(read.hi.alternatives, "|"), "Hi {clipboard}|Hey, \"you\"", "the results are read in order")
		helpers.assert_eq(read.hi.pick, "random", "the mode is read")
		helpers.assert_nil(read.sheet.alternatives, "a plain template entry carries no list")
		helpers.assert_nil(read.plain.pick, "a plain entry carries no mode")
		local function saved(alternatives, pick, template)
			local model = { sections_order = { "words" }, sections = { words = { description = "Words", entries = {
				read.plain, read.sheet, { trigger = "hi", output = "Hello", is_word = true, auto_expand = false,
					is_case_sensitive = false, final_result = false, template = template ~= false,
					alternatives = alternatives, pick = pick } } } } }
			return Personal.prepare({ status = "ok", content = source }, model, function(text, is_template)
				return is_template and (text:gsub("\n", "{enter}")) or text
			end)
		end
		local untouched = assert(saved({ "Hi {clipboard}", "Hey, \"you\"" }, "random"))
		helpers.assert_true(untouched:find(row, 1, true) ~= nil, "an untouched row keeps its bytes")
		local edited = entries_of(assert(saved({ "Hey, \"you\"", "Two\nlines" }, "choose"))).hi
		helpers.assert_eq(table.concat(edited.alternatives, "|"), "Hey, \"you\"|Two{enter}lines", "reordered, a line break as its token")
		helpers.assert_eq(edited.pick, "choose", "the mode changed")
		local single = assert(saved(nil, nil))
		helpers.assert_nil(single:find("alternatives", 1, true), "removing the other results drops the list")
		helpers.assert_nil(single:find("pick", 1, true), "and the mode")
		helpers.assert_nil(assert(saved({}, nil)):find("alternatives", 1, true), "an empty list is no list")
		for _, broken in ipairs({ { alternatives = { 1 } }, { alternatives = { "a", { "b" } } }, { alternatives = { x = "a" } },
			{ alternatives = { "a" }, pick = { "random" } } }) do
			local candidate, refusal = saved(broken.alternatives, broken.pick)
			helpers.assert_nil(candidate, "a list that holds anything but texts is not saved")
			helpers.assert_eq(refusal, "invalid-personal-row")
		end
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
--- @param registry_path string Absolute path of template_variables.json.
function M.register(helpers, registry_path)
	local Reader = require("core.text.engine.toml_codec.reader")
	local Personal = require("hotstrings.engine.catalogue.personal_model")
	local Entry = require("hotstrings.engine.template.entry")
	local engine = Entry.load_engine(registry_path, require("core.fs.engine.file_head").read)

	local SOURCE = table.concat({
		"[_meta]",
		"sections_order = [\"words\"]",
		"",
		"[[words]]",
		"\"plain\" = { output = \"{keep} braces\", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false }",
		"\"sheet\" = { output = \"https://x/{clipboard}\", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false, template = true }",
		"",
	}, "\n")

	--- The `words` entries of a parsed source, by trigger.
	local function entries_of(source)
		local parsed, admitted = Reader.parse_text(source)
		helpers.assert_true(admitted, "the source parses")
		local by_trigger = {}
		for _, entry in ipairs(parsed.sections.words.entries) do by_trigger[entry.trigger] = entry end
		return by_trigger
	end

	helpers.describe("hotstring template entry (template-entry)", function()
		helpers.it("(template-entry) the reader carries the flag and defaults it to false", function()
			local entries = entries_of(SOURCE)
			helpers.assert_eq(entries.plain.template, false, "absent means false")
			helpers.assert_eq(entries.sheet.template, true, "template = true is read")
		end)

		helpers.it("(template-entry) the editor model writes the flag only when set and round-trips it", function()
			local model = {
				sections_order = { "words" },
				sections = { words = { description = "Words", entries = {
					{ trigger = "plain", output = "{keep} braces", is_word = true, auto_expand = false,
						is_case_sensitive = false, final_result = false },
					{ trigger = "sheet", output = "https://x/{clipboard}", is_word = true, auto_expand = false,
						is_case_sensitive = false, final_result = false, template = true },
					{ trigger = "later", output = "{date}", is_word = true, auto_expand = false,
						is_case_sensitive = false, final_result = false, template = true },
				} } },
			}
			local candidate, refusal = Personal.prepare({ status = "ok", content = SOURCE }, model)
			helpers.assert_nil(refusal, "the model is admitted")
			local entries = entries_of(candidate)
			helpers.assert_eq(entries.plain.template, false, "plain stays plain")
			helpers.assert_eq(entries.sheet.template, true, "the flag survives an untouched row")
			helpers.assert_eq(entries.later.template, true, "a new template row is written")
			helpers.assert_eq(select(2, candidate:gsub("template = true", "")), 2, "written once per template row")
			model.sections.words.entries[2].template = false
			local cleared = assert(Personal.prepare({ status = "ok", content = SOURCE }, model))
			helpers.assert_eq(entries_of(cleared).sheet.template, false, "unticking drops the flag")
			helpers.assert_nil(cleared:find("sheet\" = { [^\n]*template"), "no template key is left on that row")
			model.sections.words.entries[2].template = "yes"
			local invalid, invalid_refusal = Personal.prepare({ status = "ok", content = SOURCE }, model)
			helpers.assert_nil(invalid, "a non-boolean flag is refused")
			helpers.assert_eq(invalid_refusal, "invalid-personal-row")
		end)

		several_results_case(helpers, Personal, entries_of, SOURCE)

		helpers.it("(template-entry) admission leaves a plain entry untouched and compiles a template entry", function()
			local plain = Entry.admit(engine, { trigger = "a", output = "{x} literal" }, { os = "linux", executor = false })
			helpers.assert_eq(next(plain), nil, "a plain entry carries nothing")
			local admitted = Entry.admit(engine, { trigger = "a", output = "{date}", template = true }, { os = "linux", executor = true })
			helpers.assert_true(admitted.template.ok, "the compiled template rides on the mapping")
		end)

		helpers.it("(template-entry) admission refuses with one closed reason", function()
			local function refusal_of(entry, options)
				local admitted, refusal = Entry.admit(engine, entry, options)
				helpers.assert_nil(admitted, entry.output)
				return refusal
			end
			local ready = { os = "macos", executor = true }
			helpers.assert_eq(refusal_of({ output = "{nope}", template = true }, ready).reason, "unknown_variable")
			helpers.assert_eq(refusal_of({ output = "a {clipboard", template = true }, ready).reason, "unbalanced_brace")
			helpers.assert_eq(refusal_of({ output = "x {clipboard_history:2}", template = true }, ready).reason, "unavailable_on_os")
			helpers.assert_eq(refusal_of({ output = "{date}", template = true }, { os = "linux", executor = false }).reason,
				"executor_missing")
			helpers.assert_eq(refusal_of({ output = "{date}", template = true, action = "run_workflow", workflow = "w" }, ready).reason,
				"template_with_action")
			helpers.assert_eq(refusal_of({ output = "{date}", template = "true" }, ready).reason, "template_not_boolean")
			local position = refusal_of({ output = "ab {nope}", template = true }, ready)
			helpers.assert_eq(position.pos, 4, "the position of the offending tag")
			helpers.assert_eq(position.name, "nope", "the offending name")
		end)

		helpers.it("(template-entry) a registry that cannot be read is named", function()
			local ok, problem = pcall(Entry.load_engine, "/gone/variables.json", function() return nil end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(problem:gsub("^.-:%d+: ", ""), "template registry is unreadable: /gone/variables.json")
		end)
	end)
end

return M
