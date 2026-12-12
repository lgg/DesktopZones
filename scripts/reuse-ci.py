"""Find an exact-SHA prior successful main run with usable artifacts."""
import importlib.util
import json
import subprocess
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("promotion", Path(__file__).with_name("verify-promotion.py"))
promotion = importlib.util.module_from_spec(spec)
spec.loader.exec_module(promotion)


def reusable_run(runs, repo, sha, workflow_id, current_id, evidence):
    for run in sorted(runs, key=lambda row: row["id"], reverse=True):
        if run["id"] == current_id:
            continue
        try:
            promotion.validate_run(run, repo, run["id"], sha, workflow_id)
            jobs, artifacts = evidence(run["id"])
            promotion.validate_jobs(jobs, sha, run["run_attempt"])
            promotion.artifacts_by_arch(artifacts, run["id"], sha)
        except (ValueError, KeyError, TypeError) as error:
            print(f"Cannot reuse run {run['id']}: {error}", file=sys.stderr)
            continue
        except (subprocess.CalledProcessError, OSError) as error:
            print(f"Cannot retrieve evidence for run {run['id']}: {error}", file=sys.stderr)
            continue
        return run["id"]
    return None


def api(path, paginate=False):
    args = ["gh", "api"]
    if paginate:
        args += ["--paginate", "--slurp"]
    return json.loads(subprocess.check_output(args + [path]))


def main(repo, sha, current):
    root = f"repos/{repo}/actions"
    workflow_id = api(f"{root}/workflows/macos.yml")["id"]
    pages = api(f"{root}/workflows/{workflow_id}/runs?branch=main&head_sha={sha}&status=success&per_page=100", True)
    runs = [run for page in pages for run in page["workflow_runs"]]
    def evidence(run_id):
        return (api(f"{root}/runs/{run_id}/jobs?filter=all&per_page=100", True),
                api(f"{root}/runs/{run_id}/artifacts?per_page=100"))
    found = reusable_run(runs, repo, sha, workflow_id, int(current), evidence)
    if found is not None:
        print(found)


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (subprocess.CalledProcessError, OSError, ValueError, KeyError, TypeError) as error:
        # Reuse is optional. No positive run ID means perform the full build.
        print(f"CI reuse unavailable; running fresh verification: {error}", file=sys.stderr)
