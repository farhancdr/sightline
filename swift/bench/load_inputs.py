"""Writes a made-up workspace into argv[1]: 61 git repos: one with 20,000 files and 1,500 changes, one with a
long architecture document that holds 24 Mermaid diagrams, and one with a 12,000-line file changed every 10 lines. The same every time."""
import os, random, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
root = sys.argv[1]; r = random.Random(11)
if os.path.exists(f"{root}/.done"): sys.exit()
if os.path.isdir(root) and os.listdir(root): sys.exit(f"{root} is not empty: delete it first")
env = {**os.environ, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_AUTHOR_DATE": "2026-01-01T00:00:00Z", "GIT_COMMITTER_DATE": "2026-01-01T00:00:00Z"}
def git(d, *a): subprocess.run(["git", "-C", d, "-c", "user.name=Mira Olsen", "-c", "user.email=mira@example.com", *a], check=True, env=env, stdout=subprocess.DEVNULL)
words = "user order payment service config client index route token cache retry batch event model store query".split()
def put(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "w").write(t)
def code(n):
    out = []
    for i in range(n):
        a, b, c = (r.choice(words) for _ in range(3))
        out.append(r.choice([f"  const {a}{b.title()} = await {c}Service.get{b.title()}({i}, '{a}');", f"  // {a} {b} handles {c}s", f"export function {a}{b.title()}{i}({c}: string): number {{", f"  if ({a}.{b} > {i}) {{ return {a}(\"{b}\"); }}", "}", ""]))
    return "\n".join(out) + "\n"
def repo(path, files, changed, commits=1):
    d = f"{root}/{path}"; os.makedirs(d, exist_ok=True); names = []
    for i in range(files):
        n = f"src/{words[i % 16]}/{words[i // 16 % 16]}/{r.choice(words)}-{i}.ts"; names.append(n); put(f"{d}/{n}", code(r.randint(5, 60)))
    return d, names, changed
repos = [repo("platform", 20_000, 1_500)]
for i in range(58): repos.append(repo(f"{['apps', 'services', 'packages', 'infra/modules'][i % 4]}/{words[i % 16]}-{i}", r.randint(20, 200), r.choice([0, 0, 2, 5, 20])))
kinds = [
    lambda n: "flowchart LR\n" + "\n".join(f"  n{i}[{r.choice(words).title()} {i}] --> n{r.randrange(i + 1, 26)}{{{r.choice(words)}?}}" for i in range(25)) + "\n  subgraph Edge\n    n0\n    n1\n  end",
    lambda n: "sequenceDiagram\n" + "\n".join(f"  participant {w.title()}" for w in words[:6]) + "\n" + "\n".join(f"  {r.choice(words[:6]).title()}->>{r.choice(words[:6]).title()}: {r.choice(words)} {i}" for i in range(24)),
    lambda n: "classDiagram\n" + "\n".join(f"  class {w.title()} {{\n    +id string\n    +{r.choice(words)}() void\n  }}" for w in words[:10]) + "\n" + "\n".join(f"  {words[i].title()} <|-- {words[i + 1].title()}" for i in range(9)),
    lambda n: "stateDiagram-v2\n  [*] --> S0\n" + "\n".join(f"  S{i} --> S{i + 1}: {r.choice(words)}" for i in range(12)) + "\n  S12 --> [*]",
    lambda n: "erDiagram\n" + "\n".join(f"  {words[i].upper()} ||--o{{ {words[i + 1].upper()} : has\n  {words[i].upper()} {{\n    string id\n    int {words[i + 2]}\n  }}" for i in range(9)),
    lambda n: "gantt\n  dateFormat YYYY-MM-DD\n  section Plan\n" + "\n".join(f"  {r.choice(words)} {i} :t{i}, 2026-01-{i + 1:02d}, {r.randint(2, 9)}d" for i in range(18)),
]
doc = ["# Platform architecture\n"]
for n in range(24):
    doc.append(f"## {n + 1}. {r.choice(words).title()} {r.choice(words)}\n\n" + " ".join(r.choice(words) for _ in range(120)).capitalize() + f". See `{r.choice(words)}.ts`.\n")
    doc.append("```mermaid\n" + kinds[n % 6](n) + "\n```\n")
    doc.append("| Name | Owner | Notes |\n|---|---|---|\n" + "\n".join(f"| {r.choice(words)} | {r.choice(words)} | **{r.choice(words)}** {r.choice(words)} |" for _ in range(12)) + "\n")
    doc.append("```ts\n" + code(30) + "```\n")
put(f"{root}/architecture/ARCHITECTURE.md", "\n".join(doc)); repos.append((f"{root}/architecture", [], 0))
plans = [(d, [(n, code(4)) for n in names[::max(1, len(names) // changed)][:changed]] if changed else []) for d, names, changed in repos]
def commit(plan):
    d, edits = plan; git(d, "init", "-q", "-b", "main"); git(d, "add", "-A"); git(d, "commit", "-qm", "Start")
    for i, (n, extra) in enumerate(edits):
        if i % 5 == 4: open(f"{d}/{n}.new.ts", "w").write(extra)
        else: open(f"{d}/{n}", "a").write(extra)
    if edits: git(d, "add", edits[0][0])
os.makedirs(f"{root}/generated"); lines = code(12_000).split("\n"); put(f"{root}/generated/client.ts", "\n".join(lines))
with ThreadPoolExecutor(6) as pool: list(pool.map(commit, plans))
commit((f"{root}/generated", []))
put(f"{root}/generated/client.ts", "\n".join(l + " // v2" if i % 10 == 0 else l for i, l in enumerate(lines)))
open(f"{root}/.done", "w").close()
