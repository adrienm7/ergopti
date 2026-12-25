--- _shared/tests/lua/menu_renderer/item_ref_mut_entries.lua

--- ==============================================================================
--- MODULE: Menu Item Reference Entry Contract
--- DESCRIPTION:
--- Pins the entry part of a menu item reference: its spelling, its check
--- against the manifest, the row it finds in a built tree, the outcome of a
--- run and the names the pickers offer.
--- ==============================================================================

local Ref = require("menu.engine.item_ref")
local Entries = require("menu.engine.rows.row_entries")

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local function tag_of(row) return row.tag end

--- A built row that counts its clicks.
--- @param tag string|nil
--- @param entry string|nil The entry it is marked for.
--- @param fields table|nil `switch` marks it as a switch.
--- @return table row
local function row(tag, entry, fields)
	local built = { tag = tag, title = tag, clicks = 0 }
	for key, value in pairs(fields or {}) do built[key] = value end
	if built.menu == nil then
		built.fn = function() built.clicks = built.clicks + 1; return "done" end
	end
	if entry then Entries.mark(built, entry, built.switch) end
	return built
end

--- @param key string
--- @param entry string|nil
--- @param fields table|nil
--- @return table resolved As Ref.resolve answers.
local function resolved(key, entry, fields)
	local base = { available = true, key = key, type = "command", ref = { menu_key = "m", row = "r", entry = entry } }
	for name, value in pairs(fields or {}) do base[name] = value end
	return base
end

local function refused(code) return { status = "refused", reason_key = "menu_command." .. code } end

local function cases_grammar()
	h.it("splits the entry from the row, its mode and its value", function()
		h.assert_eq(Ref.parse("m/r@a"), { menu_key = "m", row = "r", entry = "a" })
		h.assert_eq(Ref.parse("m/r.s@A_9.b-c/%C3%A9"), { menu_key = "m", row = "r.s", entry = "A_9.b-c/%C3%A9" })
		h.assert_eq(Ref.parse("m/r@a:on"), { menu_key = "m", row = "r", entry = "a", mode = "on" })
		h.assert_eq(Ref.parse("m/r@a=v@w"), { menu_key = "m", row = "r", entry = "a", value = "v@w" })
	end)

	h.it("refuses an entry or a row spelled otherwise", function()
		for _, text in ipairs({ "m/r@", "m/@a", "m/r@a@b", "m/r@a b", "m/r@a~", "m/r@é", "m/.r@a", "m/r-s@a", "m/r@:on" }) do
			h.assert_eq({ Ref.parse(text) }, { nil, "syntax" }, text)
		end
	end)

	h.it("lists the refusals of a run, an entry that is gone among them", function()
		h.assert_eq(Ref.REFUSALS, { "hidden", "not_shown", "per_entry", "entry_gone", "greyed" })
	end)

	h.it("leaves the entry out of the row tag", function()
		h.assert_eq(Ref.row_key(Ref.parse("m/r@a:on")), "m/r")
		h.assert_eq(Ref.row_key(Ref.parse("m/r@a=v")), "m/r=v")
	end)
end

local function cases_manifest()
	local ROOT = { m = {
		{ type = "list", id = "files" }, { type = "submenu", id = "sub" }, { type = "command", id = "go" },
		{ type = "check", id = "sw" }, { type = "list", id = "mac", platforms = { "hs" } },
	} }
	local function code_of(text)
		local answer, code = Ref.resolve(ROOT, "linux", text)
		h.assert_nil(answer, text)
		return code
	end

	h.it("names an entry of a list, with or without a mode", function()
		local ref = { menu_key = "m", row = "files", entry = "a" }
		h.assert_eq(Ref.resolve(ROOT, "linux", "m/files@a"),
			{ ref = ref, key = "m/files", item = ROOT.m[1], type = "list", available = true })
		local on = Ref.resolve(ROOT, "linux", "m/files@a:on")
		h.assert_eq(on.mode, "on")
		h.assert_eq(on.type, "list")
		h.assert_eq(Ref.resolve(ROOT, "linux", "m/mac@a").reason_key, "menu_command.refused.hidden")
	end)

	h.it("refuses a list without an entry, a value of a list and an entry of a submenu", function()
		h.assert_eq(code_of("m/files"), "not_bindable")
		h.assert_eq(code_of("m/files:on"), "not_bindable")
		h.assert_eq(code_of("m/files@a=v"), "value_forbidden")
		h.assert_eq(code_of("m/sub@a"), "not_bindable")
	end)

	h.it("holds an entry of any other row to the rules of its type", function()
		h.assert_eq(Ref.resolve(ROOT, "linux", "m/go@a").ref.entry, "a")
		h.assert_eq(code_of("m/go@a:on"), "mode_forbidden")
		h.assert_eq(code_of("m/sw@a"), "mode_required")
		h.assert_eq(Ref.resolve(ROOT, "linux", "m/sw@a:off").type, "check")
	end)
end

local function cases_find()
	h.it("finds the rows of one entry, the ones above them included in its path", function()
		local deep, plain, sibling = row("k", "b c"), row("k"), row("k")
		local parent = row("p", "a", { menu = { { title = "Group", menu = { deep } }, plain } })
		local tree = { parent, sibling }
		local function found(entry)
			local rows = Ref.find_rows(tree, tag_of, "k", entry)
			for index, one in ipairs(rows) do
				rows[index] = one == deep and "deep" or one == plain and "plain" or one == sibling and "sibling" or "other"
			end
			return rows
		end
		h.assert_eq(found("a/b%20c"), { "deep" })
		h.assert_eq(found("a"), { "plain" }, "an unmarked row reads the entry above it")
		h.assert_eq(found("b%20c"), {})
		h.assert_eq(found(nil), { "deep", "plain", "sibling" })
		h.assert_eq(#Ref.find_rows(tree, tag_of, "p", "a"), 1)
	end)
end

local function cases_run()
	h.it("runs the row of the entry alone", function()
		local one, two = row("m/r", "a"), row("m/r", "b")
		h.assert_eq(Ref.run({ one, two }, tag_of, resolved("m/r", "b")), { status = "ran", result = "done" })
		h.assert_eq({ one.clicks, two.clicks }, { 0, 1 })
	end)

	h.it("tells an entry that is gone from a row that is not shown", function()
		local tree = { row("m/r", "a") }
		h.assert_eq(Ref.run(tree, tag_of, resolved("m/r", "z")), refused("refused.entry_gone"))
		h.assert_eq(Ref.run(tree, tag_of, resolved("m/other")), refused("refused.not_shown"))
		h.assert_eq(tree[1].clicks, 0)
	end)

	h.it("reads the reason of a greyed choice row of the same entry only", function()
		local choice = resolved("m/r=v", "a", { type = "choice", value = "v" })
		local tree = { row("m/r", "b", { disabled = true, tooltip = "Other" }) }
		h.assert_eq(Ref.run(tree, tag_of, choice), refused("refused.entry_gone"))
		tree[2] = row("m/r", "a", { disabled = true, tooltip = "Mine" })
		h.assert_eq(Ref.run(tree, tag_of, choice), { status = "refused", reason_text = "Mine" })
	end)

	h.it("asks a list switch for a mode, and refuses one of a list command", function()
		local switch, command = row("m/r", "s", { switch = true, checked = true }), row("m/r", "c")
		local function run(entry, mode)
			return Ref.run({ switch, command }, tag_of, resolved("m/r", entry, { type = "list", mode = mode }))
		end
		h.assert_eq(run("s"), refused("error.mode_required"))
		h.assert_eq(run("c", "toggle"), refused("error.mode_forbidden"))
		h.assert_eq({ switch.clicks, command.clicks }, { 0, 0 })
		h.assert_eq(run("s", "on"), { status = "already" })
		h.assert_eq(run("s", "toggle").status, "ran")
		h.assert_eq(run("c").status, "ran")
		h.assert_eq({ switch.clicks, command.clicks }, { 1, 1 })
	end)

	h.it("reads the kind of a row that is no list from the manifest, not from its mark", function()
		local marked, bare = row("m/r", "a", { switch = true }), row("m/r", "b")
		h.assert_eq(Ref.run({ marked }, tag_of, resolved("m/r", "a")).status, "ran")
		h.assert_eq(Ref.run({ bare }, tag_of, resolved("m/r", "b", { type = "check", mode = "on" })).status, "ran")
	end)

	h.it("reads any tick but true as off", function()
		for _, tick in ipairs({ false, "mixed", 1 }) do
			local built = row("m/r", nil, { checked = tick })
			local function run(mode) return Ref.run({ built }, tag_of, resolved("m/r", nil, { type = "check", mode = mode })).status end
			h.assert_eq(run("off"), "already")
			h.assert_eq(run("on"), "ran")
		end
	end)
end

local function cases_picker()
	local TYPES = { ["m/list"] = "list", ["m/cmd"] = "command" }

	--- The rows the pickers offer, each « reference type », and what was resolved.
	local function offers(tree)
		local out, asked = {}, {}
		local nodes = Ref.picker_tree(tree, tag_of, function(text)
			asked[#asked + 1] = text
			local kind = TYPES[text:match("^[^@:]+")]
			if kind then return { type = kind } end
			return nil, "not_bindable"
		end)
		for _, node in ipairs(Ref.flatten(nodes)) do out[#out + 1] = node.value .. " " .. node.type end
		return out, asked, nodes
	end

	h.it("offers a list entry as a switch or a command, and one with a submenu as a parent", function()
		local tree = {
			row("m/list", "s", { switch = true }), row("m/list", "c"),
			row("m/list", "p", { menu = { row("m/cmd"), row("m/list", "in") } }),
			row("m/list", "empty", { menu = {} }),
		}
		local out, asked, nodes = offers(tree)
		h.assert_eq(out, { "m/list@s check", "m/list@c command", "m/cmd@p command", "m/list@p/in command" })
		h.assert_eq(asked, { "m/list@s", "m/list@c", "m/list@p", "m/cmd@p", "m/list@p/in", "m/list@empty" })
		h.assert_eq(#nodes, 3)
		h.assert_eq(#nodes[3].children, 2)
	end)

	h.it("offers the rows under an untagged row drawn for an entry, and not that row", function()
		local out, _, nodes = offers({ row(nil, "g", { title = "Group", menu = { row("m/cmd") } }), row(nil, "x", { title = "X" }) })
		h.assert_eq(out, { "m/cmd@g command" })
		h.assert_eq(#nodes, 1)
		h.assert_eq(nodes[1].label, "Group")
	end)

	h.it("names a choice with its entry before its value", function()
		h.assert_eq((offers({ row("m/pick=a=b", "e"), row("m/pick=c") })), { "m/pick@e=a=b choice", "m/pick=c choice" })
	end)

	h.it("leaves out the rows two of which share a name", function()
		h.assert_eq((offers({ row("m/cmd", "twin"), row("m/cmd", "twin"), row("m/cmd", "one") })), { "m/cmd@one command" })
		h.assert_eq((offers({ row("m/cmd"), row("m/cmd", "one") })), { "m/cmd@one command" },
			"a row without an entry is not told from the others")
		h.assert_eq((offers({ row("m/cmd") })), { "m/cmd command" })
	end)

	h.it("leaves out a name longer than a reference may be", function()
		local room = Ref.max_ref_bytes() - #"m/cmd@"
		local fit = ("x"):rep(room)
		h.assert_eq((offers({ row("m/cmd", fit), row("m/cmd", fit .. "y") })), { "m/cmd@" .. fit .. " command" })
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	-- The macOS harness installs the real timing registry on demand; Linux loads it itself.
	if h.provide_timings then h.provide_timings() end
	h.describe("menu item ref entries: grammar", cases_grammar)
	h.describe("menu item ref entries: manifest", cases_manifest)
	h.describe("menu item ref entries: finding rows", cases_find)
	h.describe("menu item ref entries: running", cases_run)
	h.describe("menu item ref entries: pickers", cases_picker)
end

return M
