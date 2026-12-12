"""Offline regression fixtures for preview promotion admission and integrity."""
import importlib.util
import tempfile
import subprocess
from unittest.mock import patch
import unittest
import zipfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("promotion", Path(__file__).with_name("verify-promotion.py"))
promotion = importlib.util.module_from_spec(spec)
spec.loader.exec_module(promotion)


class PromotionTests(unittest.TestCase):
    def setUp(self):
        self.sha = "a" * 40
        self.repo = "owner/repo"
        self.run = dict(id=10, workflow_id=20, head_sha=self.sha, head_branch="main",
                        head_repository={"full_name": self.repo}, repository={"full_name": self.repo},
                        event="push", status="completed", conclusion="success", run_attempt=2)

    def test_run_admission(self):
        promotion.validate_run(self.run, self.repo, 10, self.sha, 20)
        for key, value in (("head_sha", "b" * 40), ("conclusion", "failure"),
                           ("head_branch", "feature"), ("event", "pull_request"), ("workflow_id", 21)):
            with self.subTest(key=key), self.assertRaises(ValueError):
                promotion.validate_run({**self.run, key: value}, self.repo, 10, self.sha, 20)

    def test_job_retry_admission(self):
        steps = [dict(name=name, status="completed", conclusion="success")
                 for name in promotion.REQUIRED_STEPS]
        jobs = [dict(id=i, name=f"macOS {arch}", head_sha=self.sha, run_attempt=attempt,
                     status="completed", conclusion="success", steps=steps)
                for i, (arch, attempt) in enumerate((("arm64", 2), ("x86_64", 1)), 1)]
        pages = [dict(total_count=2, jobs=jobs)]
        promotion.validate_jobs(pages, self.sha, 2)
        with self.assertRaises(ValueError):
            promotion.validate_jobs([dict(total_count=2, jobs=[jobs[0], jobs[0]])], self.sha, 2)
        jobs.append({**jobs[0], "id": 3, "run_attempt": 3, "conclusion": "cancelled"})
        with self.assertRaises(ValueError):
            promotion.validate_jobs([dict(total_count=3, jobs=jobs)], self.sha, 3)

    def test_artifact_origin(self):
        artifacts = [dict(id=i, name=f"desktop-zones-{arch}", expired=False, size_in_bytes=10,
                          digest="sha256:" + "1" * 64,
                          workflow_run={"id": 10, "head_sha": self.sha, "head_branch": "main"})
                     for i, arch in enumerate(promotion.ARCHES, 1)]
        promotion.artifacts_by_arch(dict(total_count=2, artifacts=artifacts), 10, self.sha)
        for change in ({"workflow_run": None}, {"digest": None}, {"expired": True},
                       {"workflow_run": {"id": 10, "head_sha": "b" * 40, "head_branch": "main"}},
                       {"workflow_run": {"id": 10, "head_sha": self.sha, "head_branch": "feature"}}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                promotion.artifacts_by_arch(dict(total_count=2, artifacts=[{**artifacts[0], **change}, artifacts[1]]),
                                            10, self.sha)

    def test_packages_and_tampering(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / "artifact.zip"
            names = promotion.package_names("0.7.3", "arm64")
            files = sorted(names - {"SHA256SUMS-arm64.txt"})
            for name in files:
                (root / name).write_bytes(name.encode())
            manifest = "".join(f"{promotion.digest(root / name)}  ./{name}\n" for name in files)
            def make_archive(tampered=False, extra=False):
                with zipfile.ZipFile(archive, "w") as out:
                    for name in files:
                        out.writestr(name, b"tampered" if tampered else (root / name).read_bytes())
                    out.writestr("SHA256SUMS-arm64.txt", manifest)
                    if extra:
                        out.writestr("../unexpected", b"no")
            make_archive()
            target = root / "valid"
            target.mkdir()
            promotion.extract_verified(archive, target, "0.7.3", "arm64",
                (1, archive.stat().st_size, "sha256:" + promotion.digest(archive)))
            self.assertEqual({p.name for p in target.iterdir()}, names)
            for tampered, extra in ((True, False), (False, True)):
                make_archive(tampered, extra)
                target = root / f"bad-{tampered}"
                target.mkdir()
                with self.assertRaises(ValueError):
                    promotion.extract_verified(archive, target, "0.7.3", "arm64",
                        (1, archive.stat().st_size, "sha256:" + promotion.digest(archive)))
            self.assertFalse((root / "unexpected").exists())

    def test_draft_asset_mismatch(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = root / "package.zip"
            path.write_bytes(b"package")
            asset = dict(name=path.name, state="uploaded", size=path.stat().st_size,
                         digest="sha256:" + promotion.digest(path))
            draft = dict(draft=True, prerelease=False, tag_name="v0.7.3", assets=[asset])
            promotion.validate_draft(draft, root, "0.7.3")
            with self.assertRaises(ValueError):
                promotion.validate_draft({**draft, "prerelease": True}, root, "0.7.3")
            published = {**draft, "draft": False}
            promotion.validate_published(published, root, "0.7.3", stable=True)
            promotion.validate_published({**published, "prerelease": True}, root, "0.7.3")
            for change in ({"prerelease": True}, {"draft": True}, {"tag_name": "v0.7.2"}):
                with self.subTest(change=change), self.assertRaises(ValueError):
                    promotion.validate_published({**published, **change}, root, "0.7.3", stable=True)
            for checksum in (None, "sha256:" + "0" * 64):
                asset["digest"] = checksum
                with self.subTest(checksum=checksum), self.assertRaises(ValueError):
                    promotion.validate_draft(draft, root, "0.7.3")
                with self.subTest(checksum=checksum), self.assertRaises(ValueError):
                    promotion.validate_published(published, root, "0.7.3", stable=True)

    def test_reuse_exact_verified_run(self):
        reuse_spec = importlib.util.spec_from_file_location("reuse", Path(__file__).with_name("reuse-ci.py"))
        reuse = importlib.util.module_from_spec(reuse_spec)
        reuse_spec.loader.exec_module(reuse)
        steps = [dict(name=name, status="completed", conclusion="success") for name in promotion.REQUIRED_STEPS]
        jobs = [dict(id=i, name=f"macOS {arch}", head_sha=self.sha, run_attempt=2,
                     status="completed", conclusion="success", steps=steps)
                for i, arch in enumerate(promotion.ARCHES, 1)]
        def evidence(run_id):
            artifacts = [dict(id=i, name=f"desktop-zones-{arch}", expired=False, size_in_bytes=10,
                              digest="sha256:" + "1" * 64,
                              workflow_run={"id": run_id, "head_sha": self.sha, "head_branch": "main"})
                         for i, arch in enumerate(promotion.ARCHES, 1)]
            if run_id == 15:
                raise subprocess.CalledProcessError(1, ["gh", "api"])
            if run_id == 11:
                artifacts[0]["expired"] = True
            return [dict(total_count=2, jobs=jobs)], dict(total_count=2, artifacts=artifacts)
        runs = [self.run, {**self.run, "id": 11}, {**self.run, "id": 12, "head_sha": "b" * 40},
                {**self.run, "id": 13, "event": "pull_request"}, {**self.run, "id": 14}]
        self.assertEqual(reuse.reusable_run(runs + [{**self.run, "id": 15}], self.repo, self.sha, 20, 14, evidence), 10)
        self.assertIsNone(reuse.reusable_run(runs[1:], self.repo, self.sha, 20, 14, evidence))

    def test_reuse_api_failures_fall_back(self):
        reuse_spec = importlib.util.spec_from_file_location("reuse", Path(__file__).with_name("reuse-ci.py"))
        reuse = importlib.util.module_from_spec(reuse_spec)
        reuse_spec.loader.exec_module(reuse)
        failure = subprocess.CalledProcessError(1, ["gh", "api"])
        with patch.object(reuse, "api", side_effect=failure):
            with self.assertRaises(subprocess.CalledProcessError):
                reuse.main(self.repo, self.sha, 99)
        def evidence(run_id):
            raise failure
        self.assertIsNone(reuse.reusable_run([self.run], self.repo, self.sha, 20, 99, evidence))
        with patch.object(subprocess, "check_output", side_effect=failure):
            # Execute the real entry point; no stdout reuse ID on API failure.
            import runpy
            import sys
            import io
            from contextlib import redirect_stdout
            with patch.object(sys, "argv", ["reuse-ci.py", self.repo, self.sha, "99"]), redirect_stdout(io.StringIO()) as out:
                runpy.run_path(str(Path(__file__).with_name("reuse-ci.py")), run_name="__main__")
            self.assertEqual(out.getvalue(), "")

    def test_outer_digest_required(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / "artifact.zip"
            with zipfile.ZipFile(archive, "w") as out:
                out.writestr("invalid", b"bytes")
            target = root / "dist"
            target.mkdir()
            for checksum in (None, "sha256:" + "0" * 64):
                with self.subTest(checksum=checksum), self.assertRaisesRegex(ValueError, "Artifact digest"):
                    promotion.extract_verified(archive, target, "0.7.3", "arm64",
                        (1, archive.stat().st_size, checksum))
            self.assertEqual(list(target.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
