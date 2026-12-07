"""Find an unexpired signed artifact from a successful main build of this commit."""

import json
import os
import subprocess
import sys


def pages(endpoint):
    result = subprocess.run(
        ["gh", "api", "--paginate", "--slurp", endpoint],
        check=True, capture_output=True, text=True,
    )
    return json.loads(result.stdout)


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def select_for_tag(sha, tag_ref):
    # Checkout can replace the local tag with the peeled commit from the push event.
    release_ref = "refs/luotopia/release-tag"
    git("fetch", "--no-tags", "origin", f"+{tag_ref}:{release_ref}")
    if git("rev-parse", f"{release_ref}^{{commit}}") != sha:
        raise ValueError(f"Remote release tag {tag_ref} does not point to checked-out commit {sha}")

    artifact_id = ""
    if git("cat-file", "-t", release_ref) == "tag":
        artifact_id = git(
            "for-each-ref", "--format=%(contents:trailers:key=Artifact-ID,valueonly)", release_ref
        )
    run_id, artifact_id = select(sha, artifact_id)
    return run_id, artifact_id, git("rev-parse", release_ref)


def select(sha, artifact_id):
    if artifact_id and not artifact_id.isdecimal():
        raise ValueError("Artifact-ID must be a single numeric Actions artifact ID")
    repo = os.environ["GITHUB_REPOSITORY"]
    runs = pages(f"repos/{repo}/actions/workflows/release-apk.yml/runs"
                 f"?branch=main&head_sha={sha}&status=success&per_page=100")
    candidates = []
    for page in runs:
        for run in page["workflow_runs"]:
            if (run["event"] not in ("push", "workflow_dispatch")
                    or run["head_sha"] != sha or run["head_branch"] != "main"
                    or run["conclusion"] != "success"):
                continue
            run_id = run["id"]
            # A rerun may leave artifacts from older, failed attempts.
            name = f"signed-apk-{sha}-{run['run_attempt']}"
            for batch in pages(f"repos/{repo}/actions/runs/{run_id}/artifacts?per_page=100"):
                for asset in batch["artifacts"]:
                    if asset["name"] == name and not asset["expired"]:
                        if not artifact_id or str(asset["id"]) == artifact_id:
                            candidates.append((run_id, asset["id"]))
    if len(candidates) != 1:
        ids = [asset_id for _, asset_id in candidates]
        raise ValueError(f"Expected one accepted main artifact, found {ids}. "
                         "Check build status, retention and the Artifact-ID tag trailer.")
    return candidates[0]


if __name__ == "__main__":
    run_id, artifact_id, tag_object = select_for_tag(*sys.argv[1:])
    print(f"run_id={run_id}")
    print(f"artifact_id={artifact_id}")
    print(f"tag_object={tag_object}")
