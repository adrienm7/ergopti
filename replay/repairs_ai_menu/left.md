# mutation/repairs_ai_menu: what is left

The five repairs are done and pushed. Only the proof of whole Windows files is unfinished.

- Judge the open mutants of `apps/ergoptia/src/windows/ai/ui/menu/{build_coordinator,menu_main,settings,profiles,api_entries}.ahk` with `tools/mutation/run.cjs tools/mutation/modules/ai-windows-ui.mutation.json --workers=4`: 316 were open when the last run began, 59 of them judged at 16:48 (Paris), no survivor named. About two a minute.
- Then the same run with `--check-equivalents` (about 350 listed equivalents of these files, some already judged).
- Then `--prove-kept` on these five files: not started.
- `06b4085cb115de56.jsonl.gz` here holds the Windows verdicts of 16:48 (Paris): unpack it into `.mutation-cache/` of a checkout of the branch before the runs. The commit after it changed one JSON file, which may void a part of it.
- The mutants of the lines this branch changed are all settled (Windows 52, macOS 46): no survivor.
- `api_entries.ahk`, `_LLM_Menu_PromptApiEntry`: `LLM_AuxBegin("api_validation:…")` has no guard. When it throws, the entry is saved but the user is not told. Seen, not repaired.
- Scan of the check `windows-proxy-override-e2e` not recorded in `check-scans.json`: it does not pass on this host, cause not looked for.
- To try on a real Windows: a damaged entry in the stored prompt profiles keeps the AI menu; the log names `managed_post_pull` after a model download.
- To try on a real Mac: the API test of the active entry still shows its verdict once.
