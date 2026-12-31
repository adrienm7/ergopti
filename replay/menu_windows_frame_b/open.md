# menu_windows_frame_b: what stays open

`manifest_menu.ahk` at 04ccd9ab3a. The four survivors of parts 3, 5 and 6 were repaired before the
order to stop repairing came: tests only, no source change. Their commits are on the code branch or, until
it is pushed, in `commits-not-pushed.patch`; the tool's own verdict on them is in `repaired.json.gz`.

| Line | Occurrence | Replacement | Seen |
| ---: | ---: | --- | --- |
| 1010 | 7 | `0` -> `1` | repaired by « manifest refused rows: a refused command counts for no row » |
| 2514 | 1 | `!(Row is Map) \|\| Row["submenu"] != Sub` -> `(false)` | repaired by « manifest refused rows: a refused parent is not reported as the bad row of a list » |
| 268 | 1 | `"caption_count_policy"` -> `""` | repaired by « manifest refused rows: a count policy on a row that shows no count refuses the row » |
| 268 | 1 | whole condition -> `(false)` | same test |

Judged in another way than the stock command, since they do not end within two hours: lines 2639 and 3277
(equivalents of parts 5 and 8), whose tests were dealt over four workers. Both survived, once. Three tests
of the keyboard layout matrix gave no result there, with or without the mutant.
