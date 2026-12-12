"""Offline installer rollback state tests. No real application is touched."""
import importlib.util
import plistlib
import tempfile
import sys
import unittest
from unittest.mock import patch
from pathlib import Path

spec = importlib.util.spec_from_file_location("install_state", Path(__file__).with_name("install-state.py"))
state = importlib.util.module_from_spec(spec)
spec.loader.exec_module(state)


class RollbackTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.installed = root / "installed"
        self.staged = root / "stage"
        self.backup = root / "backup"
        self.staged.mkdir()
        self.new = state.identity(self.staged)
        self.installed.mkdir()
        self.old = state.identity(self.installed)

    @staticmethod
    def rename(source, target):
        # The production helper uses Darwin RENAME_EXCL; the fixture supplies
        # a deterministic move under its own private test directory.
        if state.present(target):
            raise FileExistsError(target)
        source.rename(target)

    def move(self, source, target, version):
        state.move_owned(source, target, version, self.rename)

    def rollback(self):
        state.rollback(self.installed, self.staged, self.new, self.backup, self.old, self.rename)

    @staticmethod
    def write_bundle(path, identifier="com.steven.DesktopZones"):
        (path / "Contents").mkdir()
        (path / "Contents" / "Info.plist").write_bytes(
            plistlib.dumps({"CFBundleIdentifier": identifier}))

    def test_bundle_identity_rejects_wrong_identifier(self):
        self.write_bundle(self.installed, "other.application")
        with self.assertRaisesRegex(ValueError, "different application"):
            state.bundle_identity(self.installed)
        self.assertEqual(state.identity(self.installed), self.old)

    def test_bundle_identity_preserves_admitted_directory(self):
        self.write_bundle(self.staged)
        with patch.object(state.subprocess, "run") as verify:
            self.assertEqual(state.bundle_identity(self.staged, True), self.new)
            verify.assert_called_once()

    def test_bundle_replacement_during_signature_check_is_refused(self):
        self.write_bundle(self.staged)
        original = self.staged.with_name("original-stage")
        def substitute(*args, **kwargs):
            self.staged.rename(original)
            self.staged.mkdir()
            self.write_bundle(self.staged)
        with patch.object(state.subprocess, "run", side_effect=substitute):
            with self.assertRaisesRegex(ValueError, "changed during validation"):
                state.bundle_identity(self.staged, True)
        self.assertEqual(state.identity(original), self.new)
        self.assertNotEqual(state.identity(self.staged), self.new)
        self.assertEqual((self.staged / "Contents" / "Info.plist").read_bytes(),
                         (original / "Contents" / "Info.plist").read_bytes())

    def test_before_move(self):
        self.rollback()
        self.assertEqual(state.identity(self.installed), self.old)
        self.assertEqual(state.identity(self.staged), self.new)

    def test_after_backup(self):
        self.move(self.installed, self.backup, self.old)
        self.rollback()
        self.assertEqual(state.identity(self.installed), self.old)
        self.assertFalse(state.present(self.backup))

    def test_after_install(self):
        self.move(self.installed, self.backup, self.old)
        self.move(self.staged, self.installed, self.new)
        self.rollback()
        self.assertEqual(state.identity(self.installed), self.old)
        self.assertEqual(state.identity(self.staged), self.new)

    def test_foreign_destination_preserved(self):
        self.move(self.installed, self.backup, self.old)
        self.installed.mkdir()
        foreign = state.identity(self.installed)
        with self.assertRaises(ValueError):
            self.rollback()
        self.assertEqual(state.identity(self.installed), foreign)
        self.assertEqual(state.identity(self.backup), self.old)

    def test_changed_backup_preserved(self):
        self.move(self.installed, self.backup, self.old)
        self.move(self.staged, self.installed, self.new)
        self.backup.rename(self.backup.with_name("old-original"))
        self.backup.mkdir()
        with self.assertRaises(ValueError):
            self.rollback()
        self.assertEqual(state.identity(self.installed), self.new)

    def test_fresh_install_failure(self):
        self.installed.rmdir()
        self.move(self.staged, self.installed, self.new)
        state.rollback(self.installed, self.staged, self.new, None, "", self.rename)
        self.assertFalse(state.present(self.installed))
        self.assertEqual(state.identity(self.staged), self.new)

    def test_symlink_and_existing_destination(self):
        link = self.backup
        link.symlink_to(self.installed, target_is_directory=True)
        with self.assertRaises(ValueError):
            state.identity(link)
        with self.assertRaises(ValueError):
            self.move(self.staged, self.installed, self.new)
        self.assertEqual(state.identity(self.installed), self.old)

    @unittest.skipUnless(sys.platform == "darwin", "Darwin exclusive rename integration")
    def test_native_exclusive_move(self):
        with self.assertRaises(OSError):
            state.exclusive_rename(self.staged, self.installed)
        self.assertEqual(state.identity(self.installed), self.old)
        self.assertEqual(state.identity(self.staged), self.new)
        state.move_owned(self.staged, self.backup, self.new)
        self.assertEqual(state.identity(self.backup), self.new)


if __name__ == "__main__":
    unittest.main()
