"""Writes the benchmark inputs into the folder given as argv[1]. Deterministic."""
import os, random, subprocess, sys
out = sys.argv[1]; repo = sys.argv[2]; os.makedirs(out, exist_ok=True)
r = random.Random(7)
def put(name, data): open(f"{out}/{name}", "wb").write(data if isinstance(data, bytes) else data.encode())
words = "user order payment service config client index route token cache retry batch event model store query".split()
def code(i):
    a, b, c = (r.choice(words) for _ in range(3))
    return r.choice([f"  const {a}{b.title()} = await {c}Service.get{b.title()}({i}, '{a}');", f"  // {a} {b} — handles {c}s, “quoted” é",
        f"  if ({a}.{b} > {i} && !{c}) {{ return {a}(\"{b}\"); }}", f"export function {a}{b.title()}({c}: string): number {{", "}", "",
        f"\t{a}.{b}.push({{ id: {i}, name: `{c}` }});"])
def diff(lines, every):
    old, new, body, i = 0, 0, [], 0
    while i < lines:
        if i % every == every - 1:
            for _ in range(r.randint(0, 4)):
                t = code(i); body.append("-" + t); old += 1
                if r.random() < .8: body.append(None); body[-1] = "+" + t.replace("await", "async").replace(" = ", " := ") + ("" if r.random() < .5 else ";"); new += 1
            for _ in range(r.randint(0, 3)): body.append("+" + code(i)); new += 1
        body.append(" " + code(i)); old += 1; new += 1; i += 1
    return f"diff --git a/x.ts b/x.ts\n--- a/x.ts\n+++ b/x.ts\n@@ -1,{old} +1,{new} @@\n" + "\n".join(body) + "\n"
put("medium.ts.diff", diff(2_000, 25)); put("large.ts.diff", diff(20_000, 40)); put("huge.ts.diff", diff(120_000, 400))
put("crlf.ts.diff", diff(500, 10).replace("\n", "\r\n").replace("@@\r\n", "@@\n"))
# Real history: every file diff of the last commits of this repo.
shas = subprocess.run(["git", "-C", repo, "log", "--format=%H", "-n", "12"], capture_output=True, text=True).stdout.split()
n = 0
for s in shas:
    if subprocess.run(["git", "-C", repo, "rev-parse", "-q", "--verify", s + "^"], capture_output=True).returncode: continue
    names = subprocess.run(["git", "-C", repo, "diff", "--name-only", "-z", s + "^", s], capture_output=True, text=True).stdout.split("\0")
    for f in filter(None, names):
        d = subprocess.run(["git", "-C", repo, "--no-pager", "diff", "-M", "--no-color", "--unified=1000000", s + "^", s, "--", f], capture_output=True).stdout
        put(f"real{n:03}{os.path.splitext(f)[1]}.diff", d); n += 1
paths = [f"packages/{r.choice(words)}-{r.choice(words)}/src/{r.choice(words)}/{r.choice(words)}{r.choice(words).title()}{i}.ts" for i in range(50_000)]
put("paths.txt", "\0".join(paths) + "\0")
st = ["# branch.oid 1234567890abcdef", "# branch.head feature/bench", "# branch.upstream origin/feature/bench", "# branch.ab +2 -3"]
for p in paths[:5000]: st.append(r.choice([f"1 .M N... 100644 100644 100644 aaa bbb {p}", f"1 M. N... 100644 100644 100644 aaa bbb {p}", f"1 MM N... 100644 100644 100644 aaa bbb {p}", f"? {p}"]))
put("status.txt", "\0".join(st) + "\0")
put("log.txt", "".join(f"{i:040x}\x1f{i:07x}\x1f{r.choice(words).title()} Doe\x1fx@example.com\x1f{1700000000+i}\x1f{i+1:040x}\x1f{'tag: v'+str(i) if i%50==0 else ''}\x1f{code(i).strip()} | work\x1e\n" for i in range(5000)))
ws = f"{out}/workspace"
if not os.path.exists(ws):
    for g in range(6):
        for k in range(8):
            d = f"{ws}/{r.choice(words)}{g}/svc-{k}"; os.makedirs(d, exist_ok=True)
            subprocess.run(["git", "init", "-q", d], check=True)
            for m in range(12):
                q = f"{d}/src/{r.choice(words)}{m}/{r.choice(words)}"; os.makedirs(q, exist_ok=True); open(f"{q}/a{m}.ts", "w").write("x\n")
            os.makedirs(f"{d}/node_modules/x{k}/lib", exist_ok=True)
