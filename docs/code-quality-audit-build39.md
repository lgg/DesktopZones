# Build 39 audit follow-up

Base: `fc108e94405fa5bacdc98b8fadeefccd8586ee73` (Build 38). Build 37 remains the last verified hosted revision.

- Q18 (medium): build and installer captured staged directory identity after signature verification, so a replacement in that interval could be adopted. Installer also checked the previous bundle identifier before separately acquiring its identity. Bind validation to the directory identity before and after the check, carry the admitted identity into exclusive moves, compare the final signed bundle identity to the original, and enter rollback only once publication begins. This is not a filesystem CAS against unrelated processes or an atomic snapshot of all files inside a bundle.
- Regression sources: wrong bundle identifier, stable signature validation, replacement with an independent identical-plist directory during signature verification. Existing rollback tests retained.

This is a targeted correction from a partial new audit, not a complete new Swift source review. Exact-SHA hosted Swift/packaging verification and native acceptance remain pending. No remote CI or publication requested.

Offline verification on Linux: exact Git blobs `3fedf7221dca1d6461f7167dc90b8f2b0e3fb17d` and `b8f3d78c37ec2d939f96dcbeab3f1c6926a7876a` match local files. `python3 test-install-state.py -v`: 10 passed, one existing Darwin-only integration test skipped by its platform guard. All three added tests passed. No macOS shell/Swift or native behavior tests executed.

Coverage checkpoint: all 42 production Swift files were fetched for a preliminary suspicious-comment/error-handling marker scan, with selected files and call sites manually reviewed. This is not a full line-by-line control-flow review of the large controllers, storage and Finder transaction modules or the 4,444-line Swift test suite; those remain in scope for the owner's requested full review.
