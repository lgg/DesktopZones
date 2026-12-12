# Build 42 — static audit closure

Base: `adb2df86ccb1691ff29efbdffa2b3bca050e8a12`. Build 37 remains the last hosted-verified revision.

- Q23: CLI argument admission previously ignored repeated identical commands and unknown preview flags, allowing accidental GUI startup or ambiguous execution. Reserved arguments now fail closed; duplicate permissions and conflicting flags are refused. Existing explicit write authorization and lifecycle checks remain.
- Q24: acceptance report replacement checked only bytes, and the report directory could be a symlink. Exact endpoint identity and directory admission are checked before publication; independently replaced files are retained. The existing background batch identity worker replaces synchronous per-file CLI reads. This is not filesystem CAS.
- Q25: six mandatory fixture guards could return silently from watcher/native-hide tests. Each now explicitly fails if the fixture is absent. All 908 previous assertion lines remain in order, 930 total; 50 named test functions are invoked by the self-test entry point. Assertions are source counts, not executed results or coverage.

Reviewed remaining AppDelegate diagnostics and five acceptance commands, startup/exit paths, matrix outcomes, test registration and early-return guards. Diagnostic summary remains read-only and redacted. The owner-requested static cycle closes at this revision; this is not a claim of exhaustive branch coverage or platform correctness. Prior Build 37 coverage: lines 45.68%, functions 51.53%, regions 46.26%. New macOS compilation/tests, artifact validation, and native acceptance remain outstanding at this historical checkpoint. No CI or release started.
