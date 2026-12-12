# Build 43 — targeted regression correction

Base: `d339313c47910b00ffa361dc058bb670822d2066`. Build 42 closed the requested static audit cycle; this is a targeted follow-up, not a new broad audit.

Q26: Build 42 merged invalid CLI syntax and unavailable Finder integration into one stderr-only rejection. Unlike the pre-Build-42 known-command path, that leaves a previous success report intact even though the same named command failed. Distinguish invalid arguments (no authorized report destination) from a valid command on an unavailable build (publish a fresh blocked report at that command's exact destination; exit 2, or 1 if publication fails). Normal startup and the existing explicit write-authorization gates are unchanged. Existing report identity checks remain in force. New source regressions exercise all five commands, both availability states, invalid syntax, normal launch and stale-report replacement. All 930 prior assertion lines retained, 937 total. No macOS compilation/tests, CI or release executed.

The static cycle remains closed; next gate is explicitly authorized exact-SHA hosted verification and separate native acceptance.
