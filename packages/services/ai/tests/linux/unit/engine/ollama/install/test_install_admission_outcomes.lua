--- tests/unit/ai/engine/ollama/install/test_install_admission_outcomes.lua

--- ==============================================================================
--- MODULE: Ollama Install Admission Outcomes
--- DESCRIPTION:
--- Breaks one port of the admission owner at a time and checks the closed reason
--- the caller reads, the calls that were made and the published state that is
--- left. A port that raises never counts as an answer, whatever it raises.
--- ==============================================================================

local helpers = require("tests.helpers")
local Admission = helpers.fresh_module("ai.engine.ollama.install_admission")

local DIRECTORY = "/private/release/ollama"
local METHODS = { "prepare", "admit_size", "hash_command", "admit_checksum", "extract_command",
	"admit_extraction", "publish_command", "admit_publication" }
local RETAINED = { "prepare_retained", "retained_stage", "admit_retained_extraction" }

--- Keeps every returned value, nils included, so a lost reason is seen.
--- @return table
local function pack(...) return { n = select("#", ...), ... } end

--- Asserts one exact refusal: its first value and its closed reason.
--- @param got table pack() of the call.
--- @param first any nil or false.
--- @param reason string
--- @param label string
local function refuses(got, first, reason, label)
	helpers.assert_eq(got, { n = 2, first, reason }, label)
end

--- The resolver, factory and predicate of an admissible owner.
--- @return table world
local function fixture()
	local w = { calls = {}, walks = 0, clock = 0, consent = true }
	w.resolver = {
		plan = function() return { directory = DIRECTORY } end,
		current = function() w.walks = w.walks + 1; return true end,
		prepare = function(admission) w.calls[#w.calls + 1] = "parent"; w.admission = admission; return true end,
	}
	w.files = { directory = DIRECTORY, published = false }
	for _, name in ipairs(METHODS) do
		w.files[name] = function(...) w.calls[#w.calls + 1] = name; w.given = pack(...); return name .. " value", name .. " detail" end
	end
	w.files.cleanup = function() w.calls[#w.calls + 1] = "cleanup"; return true end
	w.factory = { new = function() return w.files end }
	w.authorized = function() return true end
	function w.new() return Admission.new(w.resolver, w.factory, w.authorized, w.consent, w.reuse) end
	return w
end

--- Adds the three retained methods of the native file owner.
--- @param w table fixture()
local function retain(w)
	for _, name in ipairs(RETAINED) do
		w.files[name] = function() w.calls[#w.calls + 1] = name; return name .. " value" end
	end
end

helpers.describe("Ollama install admission outcomes", function()
	helpers.it("(install-admission-outcomes) each missing port is refused before the plan is read", function()
		local breaks = {
			resolver = function(w) w.resolver = 7 end,
			plan = function(w) w.resolver.plan = nil end,
			current = function(w) w.resolver.current = nil end,
			prepare = function(w) w.resolver.prepare = nil end,
			factory = function(w) w.factory = 7 end,
			new = function(w) w.factory.new = nil end,
			authorized = function(w) w.authorized = true end,
		}
		for name, damage in pairs(breaks) do
			local w = fixture()
			local planned = 0
			w.resolver.plan = function() planned = planned + 1; return { directory = DIRECTORY } end
			damage(w)
			refuses(pack(w.new()), nil, "install_ancestry_port_unavailable", name)
			helpers.assert_eq(planned, 0, name)
		end
	end)

	helpers.it("(install-admission-outcomes) an unusable plan is refused before any file owner exists", function()
		for name, plan in pairs({
			raised = function() error({ directory = DIRECTORY }) end,
			number = function() return 7 end,
			directory = function() return { directory = 7 } end,
		}) do
			local w = fixture()
			local built = 0
			w.resolver.plan = plan
			w.factory.new = function() built = built + 1; return w.files end
			refuses(pack(w.new()), nil, "install_plan_unavailable", name)
			helpers.assert_eq(built, 0, name)
		end
	end)

	helpers.it("(install-admission-outcomes) a refused file owner keeps its own reason, else the closed one", function()
		local w = fixture()
		w.factory.new = function() return nil, "install_directory_invalid" end
		refuses(pack(w.new()), nil, "install_directory_invalid", "the factory's reason")
		w.factory.new = function() return nil end
		refuses(pack(w.new()), nil, "install_file_port_unavailable", "no reason")
		w.factory.new = function() error(w.files) end
		refuses(pack(w.new()), nil, "install_file_port_unavailable", "a raised owner is not an owner")
	end)

	helpers.it("(install-admission-outcomes) a file owner without one of its methods is refused", function()
		local names = { "cleanup" }
		for _, name in ipairs(METHODS) do names[#names + 1] = name end
		for _, name in ipairs(names) do
			local w = fixture()
			w.files[name] = nil
			refuses(pack(w.new()), nil, "install_file_port_unavailable", name)
		end
	end)

	helpers.it("(install-admission-outcomes) the retained methods are admitted together or not at all", function()
		for _, only in ipairs(RETAINED) do
			local w = fixture()
			w.files[only] = function() return true end
			refuses(pack(w.new()), nil, "install_file_port_unavailable", only .. " alone")
		end
		local plain = assert(fixture().new())
		for _, name in ipairs(RETAINED) do helpers.assert_nil(plain[name], name) end
		local w = fixture()
		retain(w)
		local owner = assert(w.new())
		for _, name in ipairs(RETAINED) do helpers.assert_eq(owner[name](), name .. " value") end
		for _, name in ipairs(METHODS) do helpers.assert_eq(owner[name](), name .. " value") end
	end)

	helpers.it("(install-admission-outcomes) a new owner names its directory and is not published", function()
		local owner = assert(fixture().new())
		helpers.assert_eq(owner.directory, DIRECTORY)
		helpers.assert_eq(owner.published, false)
	end)
end)

helpers.describe("Ollama install admission outcomes: file methods", function()
	helpers.it("(install-admission-outcomes) a file method receives its arguments and returns both values", function()
		local w = fixture()
		local owner = assert(w.new())
		helpers.assert_eq(pack(owner.admit_checksum("asset", "receipt")), { n = 2, "admit_checksum value", "admit_checksum detail" })
		helpers.assert_eq(w.given, { n = 2, "asset", "receipt" })
	end)

	helpers.it("(install-admission-outcomes) only literal consent prepares, for both kinds of stage", function()
		for _, name in ipairs({ "prepare", "prepare_retained" }) do
			for _, consent in ipairs({ false, "yes" }) do
				local w = fixture()
				retain(w)
				w.consent = consent
				refuses(pack(assert(w.new())[name]()), nil, "install_consent_unavailable", name)
				helpers.assert_eq(w.calls, {}, name)
			end
			local w = fixture()
			retain(w)
			helpers.assert_eq((assert(w.new())[name]()), name .. " value")
			helpers.assert_eq(w.calls, { "parent", name })
			helpers.assert_eq(w.admission.explicit_consent, true)
			helpers.assert_eq(w.admission.authorized(), true)
		end
	end)

	helpers.it("(install-admission-outcomes) a refused parent keeps its own reason and creates no stage", function()
		for name, case in pairs({
			named = { function() return false, "install_parent_create_refused" end, "install_parent_create_refused" },
			silent = { function() return false end, "install_parent_admission_refused" },
			truthy = { function() return 1 end, "install_parent_admission_refused" },
			raised = { function() error(true) end, "install_parent_admission_refused" },
		}) do
			local w = fixture()
			w.resolver.prepare = case[1]
			refuses(pack(assert(w.new()).prepare()), nil, case[2], name)
			helpers.assert_eq(w.calls, {}, name)
		end
	end)

	helpers.it("(install-admission-outcomes) the ancestry refusal keeps its reason, else the closed one", function()
		local w = fixture()
		local owner = assert(w.new())
		helpers.assert_eq((owner.current()), true)
		for name, case in pairs({
			named = { function() return false, "native_user_identity_changed" end, "native_user_identity_changed" },
			silent = { function() return false end, "install_ancestor_substituted" },
			raised = { function() error(true) end, "install_ancestor_substituted" },
		}) do
			w = fixture()
			w.resolver.current = case[1]
			owner = assert(w.new())
			refuses(pack(owner.current()), false, case[2], name)
			refuses(pack(owner.admit_size()), nil, case[2], name)
			refuses(pack(owner.cleanup()), false, case[2], name)
			helpers.assert_eq(w.calls, {}, name)
		end
	end)

	helpers.it("(install-admission-outcomes) a predicate that raises or answers no true is a stale source", function()
		for name, predicate in pairs({ raised = function() error(true) end, truthy = function() return 1 end }) do
			local w = fixture()
			w.authorized = predicate
			refuses(pack(assert(w.new()).current()), false, "install_source_stale", name)
			helpers.assert_eq(w.walks, 0, name)
		end
	end)
end)

helpers.describe("Ollama install admission outcomes: reuse window", function()
	helpers.it("(install-admission-outcomes) a zero or fractional reuse window is a valid contract", function()
		for _, window in ipairs({ 0, 0.5 }) do
			local w = fixture()
			w.reuse = { window_ms = window, now_ms = function() return w.clock end }
			local owner = assert(w.new())
			owner.current(); owner.current()
			helpers.assert_eq(w.walks, 1, "the same instant is inside the window")
			w.clock = 1
			owner.current()
			helpers.assert_eq(w.walks, 2, "past the window the ancestors are walked again")
		end
	end)

	helpers.it("(install-admission-outcomes) a clock that raises refuses and forgets the admitted walk", function()
		local w = fixture()
		w.reuse = { window_ms = 5, now_ms = function() if w.broken then error(1, 0) end return w.clock end }
		local owner = assert(w.new())
		owner.current()
		w.broken = true
		refuses(pack(owner.current()), false, "install_ancestry_clock_unavailable", "raised clock")
		w.broken = false
		helpers.assert_eq((owner.current()), true)
		helpers.assert_eq(w.walks, 2, "the walk admitted before the failure is not reused")
	end)

	helpers.it("(install-admission-outcomes) publication shows on the owner as soon as the file owner reports it", function()
		local w = fixture()
		local owner = assert(w.new())
		w.files.admit_publication = nil
		w.files.published = 1
		owner.admit_size()
		helpers.assert_eq(owner.published, false, "only a literal publication counts")
		w.files.published = true
		owner.admit_size()
		helpers.assert_eq(owner.published, true)
	end)

	helpers.it("(install-admission-outcomes) cleanup reports a late publication and ends the reused walk", function()
		local w = fixture()
		w.reuse = { window_ms = 5, now_ms = function() return 0 end }
		w.files.cleanup = function() w.files.published = true; return true end
		local owner = assert(w.new())
		owner.current()
		helpers.assert_eq(pack(owner.cleanup()), { n = 1, true })
		helpers.assert_eq(owner.published, true)
		helpers.assert_eq(w.walks, 2)
		owner.current()
		helpers.assert_eq(w.walks, 3, "the cleanup changed the tree, so the next admission walks it")
	end)

	helpers.it("(install-admission-outcomes) a cleanup that does not answer true is a refusal", function()
		for _, answer in ipairs({ false, 1 }) do
			local w = fixture()
			w.files.cleanup = function() return answer end
			refuses(pack(assert(w.new()).cleanup()), false, "install_file_cleanup_refused", tostring(answer))
		end
	end)
end)
