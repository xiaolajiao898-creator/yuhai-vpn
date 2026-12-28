"""把自动测试的截图、结果和每个任务的日志放到一个单独的结果分支，方便不登录也能看。

    python3 publish-results.py <下载好的结果目录> <结果分支名>

只在 test/ 开头的测试分支上用。结果分支每次整个换新，不带历史，不影响别的分支。
里面只有示例数据的截图，没有账号和钥匙。
"""
import json
import os
import pathlib
import subprocess
import sys
import urllib.request

from PIL import Image

root, branch = pathlib.Path(sys.argv[1]), sys.argv[2]
repo, run = os.environ["GITHUB_REPOSITORY"], os.environ["GITHUB_RUN_ID"]
assert branch.startswith("results/"), branch
root.mkdir(parents=True, exist_ok=True)

for png in root.rglob("*.png"):
    try:
        Image.open(png).convert("RGB").save(png.with_suffix(".jpg"), quality=84)
        png.unlink()
    except OSError:
        pass  # 没截成的图留着原样，好查原因

for log in [*root.rglob("*.txt"), *root.rglob("*.log")]:
    if log.stat().st_size > 3_000_000:  # 系统日志很长，留最后 3 MB
        log.write_bytes(log.read_bytes()[-3_000_000:])


def api(path):
    """日志会跳转到存储服务器，那边不认 GitHub 的令牌，所以跳转后不带上。"""
    q = urllib.request.Request(f"https://api.github.com/repos/{repo}/{path}")
    q.add_unredirected_header("Authorization", "Bearer " + os.environ["GH_TOKEN"])
    with urllib.request.urlopen(q, timeout=60) as r:
        return r.read()


logs, rows = root / "logs", []
logs.mkdir(exist_ok=True)
for job in json.loads(api(f"actions/runs/{run}/jobs?per_page=100"))["jobs"]:
    bad = [s["name"] for s in job["steps"] if s["conclusion"] == "failure"]
    rows.append(f"| {job['conclusion'] or job['status']} | {job['name']} | {'、'.join(bad)} |")
    if job["status"] != "completed" or job["conclusion"] == "skipped":
        continue
    try:
        text = api(f"actions/jobs/{job['id']}/logs").decode("utf-8", "replace")
        name = "".join(c if c.isalnum() else "-" for c in job["name"])
        # 失败的留长一点，成功的留结尾。
        (logs / f"{job['conclusion']}-{name}.txt").write_text(text[-(600_000 if job["conclusion"] == "failure" else 60_000):])
    except OSError as e:
        rows.append(f"| 日志没取到 | {job['name']} | {e} |")

parts = [f"# 测试结果 {os.environ['GITHUB_REF_NAME']} @ {os.environ['GITHUB_SHA'][:7]}",
         f"第 {os.environ['GITHUB_RUN_NUMBER']} 次运行：https://github.com/{repo}/actions/runs/{run}",
         "| 结果 | 任务 | 出错的步骤 |\n|---|---|---|\n" + "\n".join(rows)]
for md in sorted(root.rglob("result.md")):
    parts.append(f"## {md.parent.name}\n\n" + md.read_text(encoding="utf-8"))
(root / "README.md").write_text("\n\n".join(parts) + "\n", encoding="utf-8")

git = ["git", "-C", str(root)]
subprocess.run([*git, "init", "-q", "-b", "results"], check=True)
subprocess.run([*git, "add", "-A"], check=True)
subprocess.run([*git, "-c", "user.name=yuhai-ci", "-c", "user.email=noreply@yhvpn.io", "commit", "-q", "-m",
                f"测试结果 {os.environ['GITHUB_SHA'][:7]}"], check=True)
url = f"https://x-access-token:{os.environ['GH_TOKEN']}@github.com/{repo}.git"
subprocess.run([*git, "push", "-q", "-f", url, f"results:refs/heads/{branch}"], check=True)
print("放到了", branch)
