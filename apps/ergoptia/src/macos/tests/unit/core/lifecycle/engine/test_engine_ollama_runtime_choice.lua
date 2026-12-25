--- tests/unit/core/lifecycle/engine/test_engine_ollama_runtime_choice.lua

--- ==============================================================================
--- MODULE: Ollama Migration Choice Exact Contract
--- DESCRIPTION:
--- What can be issued, what a choice requires, and that consumption matches every
--- bound value exactly once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Choice = require("core.lifecycle.engine.core.ollama_runtime_choice")

local SOURCE, TARGET, STORE = "/fixture/ollama", "/fixture/native", "/fixture/models"

local function yes() return true end

local function chosen(is_current)
	local decision = assert(Choice.new_migration(SOURCE, "app", TARGET, STORE, is_current or yes))
	assert(Choice.choose(decision, "install_native"))
	return decision
end

local function consume(decision) return Choice.consume(decision, SOURCE, "app", TARGET, STORE) end

helpers.describe("source classification (engine-runtime-choice)", function()
	helpers.it("classifies every source label", function()
		helpers.assert_eq(Choice.classify("native_managed"), "native")
		for _, kind in ipairs({ "app", "user_app", "homebrew", "managed", "path" }) do
			helpers.assert_eq(Choice.classify(kind), "foreign", kind)
		end
		for _, kind in ipairs({ "native", "", "other" }) do helpers.assert_eq(Choice.classify(kind), "unknown", kind) end
		helpers.assert_eq(Choice.classify(nil), "unknown")
	end)
end)

helpers.describe("migration issuance (engine-runtime-choice)", function()
	local function issue(source, kind, target, store, current)
		return Choice.new_migration(source, kind, target, store, current or yes)
	end

	helpers.it("issues for a foreign source or for no source at all", function()
		helpers.assert_not_nil(issue(SOURCE, "homebrew", TARGET, STORE))
		helpers.assert_not_nil(issue("", nil, TARGET, nil))
	end)

	helpers.it("refuses every inconsistent or unsafe binding", function()
		helpers.assert_nil(issue(SOURCE, "native_managed", TARGET, nil))
		helpers.assert_nil(issue(SOURCE, "other", TARGET, nil))
		helpers.assert_nil(issue(SOURCE, nil, TARGET, nil))
		helpers.assert_nil(issue("", "app", TARGET, nil))
		helpers.assert_nil(issue("relative", "app", TARGET, nil))
		helpers.assert_nil(issue(nil, "app", TARGET, nil))
		helpers.assert_nil(issue(5, "app", TARGET, nil))
		for _, byte in ipairs({ "\0", "\1", "\31", "\127", "\n" }) do
			helpers.assert_nil(issue(SOURCE .. byte, "app", TARGET, nil))
			helpers.assert_nil(issue(SOURCE, "app", TARGET .. byte, nil))
			helpers.assert_nil(issue(SOURCE, "app", TARGET, "models" .. byte))
		end
		helpers.assert_not_nil(issue(SOURCE .. " é", "app", TARGET, "models ~é"))
		helpers.assert_nil(issue(SOURCE, "app", "", nil))
		helpers.assert_nil(issue(SOURCE, "app", "relative", nil))
		helpers.assert_nil(issue(SOURCE, "app", nil, nil))
		helpers.assert_nil(issue(SOURCE, "app", TARGET, 5))
		helpers.assert_nil(Choice.new_migration(SOURCE, "app", TARGET, nil, true))
		for _, current in ipairs({ function() return false end, function() return 1 end, function() error(true) end }) do
			helpers.assert_nil(issue(SOURCE, "app", TARGET, nil, current))
		end
	end)
end)

helpers.describe("migration choice and consumption (engine-runtime-choice)", function()
	helpers.it("discards the decision on any other choice", function()
		local decision = assert(Choice.new_migration(SOURCE, "app", TARGET, STORE, yes))
		helpers.assert_eq(Choice.choose(decision, "keep"), false)
		helpers.assert_eq(Choice.choose(decision, "install_native"), false)
		helpers.assert_eq(Choice.cancel(decision), false)
		helpers.assert_eq(Choice.choose({}, "install_native"), false)
		helpers.assert_eq(Choice.cancel({}), false)
	end)

	helpers.it("does not select while currency is refused, and may be asked again", function()
		local mode = "ok"
		local decision = assert(Choice.new_migration(SOURCE, "app", TARGET, STORE, function()
			if mode == "raise" then error(true) end
			if mode == "one" then return 1 end
			return true
		end))
		for _, refused in ipairs({ "raise", "one" }) do
			mode = refused
			helpers.assert_eq(Choice.choose(decision, "install_native"), false, refused)
			mode = "ok"
			helpers.assert_eq(consume(decision), false, "not selected")
		end
		helpers.assert_eq(Choice.choose(decision, "install_native"), true)
		helpers.assert_eq((consume(decision)), true)
	end)

	helpers.it("matches every bound value before spending", function()
		local decision = chosen()
		helpers.assert_eq(Choice.consume(decision, "/other", "app", TARGET, STORE), false)
		helpers.assert_eq(Choice.consume(decision, SOURCE, "path", TARGET, STORE), false)
		helpers.assert_eq(Choice.consume(decision, SOURCE, "app", "/other", STORE), false)
		helpers.assert_eq(Choice.consume(decision, SOURCE, "app", TARGET, nil), false)
		helpers.assert_eq((consume(decision)), true)
		helpers.assert_eq(consume(decision), false)
		helpers.assert_eq(Choice.cancel(decision), false)
	end)

	helpers.it("keeps the decision when currency fails at consumption", function()
		local mode = "ok"
		local decision = chosen(function()
			if mode == "raise" then error(true) end
			if mode == "one" then return 1 end
			return true
		end)
		for _, refused in ipairs({ "raise", "one" }) do
			mode = refused
			helpers.assert_eq(consume(decision), false, refused)
		end
		mode = "ok"
		helpers.assert_eq((consume(decision)), true)
	end)
end)

helpers.describe("migration reentry and currency (engine-runtime-choice)", function()
	helpers.it("refuses reentrant choosing and consuming, and honors a cancellation inside them", function()
		for _, stage in ipairs({ "choose", "consume" }) do
			local decision, active
			local inner = {}
			decision = assert(Choice.new_migration(SOURCE, "app", TARGET, STORE, function()
				if active then
					active = false
					inner.choose = Choice.choose(decision, "install_native")
					inner.discard = Choice.choose(decision, "install_native")
					inner.consume = consume(decision)
				end
				return true
			end))
			if stage == "consume" then assert(Choice.choose(decision, "install_native")) end
			active = true
			if stage == "choose" then
				helpers.assert_eq(Choice.choose(decision, "install_native"), true)
			else
				helpers.assert_eq((consume(decision)), true)
			end
			helpers.assert_eq(inner, { choose = false, discard = false, consume = false }, stage)

			local cancelled, arm
			cancelled = assert(Choice.new_migration(SOURCE, "app", TARGET, STORE, function()
				if arm then Choice.cancel(cancelled) end
				return true
			end))
			if stage == "consume" then assert(Choice.choose(cancelled, "install_native")) end
			arm = true
			if stage == "choose" then
				helpers.assert_eq(Choice.choose(cancelled, "install_native"), false)
			else
				helpers.assert_eq(consume(cancelled), false)
			end
		end
	end)

	helpers.it("hands back a currency predicate that only a literal true satisfies", function()
		local mode, guard = "ok", nil
		local nested
		local decision = chosen(function()
			if mode == "raise" then error(true) end
			if mode == "one" then return 1 end
			if mode == "reenter" then mode = "ok"; nested = guard() end
			return true
		end)
		local consumed
		consumed, guard = consume(decision)
		helpers.assert_eq(consumed, true)
		helpers.assert_eq(guard(), true)
		helpers.assert_eq(guard(), true, "the predicate is reusable")
		for _, refused in ipairs({ "raise", "one" }) do
			mode = refused
			helpers.assert_eq(guard(), false, refused)
		end
		mode = "reenter"
		helpers.assert_eq(guard(), true)
		helpers.assert_eq(nested, false, "a reentrant check is refused")
	end)
end)
