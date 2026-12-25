--- tests/unit/core/ui/webview/test_presentation_custody.lua

--- ==============================================================================
--- MODULE: Declared Webview Presentation Custody (Linux)
--- DESCRIPTION:
--- The three prepare functions against controlled owners: the accepted
--- declaration shape, every refused input, a single revocation at each native
--- call, and every later change the retained predicate must see.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.presentation_world")

local KINDS, copy, world, run = World.KINDS, World.copy, World.world, World.run
local prepared, refused = World.prepared, World.refused

--- Changes of the owners or of the retained declaration.
local function owner_changes(kind)
	local changes = {
		revoked = function(w) w.live = false end,
		locale = function(w) w.code = "en" end,
		locale_raises = function(w) w.hook = function(name) if name == "locale" then error("x") end return false end end,
		compose = function(w) w.policy.compose = function() end end,
		lookup = function(w) w.policy.presentation_for_app = function() end end,
		translate = function(w) w.translator.get = function() end end,
		locale_get = function(w) w.locale.get = function() end end,
		current_locale = function(w) w.locale.current_locale = function() end end,
		policy_meta = function(w) setmetatable(w.policy, {}) end,
		translator_meta = function(w) setmetatable(w.translator, {}) end,
		locale_meta = function(w) setmetatable(w.locale, {}) end,
		retained_meta = function(w) setmetatable(w.first, {}) end,
		retained_title = function(w) w.first.title_key = "other" end,
		retained_label = function(w) w.first[kind.keys[2]] = "other" end,
		retained_platforms = function(w) w.first.platforms = copy(w.first.platforms) end,
		retained_extra = function(w) w.first.extra = true end,
		retained_platforms_meta = function(w) setmetatable(w.first.platforms, {}) end,
		retained_platform = function(w) w.first.platforms[2] = "ahk" end,
		retained_platform_gone = function(w) w.first.platforms[2] = nil end,
		retained_platform_added = function(w) w.first.platforms[3] = "ahk" end,
	}
	return changes
end

--- Changes of what the lookup declares now.
local function source_changes(kind)
	return {
		source_title = function(w) w.declaration.title_key = "other" end,
		source_label = function(w) w.declaration[kind.keys[2]] = "other" end,
		source_extra = function(w) w.declaration.extra = true end,
		source_no_platforms = function(w) w.declaration.platforms = "hs" end,
		source_platforms_meta = function(w)
			w.hook = function(name)
				if name ~= "lookup" then return false end
				local out = copy(w.declaration)
				setmetatable(out.platforms, {})
				return true, out
			end
		end,
		source_meta = function(w)
			w.hook = function(name)
				if name ~= "lookup" then return false end
				return true, setmetatable(copy(w.declaration), {})
			end
		end,
		source_raises = function(w) w.hook = function(name) if name == "lookup" then error("x") end return false end end,
		source_platform = function(w) w.declaration.platforms = { "hs", "ahk" } end,
		source_platform_gone = function(w) w.declaration.platforms = { "hs" } end,
		source_platform_added = function(w) w.declaration.platforms = { "hs", "linux", "ahk" } end,
	}
end

local function later_changes(kind)
	local changes = owner_changes(kind)
	for name, change in pairs(source_changes(kind)) do changes[name] = change end
	return changes
end

local function register_inputs(kind)
	helpers.describe("webview " .. kind.name .. " inputs", function()
		helpers.it("prepares the declared strings and asks each owner for the declared identity", function()
			local w = prepared(kind)
			local seen = {}
			for _, call in ipairs(w.log) do
				if call[1] == "lookup" then helpers.assert_eq(call, { "lookup", "my_app1", "view_1", "hs" }) end
				if call[1] == "translate" then seen[#seen + 1] = call[2] end
			end
			helpers.assert_eq(seen, kind.name == "prepare" and { "app.title", "app.label" } or { "app.title" })
		end)

		helpers.it("admits each of the three platforms and keys with digits, dots and underscores", function()
			for _, platform in ipairs({ "ahk", "hs", "linux" }) do
				prepared(kind, function(w) w.platform = platform; w.declaration.platforms = { "ahk", "hs", "linux" } end)
			end
			local w = world(kind)
			w.declaration.title_key = "a1_b.c2"
			local out = run(kind, w)
			helpers.assert_true(out ~= nil and out.title:find("tr:a1_b.c2", 1, true) == 1)
		end)

		helpers.it("refuses a wrong identity, platform or current predicate before asking anyone", function()
			local bad = {}
			for _, value in ipairs({ "", "A", "1a", "_a", "a-b", "a.b", "a b", "aB", 3, false }) do
				bad[#bad + 1] = { "app", value }
				bad[#bad + 1] = { "id", value }
			end
			for _, value in ipairs({ "mac", "", "HS", 1 }) do bad[#bad + 1] = { "platform", value } end
			for _, value in ipairs({ true, "current", setmetatable({}, { __call = function() return true end }) }) do
				bad[#bad + 1] = { "current", value }
			end
			for _, case in ipairs(bad) do
				local w = refused(kind, function(w)
					w[case[1]] = case[2]
					-- The declaration lists the platform, so only the input guard can refuse.
					if case[1] == "platform" then w.declaration.platforms = { case[2] } end
				end, case[1] .. " " .. tostring(case[2]))
				helpers.assert_eq(#w.log, 0, "no owner is asked")
			end
		end)

		helpers.it("refuses owners that are not plain tables of functions", function()
			for _, owner in ipairs({ "policy", "translator", "locale" }) do
				local w = refused(kind, function(w) setmetatable(w[owner], {}) end, "a metatable on " .. owner)
				helpers.assert_eq(#w.log, 0)
				refused(kind, function(w) w[owner] = "text" end, "a scalar " .. owner)
			end
			for _, port in ipairs({ { "policy", "presentation_for_app" }, { "policy", "compose" }, { "translator", "get" },
				{ "locale", "get" }, { "locale", "current_locale" } }) do
				for _, value in ipairs({ false, "text" }) do
					local w = refused(kind, function(w) w[port[1]][port[2]] = value or nil end, port[1] .. "." .. port[2])
					helpers.assert_eq(#w.log, 0)
					helpers.assert_eq(w.currents, 0)
				end
				end
		end)
	end)
end

local function register_owners(kind)
	helpers.describe("webview " .. kind.name .. " owners", function()
		helpers.it("accepts only a literal true from the current predicate", function()
			for _, value in ipairs({ false, 1, "yes" }) do
				local w = refused(kind, function(w) w.live = value end, "current " .. tostring(value))
				helpers.assert_eq(#w.log, 0)
			end
		end)

		helpers.it("needs a locale code before reading the declaration", function()
			for _, value in ipairs({ "", 3, false, "raise" }) do
				local w = refused(kind, function(w)
					w.hook = function(name)
						if name ~= "locale" then return false end
						if value == "raise" then error("no locale") end
						return true, value or nil
					end
				end, "locale " .. tostring(value))
				helpers.assert_eq(#w.log, 1, "the declaration is not read")
			end
		end)

		helpers.it("refuses a lookup that fails or answers no plain declaration", function()
			for _, value in ipairs({ "raise", "text", "meta" }) do
				local w = refused(kind, function(w)
					w.hook = function(name)
						if name ~= "lookup" then return false end
						if value == "raise" then error("no declaration") end
						if value == "meta" then return true, setmetatable(copy(w.declaration), {}) end
						return true, value
					end
				end, "lookup " .. value)
				helpers.assert_eq(#w.log, 2, "nothing is translated")
			end
		end)
	end)
end

local function register_shape(kind)
	helpers.describe("webview " .. kind.name .. " declaration", function()
		helpers.it("refuses a declaration of another shape before translating", function()
			local bad = {
				title_upper = function(d) d.title_key = "App.title" end,
				title_digit = function(d) d.title_key = "1app" end,
				title_space = function(d) d.title_key = "app title" end,
				title_dash = function(d) d.title_key = "app-title" end,
				title_empty = function(d) d.title_key = "" end,
				title_number = function(d) d.title_key = 3 end,
				no_platforms = function(d) d.platforms = nil end,
				scalar_platforms = function(d) d.platforms = "hs" end,
				meta_platforms = function(d) d.platforms = setmetatable({ "hs" }, {}) end,
				extra_field = function(d) d.extra = "x" end,
			}
			if kind.name == "prepare" then
				bad.no_label = function(d) d.label_key = nil end
				bad.bad_label = function(d) d.label_key = "Label" end
			else
				bad.no_kind = function(d) d.kind = nil end
				bad.other_kind = function(d) d.kind = "dialog" end
			end
			for name, platforms in pairs({
				empty = {}, not_selected = { "ahk", "linux" }, unknown = { "hs", "mac" }, repeated = { "hs", "hs" },
				zero = { [0] = "hs" }, fourth = { [4] = "hs" }, fraction = { [1.5] = "hs" }, named = { first = "hs" },
				hole = { [2] = "hs" }, gap = { "hs", [3] = "ahk" },
			}) do
				bad["platforms_" .. name] = function(d) d.platforms = platforms end
			end
			for name, mutate in pairs(bad) do
				local w = world(kind)
				mutate(w.declaration)
				local declaration = w.declaration
				w.hook = function(call) if call == "lookup" then return true, declaration end return false end
				helpers.assert_nil(run(kind, w), kind.name .. " refuses " .. name)
				helpers.assert_eq(#w.log, 2, name .. " is refused before any translation")
			end
		end)
	end)
end

local function register_strings(kind)
	helpers.describe("webview " .. kind.name .. " strings", function()
		helpers.it("refuses strings the translator or composer cannot give", function()
			local cases = { { "translate", "" }, { "translate", 3 }, { "translate", "raise" }, { "translate", "echo" },
				{ "compose", "" }, { "compose", 3 }, { "compose", "raise" } }
			for _, case in ipairs(cases) do
				refused(kind, function(w)
					w.hook = function(name, _, argument)
						if name ~= case[1] then return false end
						if case[2] == "raise" then error("refused") end
						if case[2] == "echo" then return true, argument end
						return true, case[2]
					end
				end, case[1] .. " " .. tostring(case[2]))
			end
			-- A composer may return the title unchanged: a product name is a whole caption.
			local w = world(kind)
			w.hook = function(name, _, argument) if name == "compose" then return true, argument end return false end
			local out = run(kind, w)
			helpers.assert_eq(out.caption, out.title)
		end)

		if kind.name == "prepare" then
			helpers.it("refuses an untranslated label", function()
				refused(kind, function(w)
					w.hook = function(name, _, argument)
						if name == "translate" and argument == "app.label" then return true, argument end
						return false
					end
				end, "an echoed label")
			end)
		end
	end)
end

local function register_revocation(kind)
	helpers.describe("webview " .. kind.name .. " revocation", function()
		helpers.it("is refused by one revocation seen at any point, and stops there", function()
			local total = prepared(kind).currents
			local reference = world(kind)
			run(kind, reference)
			local during = reference.currents
			helpers.assert_true(during > 0 and total > during)
			for at = 1, during do
				local w = world(kind)
				local seen
				w.on_current = function(n)
					if n == at then seen = #w.log; return true, false end
					return false
				end
				helpers.assert_nil(run(kind, w), "revoked at check " .. at)
				helpers.assert_eq(#w.log, seen, "no owner is called after the refused check " .. at)
			end
		end)

		helpers.it("stops after a native call that replaced an owner function", function()
			local reference = world(kind)
			run(kind, reference)
			local swaps = {
				function(w) w.policy.compose = function() end end,
				function(w) w.policy.presentation_for_app = function() end end,
				function(w) w.translator.get = function() end end,
				function(w) w.locale.get = function() end end,
				function(w) w.locale.current_locale = function() end end,
				function(w) setmetatable(w.policy, {}) end,
				function(w) setmetatable(w.translator, {}) end,
				function(w) setmetatable(w.locale, {}) end,
			}
			for at = 1, #reference.log do
				for index, swap in ipairs(swaps) do
					local w = world(kind)
					w.hook = function(_, n) if n == at then swap(w) end return false end
					helpers.assert_nil(run(kind, w), "swap " .. index .. " at call " .. at)
					helpers.assert_eq(#w.log, at, "swap " .. index .. " stops at call " .. at)
				end
			end
		end)

		helpers.it("reports a revocation at any check of the retained predicate", function()
			local w, out = prepared(kind)
			local before = w.currents
			helpers.assert_eq(out.current(), true)
			local checks = w.currents - before
			for at = 1, checks do
				local start = w.currents
				w.on_current = function(n) if n == start + at then return true, false end return false end
				helpers.assert_eq(out.current(), false, "revoked at check " .. at)
				w.on_current = nil
				helpers.assert_eq(out.current(), true)
			end
		end)
	end)
end

local function register_changes(kind)
	helpers.describe("webview " .. kind.name .. " changes", function()
		helpers.it("is not current after any owner, locale or declaration change", function()
			local changes = later_changes(kind)
			for name, change in pairs(changes) do
				local w, out = prepared(kind)
				change(w)
				local ok, result = pcall(out.current)
				helpers.assert_true(ok, name .. " must not raise")
				helpers.assert_eq(result, false, name)
			end
		end)
	end)
end

local function register_suffix(kind)
	helpers.describe("webview " .. kind.name .. " suffix", function()
		helpers.it("is not current when the last lookup revokes an owner", function()
			local w, out = prepared(kind)
			w.hook = function(name) if name == "lookup" then w.translator.get = function() end end return false end
			helpers.assert_eq(out.current(), false)
		end)

		if kind.suffix then
			helpers.it("takes a suffix of one line of valid text up to 1024 bytes", function()
				for _, suffix in ipairs({ "x", " é…", string.rep("a", 1024) }) do
					local w = world(kind)
					w.suffix = suffix
					local out = run(kind, w)
					helpers.assert_eq(out and out.title, "tr:app.title" .. suffix)
				end
				local bad = { "", string.rep("a", 1025), "a\nb", "a\tb", "a\127", "a\0b", "a\226\128\168b",
					"a\226\128\169b", "\226\128\168", "\226\128\169", "a\255", 3, false }
				for _, suffix in ipairs(bad) do
					local w = refused(kind, function(w) w.suffix = suffix end, "suffix " .. tostring(suffix))
					helpers.assert_eq(#w.log, 0)
				end
				local w = refused(kind, function(w) w.suffix = nil end, "no suffix")
				helpers.assert_eq(#w.log, 0)
			end)
		end
	end)
end

local function register_raised(kind)
	helpers.describe("webview " .. kind.name .. " raised answers", function()
		helpers.it("never reads what an owner raised as its answer", function()
			for _, port in ipairs({ "locale", "lookup" }) do
				refused(kind, function(w)
					w.hook = function(name)
						if name == port then error(port == "locale" and w.code or copy(w.declaration), 0) end
						return false
					end
				end, port .. " raising its answer")
				local w, out = prepared(kind)
				w.hook = function(name)
					if name == port then error(port == "locale" and w.code or copy(w.declaration), 0) end
					return false
				end
				helpers.assert_eq(out.current(), false, port .. " raising later")
			end
		end)

		helpers.it("refuses a declaration raised by the first lookup alone", function()
			refused(kind, function(w)
				w.hook = function(name)
					if name == "lookup" then w.hook = nil; error(copy(w.declaration), 0) end
					return false
				end
			end, "one raised declaration")
		end)

		helpers.it("refuses a scalar owner or platform list without raising", function()
			refused(kind, function(w) w.policy = 3 end, "a number policy")
			refused(kind, function(w) w.declaration.platforms = 3 end, "a number of platforms")
		end)

		helpers.it("refuses an echoed title even when every other string is translated", function()
			refused(kind, function(w)
				w.hook = function(name, _, argument)
					if name == "translate" and argument == "app.title" then return true, argument end
					return false
				end
			end, "an echoed title")
		end)
	end)
end

for _, kind in ipairs(KINDS) do
	register_raised(kind)
	register_inputs(kind)
	register_owners(kind)
	register_strings(kind)
	register_changes(kind)
	register_suffix(kind)
	register_shape(kind)
	register_revocation(kind)
end
