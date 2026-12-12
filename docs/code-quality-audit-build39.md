# Build 39 audit follow-up

Base: `fc108e94405fa5bacdc98b8fadeefccd8586ee73` (Build 38). Build 37 remains the last verified hosted revision.

- Q18 (medium): build and installer captured staged directory identity after signature verification, so a replacement in that interval could be adopted. Installer also checked the previous bundle identifier before separately acquiring its identity. Bind validation to the directory identity before and after the check, carry the admitted identity into exclusive moves, compare the final signed bundle identity to the original, and enter rollback only once publication begins. This is not a filesystem CAS against unrelated processes or an atomic snapshot of all files inside a bundle.
- Regression sources: wrong bundle identifier, stable signature validation, replacement with an independent identical-plist directory during signature verification. Existing rollback tests retained.

This is a targeted correction from a partial new audit, not a complete new Swift source review. Exact-SHA hosted Swift/packaging verification and native acceptance remain pending. No remote CI or publication requested.
