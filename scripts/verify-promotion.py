"""Validate immutable CI artifacts before preview promotion; no network or builds."""
import hashlib
import json
import plistlib
import re
import shutil
import stat
import sys
import zipfile
from pathlib import Path

ARCHES = ("arm64", "x86_64")
REQUIRED_STEPS = {
    "Toolchain and architecture",
    "Run full self-tests and verify release ZIP",
    "Validate architecture and prepare installation image",
    "Upload verified main-branch packages",
}
MAX_BYTES = 1024 * 1024 * 1024


def require(condition, message):
    if not condition:
        raise ValueError(message)


def load(root, name):
    return json.loads((root / name).read_text())


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            result.update(chunk)
    return result.hexdigest()


def validate_run(run, repo, run_id, sha, workflow_id):
    require(run["id"] == run_id and run["workflow_id"] == workflow_id,
            "Unexpected CI run or workflow")
    require(run["head_sha"] == sha and run["head_branch"] == "main",
            "Source commit or branch differs")
    require(run["head_repository"]["full_name"] == repo and
            run["repository"]["full_name"] == repo, "Foreign repository")
    require(run["event"] in ("push", "workflow_dispatch") and
            run["status"] == "completed" and run["conclusion"] == "success",
            "CI must be a successful main-branch run")
    require(isinstance(run["run_attempt"], int) and run["run_attempt"] > 0,
            "Invalid run attempt")


def validate_jobs(pages, sha, attempt):
    jobs = [job for page in pages for job in page["jobs"]]
    require(bool(pages) and all(page["total_count"] == len(jobs) for page in pages) and
            len({job["id"] for job in jobs}) == len(jobs), "Incomplete or duplicate job listing")
    for arch in ARCHES:
        candidates = [job for job in jobs if job["name"] == f"macOS {arch}"]
        require(bool(candidates), f"Missing {arch} job")
        job = max(candidates, key=lambda item: (item["run_attempt"], item["id"]))
        require(job["head_sha"] == sha and job["run_attempt"] <= attempt and
                job["status"] == "completed" and job["conclusion"] == "success",
                f"{arch} did not pass")
        passed = {step["name"] for step in job["steps"]
                  if step["status"] == "completed" and step["conclusion"] == "success"}
        require(REQUIRED_STEPS <= passed, f"{arch} verification steps missing")


def artifacts_by_arch(payload, run_id, sha):
    artifacts = payload["artifacts"]
    require(payload["total_count"] == len(artifacts) == len(ARCHES),
            "Expected exactly two artifacts")
    require({item["name"] for item in artifacts} ==
            {f"desktop-zones-{arch}" for arch in ARCHES}, "Unexpected artifact names")
    result = {}
    for arch in ARCHES:
        item = next(item for item in artifacts if item["name"] == f"desktop-zones-{arch}")
        require(not item["expired"] and isinstance(item["id"], int) and item["id"] > 0,
                f"{arch} artifact unavailable")
        require(0 < item["size_in_bytes"] <= MAX_BYTES, "Invalid artifact size")
        origin = item.get("workflow_run")
        require(isinstance(origin, dict) and origin.get("id") == run_id and
                origin.get("head_sha") == sha and origin.get("head_branch") == "main",
                "Artifact origin missing or differs")
        checksum = item.get("digest")
        require(isinstance(checksum, str) and re.fullmatch(r"sha256:[0-9a-f]{64}", checksum),
                "Artifact digest missing or invalid")
        result[arch] = (item["id"], item["size_in_bytes"], checksum)
    require(result["arm64"][0] != result["x86_64"][0], "Duplicate artifact ID")
    return result


def package_names(version, arch):
    return {f"Desktop-Zones-{version}-{arch}.zip",
            f"Desktop-Zones-{version}-{arch}.dmg", f"SHA256SUMS-{arch}.txt"}


def extract_verified(archive, target, version, arch, metadata):
    expected = package_names(version, arch)
    _, size, checksum = metadata
    require(archive.stat().st_size == size and 0 < size <= MAX_BYTES, "Artifact size mismatch")
    require(isinstance(checksum, str) and checksum == "sha256:" + digest(archive),
            "Artifact digest missing or mismatch")
    with zipfile.ZipFile(archive) as source:
        entries = source.infolist()
        require(len(entries) == len(expected) and {e.filename for e in entries} == expected,
                "Unexpected archive entries")
        require(sum(e.file_size for e in entries) <= MAX_BYTES, "Uncompressed artifact too large")
        for entry in entries:
            kind = stat.S_IFMT(entry.external_attr >> 16)
            require(not entry.is_dir() and kind in (0, stat.S_IFREG) and entry.file_size > 0,
                    "Non-regular or empty package")
            with source.open(entry) as src, (target / entry.filename).open("xb") as dst:
                shutil.copyfileobj(src, dst, 1024 * 1024)
    manifest = target / f"SHA256SUMS-{arch}.txt"
    require(manifest.stat().st_size <= 1024, "Checksum manifest too large")
    hashes = {}
    for line in manifest.read_text(encoding="ascii").splitlines():
        match = re.fullmatch(r"([0-9a-f]{64}) [ *](?:\./)?([^/]+)", line)
        require(match is not None, "Invalid checksum manifest")
        checksum, name = match.groups()
        require(name not in hashes, "Duplicate checksum")
        hashes[name] = checksum
    require(set(hashes) == expected - {manifest.name}, "Checksum filenames differ")
    for name, checksum in hashes.items():
        require(digest(target / name) == checksum, f"Package checksum mismatch: {name}")


def validate_draft(payload, target, version):
    require(payload["draft"] is True and payload["prerelease"] is False,
            "Expected a normal release draft")
    validate_release_assets(payload, target, version)


def validate_published(payload, target, version, stable=False):
    require(payload["draft"] is False and isinstance(payload["prerelease"], bool),
            "Expected a published release")
    if stable:
        require(payload["prerelease"] is False, "Release is still a prerelease")
    validate_release_assets(payload, target, version)


def validate_release_assets(payload, target, version):
    require(payload["tag_name"] == f"v{version}", "Unexpected release tag")
    expected = {p.name: p for p in target.iterdir()}
    assets = payload["assets"]
    require(len(assets) == len(expected) and {a["name"] for a in assets} == set(expected),
            "Draft assets differ")
    for asset in assets:
        path = expected[asset["name"]]
        require(asset["state"] == "uploaded" and asset["size"] == path.stat().st_size,
                "Draft asset upload incomplete")
        require(asset.get("digest") == "sha256:" + digest(path),
                "Draft asset digest missing or mismatch")


def main(action, root, repo, run_id, sha):
    require(re.fullmatch(r"[0-9a-f]{40}", sha), "Invalid source SHA")
    workflow_id = int((root / "workflow-id").read_text())
    run = load(root, "run.json")
    validate_run(run, repo, run_id, sha, workflow_id)
    require((root / "ancestry").read_text().strip() in ("ahead", "identical"),
            "Verified commit is not an ancestor of promotion main")
    validate_jobs(load(root, "jobs.json"), sha, run["run_attempt"])
    artifacts = artifacts_by_arch(load(root, "artifacts.json"), run_id, sha)
    with (root / "Info.plist").open("rb") as file:
        version = plistlib.load(file)["CFBundleShortVersionString"]
    require(isinstance(version, str) and re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version),
            "Invalid source version")
    if action == "plan":
        for arch in ARCHES:
            (root / f"{arch}.id").write_text(str(artifacts[arch][0]))
        (root / "version").write_text(version)
    elif action == "packages":
        after = load(root, "run-after.json")
        validate_run(after, repo, run_id, sha, workflow_id)
        require(after["run_attempt"] == run["run_attempt"], "CI attempt changed")
        require(artifacts_by_arch(load(root, "artifacts-after.json"), run_id, sha) == artifacts,
                "Artifact set changed")
        target = root / "dist"
        target.mkdir()
        for arch in ARCHES:
            extract_verified(root / f"{arch}.zip", target, version, arch, artifacts[arch])
    elif action == "draft":
        validate_draft(load(root, "draft.json"), root / "dist", version)
    elif action == "existing":
        validate_published(load(root, "existing.json"), root / "dist", version)
    elif action == "latest":
        published = load(root, "published.json")
        latest = load(root, "latest.json")
        validate_published(published, root / "dist", version, stable=True)
        validate_published(latest, root / "dist", version, stable=True)
        require(published["id"] == latest["id"], "Latest points to a different release")
    else:
        raise ValueError("Unknown validation action")


if __name__ == "__main__":
    try:
        action, root, repo, run_id, sha = sys.argv[1:]
        main(action, Path(root), repo, int(run_id), sha)
    except (ValueError, KeyError, TypeError, OSError, zipfile.BadZipFile) as error:
        sys.exit(f"Preview promotion refused: {error}")
