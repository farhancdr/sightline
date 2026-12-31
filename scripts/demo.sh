set -e
D="$1"
[ -d $D ] && exit 0
mkdir -p $D; cd $D
g() { git -c user.name="Mira Olsen" -c user.email=mira@example.com -C "$1" "${@:2}"; }
for r in apps/web apps/mobile services/api services/billing packages/ui infra; do mkdir -p $r; git init -q -b main $r; done
mkdir -p services/api/src/routes services/api/test
cat > services/api/src/session.ts <<'X'
import { randomBytes } from "node:crypto"
import type { Store } from "./store"

export interface Session {
  id: string
  userId: string
  expiresAt: number
}

const TTL = 60 * 60 * 24

export async function createSession(store: Store, userId: string): Promise<Session> {
  const session = {
    id: randomBytes(16).toString("hex"),
    userId,
    expiresAt: Date.now() + TTL * 1000,
  }
  await store.set(session.id, session)
  return session
}

export async function readSession(store: Store, id: string) {
  const session = await store.get(id)
  if (!session) return null
  return session
}

export async function endSession(store: Store, id: string) {
  await store.delete(id)
}
X
cat > services/api/src/store.ts <<'X'
export interface Store {
  get(key: string): Promise<any>
  set(key: string, value: unknown): Promise<void>
  delete(key: string): Promise<void>
}

export function memoryStore(): Store {
  const data = new Map<string, unknown>()
  return {
    get: async (key) => data.get(key),
    set: async (key, value) => void data.set(key, value),
    delete: async (key) => void data.delete(key),
  }
}
X
cat > services/api/src/routes/login.ts <<'X'
import { createSession } from "../session"
import type { Store } from "../store"

export async function login(store: Store, body: { email: string; password: string }) {
  const user = await store.get(`user:${body.email}`)
  if (!user || user.password !== body.password) {
    return { status: 401, body: { error: "Wrong email or password" } }
  }
  const session = await createSession(store, user.id)
  return { status: 200, body: { session: session.id } }
}
X
cat > services/api/test/session.test.ts <<'X'
import { expect, test } from "vitest"
import { createSession, readSession } from "../src/session"
import { memoryStore } from "../src/store"

test("a new session can be read back", async () => {
  const store = memoryStore()
  const session = await createSession(store, "u1")
  expect(await readSession(store, session.id)).toEqual(session)
})
X
cat > services/api/README.md <<'X'
# API

The service behind **Atlas**. Sessions live in Redis and expire after a day.

## Run it

```ts
const store = memoryStore()
const session = await createSession(store, "u1")
```

## Before release

- [x] Hash passwords
- [ ] Rate-limit sign-in
- [ ] Rotate session ids

| Route | Method | Answers |
| --- | --- | --- |
| `/login` | POST | a session id |
| `/me` | GET | the signed-in user |

> Sessions are checked on every request.
X
printf 'node_modules/\ndist/\n' > services/api/.gitignore
g services/api add -A; g services/api commit -qm "Add sessions and sign-in"
echo '{ "name": "api", "version": "0.4.0" }' > services/api/package.json; g services/api add -A; g services/api commit -qm "Add package metadata"
sed -i '' 's/Hash passwords/Hash passwords with scrypt/' services/api/README.md; g services/api commit -qam "Document password hashing"
for r in apps/web apps/mobile services/billing packages/ui infra; do mkdir -p $r/src; for f in index app config theme; do printf 'export const %s = "%s"\n' $f $f > $r/src/$f.ts; done; g $r add -A; g $r commit -qm "Start $(basename $r)"; done
python3 - <<'P'
p='services/api/src/session.ts'; s=open(p).read()
s=s.replace('const TTL = 60 * 60 * 24\n','const TTL = 60 * 60 * 24\nconst RENEW_AFTER = TTL / 2\n')
s=s.replace('  if (!session) return null\n  return session\n','''  if (!session) return null
  if (session.expiresAt < Date.now()) {
    await endSession(store, id)
    return null
  }
  // Active people stay signed in: extend in the second half of the day.
  if (session.expiresAt - Date.now() < RENEW_AFTER * 1000) {
    session.expiresAt = Date.now() + TTL * 1000
    await store.set(id, session)
  }
  return session
''').replace('export async function readSession(store: Store, id: string) {','export async function readSession(store: Store, id: string): Promise<Session | null> {')
open(p,'w').write(s)
p='services/api/src/routes/login.ts'; s=open(p).read()
s=s.replace('user.password !== body.password','!(await verify(body.password, user.hash))').replace('import type','import { verify } from "../password"\nimport type')
open(p,'w').write(s)
open('services/api/src/password.ts','w').write('''import { scrypt, timingSafeEqual } from "node:crypto"
import { promisify } from "node:util"

const derive = promisify(scrypt)

export async function verify(password: string, hash: string) {
  const [salt, key] = hash.split(":")
  const found = (await derive(password, salt, 64)) as Buffer
  return timingSafeEqual(found, Buffer.from(key, "hex"))
}
''')
P
g services/api add src/routes/login.ts
echo 'export const accent = "#4493f8"' >> apps/web/src/theme.ts; echo 'export const dark = true' >> apps/web/src/config.ts; echo 'export const beta = true' >> packages/ui/src/app.ts; echo x > infra/notes.txt
# One commit ahead, so History has something unpushed to mark.
git -C services/api branch -q released HEAD~1; git -C services/api branch -q --set-upstream-to=released
