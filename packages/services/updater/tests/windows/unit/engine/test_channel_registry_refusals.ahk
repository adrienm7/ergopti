; tests/unit/updater/engine/test_channel_registry_refusals.ahk

; ==============================================================================
; MODULE: Update Channel Registry Refusal Tests
; DESCRIPTION:
; What the channel registry refuses instead of guessing: generated data with one
; thing wrong, a tag that only resembles a release, and a question about a
; channel or a list that does not exist. A silent default here would offer one
; channel's build to the users of another.
; ==============================================================================

#Requires AutoHotkey v2.0

; What building the registry says about the shipped data after one change, or ""
; when it is admitted.
_UpdChanRef_Refusal(Change) {
	Data := UpdateChannelRegistryData()
	Replaced := Change(Data)
	try UpdateChannels_BuildRegistry(IsObject(Replaced) ? Data : Replaced == "text" ? "text" : Data)
	catch ValueError as Refusal
		return Refusal.Message
	return ""
}

_UpdChanRef_Data() {
	AssertEqual("", _UpdChanRef_Refusal((Data) => 0), "the shipped data is admitted")
	Cases := [
		[(Data) => "text", "unsupported schema version"],
		[(Data) => Data.Delete("schema_version"), "unsupported schema version"],
		[(Data) => Data["schema_version"] := 2, "unsupported schema version"],
		[(Data) => Data.Delete("channels"), "no channel is declared"],
		[(Data) => Data["channels"] := Map("id", "main"), "no channel is declared"],
		[(Data) => Data["channels"] := [], "no channel is declared"],
		[(Data) => Data["channels"][2].Delete("id"), "channel #2 has an invalid id"],
		[(Data) => Data["channels"][2]["id"] := 7, "channel #2 has an invalid id"],
		[(Data) => Data["channels"][1]["id"] := "Main", "channel #1 has an invalid id"],
		[(Data) => Data["channels"][1]["id"] := "main`n", "channel #1 has an invalid id"],
		[(Data) => Data["channels"][2]["id"] := "main", "channel id main is declared twice"],
		[(Data) => Data["channels"][2]["aliases"] := ["main"], "alias main is declared twice"],
		[(Data) => Data["channels"][2]["aliases"] := ["stable"], "alias stable is declared twice"],
		[(Data) => Data.Delete("unreleased_build_channel"), "unreleased_build_channel names no channel"],
		[(Data) => Data["unreleased_build_channel"] := "stable", "unreleased_build_channel names no channel"]]
	for Index, Pair in Cases
		AssertEqual("Update channel registry: " . Pair[2], _UpdChanRef_Refusal(Pair[1]), "case " . Index)
}
Test("Update channels: malformed channel data is refused with its first problem", _UpdChanRef_Data)

_UpdChanRef_Index() {
	Registry := UpdateChannels_BuildRegistry(UpdateChannelRegistryData())
	AssertEqual(1, Registry.ById["main"]["rank"], "the first channel is the most stable")
	AssertEqual(2, Registry.ById["dev"]["rank"])
	AssertEqual("main", Registry.Aliases["stable"])
	AssertEqual(1, Registry.Aliases.Count)
	AssertEqual(ObjPtr(_UpdateChannels_Registry()), ObjPtr(_UpdateChannels_Registry()), "the registry is built once")
	try UpdateChannels_Field("beta", "rank")
	catch ValueError as Refusal
		AssertContains(Refusal.Message, "beta", "the refusal names the unknown channel")
	try UpdateChannels_Field([], "rank")
	catch ValueError as Refusal
		AssertEqual("Unknown update channel: Array", Refusal.Message, "a value that is no text is named by its type")
	AssertEqual("", UpdateChannels_Resolve(1))
	AssertEqual("", UpdateChannels_Resolve("nightly"))
}
Test("Update channels: the registry is indexed once and names what it refuses", _UpdChanRef_Index)

_UpdChanRef_Tags() {
	for Tag in ["V1.2.3", " v1.2.3`r`n", "`t1.2.3 "]
		AssertEqual("main", UpdateChannels_ForTag(Tag), "a tag is read without its blanks: " . Tag)
	for Tag in [0, Map(), "", "vv1.2.3", "x1.2.3", "1.2", "1.2.3+build", "1.2.3-dev.1+build", "1.2.3-dev+build.1", "1.2.3-", "1.2.3-dev", "1.2.3-dev.", "1.2.3-dev..1",
		"1.2.3-dev.0", "1.2.3-dev.1.2", "1.2.3-Dev.1", "1.2.3-dev.1x", "01.2.3", "1.02.3", "1.2.03", "1.2.3`nx"]
		AssertEqual("", UpdateChannels_ForTag(Tag), "not a release of any channel: " . (Tag is String ? Tag : Type(Tag)))
	AssertFalse(UpdateChannels_Matches("beta", "v1.2.3"), "an unknown channel owns no release")
	AssertFalse(UpdateChannels_VisibleIn("beta", "v1.2.3"), "an unknown channel lists no release")
	AssertFalse(UpdateChannels_VisibleIn("dev", "nightly"), "a foreign tag is listed nowhere")
}
Test("Update channels: a tag that only resembles a release belongs to no channel", _UpdChanRef_Tags)

; The rules no shipped channel uses: a fixed core and a label without a counter.
_UpdChanRef_Rules() {
	Matches(Core, Rule, Tag) => _UpdateChannels_MatchesRule(
		Map("tag_core", Core, "tag_prerelease", Rule), _UpdateChannels_ParseTag(Tag))
	Nightly := Map("label", "nightly", "counter", false)
	AssertTrue(Matches("0.0.0", Nightly, "v0.0.0-nightly"))
	AssertFalse(Matches("0.0.0", Nightly, "v0.0.1-nightly"), "another core is another release")
	AssertFalse(Matches("0.0.0", Nightly, "v0.0.0-nightly.1"), "a label without a counter stands alone")
	AssertFalse(Matches("0.0.0", Nightly, "v0.0.0"), "a stable tag is no prerelease")
	AssertFalse(Matches("semver", 0, "v1.0.0-dev.1"), "a prerelease is no stable tag")
	AssertTrue(Matches("semver", 0, "v1.0.0"))
	AssertFalse(Matches("semver", 0, "nightly"))
}
Test("Update channels: a channel may fix its core or drop the counter", _UpdChanRef_Rules)

_UpdChanRef_Questions() {
	AssertEqual(0, UpdateChannels_PickLatest("v1.0.0", "main"), "no list, no pick")
	AssertEqual(0, UpdateChannels_PickLatest(["v1.0.0"], "beta"), "no channel, no pick")
	AssertEqual(2, UpdateChannels_PickLatest(["v1.0.0", "v1.1.0", "v1.1.0"], "main"), "the first of two equal tags is kept")
	try UpdateChannels_PickLatestWith([], "main", 0)
	catch ValueError as Refusal
		AssertEqual("UpdateChannels_PickLatestWith needs a Carries predicate", Refusal.Message)
	try UpdateChannels_NewerElsewhere([], "main", "v0.9.0", 0)
	catch ValueError as Refused
		AssertEqual("UpdateChannels_NewerElsewhere needs a Carries predicate or none", Refused.Message)
	AssertTrue(IsSet(Refusal) && IsSet(Refused), "a predicate is required even for an empty list")
	for Arguments in [["v1.0.0", "main"], [["v1.0.0"], "beta"]] {
		AssertEqual(0, UpdateChannels_PickLatestWith(Arguments[1], Arguments[2], (*) => true, &Skipped))
		AssertEqual(0, Skipped.Length, "nothing was looked at")
	}
	Dev := Map("tag", "v1.0.1-dev.1", "published_at", "2026-01-02T00:00:00Z")
	AssertEqual(1, UpdateChannels_NewerElsewhere([Dev], "main", "v0.9.0").Length)
	AssertEqual(0, UpdateChannels_NewerElsewhere("text", "main", "v0.9.0").Length, "no list, no channel")
	AssertEqual(0, UpdateChannels_NewerElsewhere([Dev], "beta", "v0.9.0").Length, "an unknown view lists nothing")
	AssertEqual(1, UpdateChannels_NewerElsewhere([Map("tag", "", "published_at", ""), Dev], "main", "v0.9.0").Length,
		"an entry without a tag is left out")
	Undated := Map("tag", "v1.0.1-dev.1", "published_at", "")
	AssertEqual(0, UpdateChannels_NewerElsewhere([Undated], "main", "v0.9.0").Length, "a release without a date is not newer")
	; The installed build is listed twice: its first entry gives its date.
	Installed := Map("tag", "v1.0.0", "published_at", "2026-01-03T00:00:00Z")
	Again := Map("tag", "v1.0.0", "published_at", "2026-01-01T00:00:00Z")
	AssertEqual(0, UpdateChannels_NewerElsewhere([Installed, Again, Dev], "main", "v1.0.0").Length)
	AssertEqual(1, UpdateChannels_NewerElsewhere([Again, Installed, Dev], "main", "v1.0.0").Length)
	; An installed build without a date predates the list.
	AssertEqual(1, UpdateChannels_NewerElsewhere([Map("tag", "v1.0.0", "published_at", ""), Dev], "main", "v1.0.0").Length)
	Same := Map("tag", "v1.0.1-dev.1", "published_at", "2026-01-01T00:00:00Z")
	AssertEqual(0, UpdateChannels_NewerElsewhere([Again, Same], "main", "v1.0.0").Length, "published together is not newer")
	Foreign := Map("tag", "website", "published_at", "2026-01-03T00:00:00Z")
	AssertEqual(1, UpdateChannels_NewerElsewhere([Foreign, Again, Dev], "main", "v1.0.0").Length, "a tag of no channel is not the installed build")
}
Test("Update channels: a question without a list or a channel has no answer", _UpdChanRef_Questions)

_UpdChanRef_Offers() {
	AssertFalse(UpdateChannels_ShouldOffer("v1.0.0", "v1.0.0", "main", "main"), "the installed release is not offered again")
	AssertFalse(UpdateChannels_ShouldOffer("v1.0.0-dev.2", "v0.9.0", "dev", "beta"),
		"a build of no known channel is not migrated")
	AssertFalse(UpdateChannels_ShouldOffer("v1.0.0-dev.2", "v0.9.0", "main", "main"), "a view offers only what it lists")
}
Test("Update channels: an unknown installed channel is offered nothing", _UpdChanRef_Offers)
