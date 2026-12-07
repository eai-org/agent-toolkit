import type { EngineInterface } from 'claude-code'
import type { Numbers, Tokens } from '../types'

// name -> "file:line"
export type Defs = Map<string, string>

const SKIP_DIR = /(^|\/)(node_modules|\.git|dist|build|out|vendor|venv|\.venv|__pycache__|coverage|\.next|target|migrations|fixtures|tests?|__tests__|spec)(\/|$)/
const SKIP_FILE = /(^|\/)(test_[^/]*|[^/]*(_test|\.test|\.spec|\.gen|\.min|\.d)\.[a-z]+)$/

// Regexes, not a parser: nested and dynamic definitions are missed.
const DEFS: [RegExp, RegExp[]][] = [
  [/\.py$/, [/^(?:async\s+)?def\s+([A-Za-z]\w*)/gm, /^class\s+([A-Za-z]\w*)/gm]],
  [/\.[cm]?[jt]sx?$/, [
    /^export\s+(?:default\s+)?(?:async\s+)?(?:function\*?|class|const|let|var)\s+([A-Za-z_$][\w$]*)/gm,
    /^(?:async\s+)?function\*?\s+([A-Za-z_$][\w$]*)/gm,
  ]],
  [/\.go$/, [/^func\s+(?:\([^)]*\)\s*)?([A-Za-z]\w*)/gm]],
  [/\.rs$/, [/^(?:pub\s+)?(?:async\s+)?fn\s+(\w+)/gm]],
  [/\.rb$/, [/^\s*def\s+(?:self\.)?([A-Za-z]\w*[?!]?)/gm]],
]

const GREP_DEFS = '^[[:space:]]*(export|async|def|class|function|func|pub|fn)[[:space:]]'

const GENERIC = new Set(['main', 'init', 'run', 'get', 'set', 'test', 'setup', 'open', 'close', 'read', 'write', 'start', 'stop', 'load', 'save', 'update', 'create', 'delete', 'handle', 'render', 'index', 'new', 'call', 'apply'])

const isCode = (file: string) => DEFS.some(([ext]) => ext.test(file))

const isSource = (file: string) => isCode(file) && !SKIP_DIR.test(file) && !SKIP_FILE.test(file)

function defsIn(file: string, text: string): string[] {
  const rules = DEFS.find(([ext]) => ext.test(file))?.[1] ?? []
  const names = new Set<string>()
  for (const re of rules) for (const m of text.matchAll(re)) if (m[1]) names.add(m[1])
  return [...names]
}

type Hit = { file: string; line: string; text: string }

// `git grep -n` output, one "file:line:text" row each.
export const hits = (stdout: string): Hit[] =>
  stdout.split('\n').flatMap(row => {
    const m = /^(.+?):(\d+):(.*)$/.exec(row)
    return m ? [{ file: m[1] ?? '', line: m[2] ?? '', text: m[3] ?? '' }] : []
  })

function parseDefs(stdout: string): Defs {
  const known: Defs = new Map()
  for (const hit of hits(stdout)) {
    if (!isSource(hit.file)) continue
    for (const name of defsIn(hit.file, hit.text.trimStart())) {
      if (!known.has(name)) known.set(name, `${hit.file}:${hit.line}`)
    }
  }
  return known
}

function addedLines(before: string, after: string): string {
  const old = new Set(before.split('\n'))
  return after.split('\n').filter(line => !old.has(line)).join('\n')
}

function callsIn(text: string, known: Defs, own: string[]): string[] {
  const names = new Set<string>()
  for (const m of text.matchAll(/(?<![\w$])([A-Za-z_$][\w$]*)\s*\(/g)) {
    const name = m[1] ?? ''
    if (known.has(name) && !own.includes(name) && !GENERIC.has(name.toLowerCase())) names.add(name)
  }
  return [...names]
}

// Windows paths may use either slash.
export function inProject(file: string, root: string): boolean {
  const f = file.replace(/\\/g, '/')
  const r = root.replace(/\\/g, '/').replace(/\/+$/, '')
  return f === r || f.startsWith(`${r}/`)
}

const TEST_CMD = /\b(npm (run )?test|pnpm (run )?test|yarn test|bun test|npx (jest|vitest)|jest|vitest|pytest|python3? -m pytest|go test|cargo test|mvn test|gradle test|rspec|phpunit|dotnet test|node --test|deno test|make test)\b/

export const isTestCommand = (command: string) => TEST_CMD.test(command)

// Pass and fail counts from pytest, jest/vitest, cargo, node --test and TAP.
function testCounts(output: string): { passed?: number; failed?: number } {
  const num = (re: RegExp) => {
    const m = re.exec(output)
    return m ? Number(m[1]) : undefined
  }
  return {
    passed: num(/(\d+) (?:passed|passing)\b/) ?? num(/(?:ℹ |# )pass (\d+)/),
    failed: num(/(\d+) (?:failed|failing)\b/) ?? num(/(?:ℹ |# )fail (\d+)/),
  }
}

const NO_TOKENS: Tokens = { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }

type Usage = { input_tokens: number; output_tokens: number; cache_read_input_tokens: number; cache_creation_input_tokens: number }

const addTokens = (t: Tokens, u: Usage): Tokens => ({
  input: t.input + u.input_tokens,
  output: t.output + u.output_tokens,
  cacheRead: t.cacheRead + u.cache_read_input_tokens,
  cacheWrite: t.cacheWrite + u.cache_creation_input_tokens,
})

const union = (a: string[], b: string[]) => [...new Set([...a, ...b])]

// what /clear starts over
const TASK = { spent: 0, turns: 0, talking: false, turnCosts: [], tokens: NO_TOKENS, busyMs: 0, reused: [], created: [], removed: [], openCallers: [], tests: { state: 'none' as const } }
export const EMPTY: Numbers = { ...TASK, cost: 0, project: '', session: '' }

// the cost baseline stays
export const cleared = (n: Numbers): Numbers => ({ ...n, ...TASK })

// the cost so far is the baseline for the next turn's own cost
// a resumed conversation brings its turns along, a cleared one counts from 0
export const started = (n: Numbers, s: { project: string; session: string; cost?: number; turns?: number }): Numbers => ({
  ...n,
  project: s.project,
  session: s.session,
  cost: s.cost ?? n.cost,
  turns: s.turns ?? n.turns,
  talking: n.talking || (s.turns ?? 0) > 0,
})

export function edited(n: Numbers, file: string, before: string, after: string, known: Defs): Numbers {
  const oldDefs = defsIn(file, before)
  const newDefs = defsIn(file, after)
  const created = isSource(file) ? newDefs.filter((d) => !oldDefs.includes(d)) : []
  const removed = oldDefs.filter((d) => !newDefs.includes(d))
  const reused = isSource(file) ? callsIn(addedLines(before, after), known, newDefs) : []
  return {
    ...n,
    reused: union(n.reused, reused),
    created: union(n.created, created),
    removed: union(n.removed, removed),
    tests: isCode(file) && n.tests.state !== 'none' ? { ...n.tests, state: 'stale' } : n.tests,
  }
}

export const testRan = (n: Numbers, failed: boolean | undefined, output: string): Numbers =>
  ({ ...n, tests: { state: failed ? 'fail' : 'pass', ...testCounts(output) } })

export const tokensUsed = (n: Numbers, used: Usage | undefined): Numbers =>
  (used ? { ...n, tokens: addTokens(n.tokens, used) } : n)

type Callers = { removed: string[]; openCallers: string[] }

export function turnEnded(n: Numbers, t: { cost?: number; used?: Usage; durationMs: number; callers: Callers }): Numbers {
  const cost = t.cost ?? n.cost
  // a cost below the baseline means the engine started its ledger over
  const turn = cost >= n.cost ? cost - n.cost : cost
  return {
    ...tokensUsed(n, t.used),
    ...t.callers,
    cost,
    spent: t.cost ?? n.spent + turn,
    turns: n.turns + 1,
    turnCosts: [...n.turnCosts, turn].slice(-20),
    busyMs: n.busyMs + t.durationMs,
  }
}

function gitGrep($: EngineInterface, ...args: string[]) {
  return $.process.run(['git', 'grep', '--untracked', ...args]).catch(() => undefined)
}

// the definitions that exist now: what new code can reuse
export async function scanDefs($: EngineInterface): Promise<Defs> {
  const grep = await gitGrep($, '-nE', GREP_DEFS)
  return grep?.exitCode === 0 ? parseDefs(grep.stdout) : new Map()
}

// a removed or renamed definition that isn't defined again but still called somewhere
// shortcut: name match with git grep, so a same-named call in another module counts too
export async function openCallers($: EngineInterface, removed: string[]): Promise<Callers> {
  const stillRemoved: string[] = []
  const callers: string[] = []
  for (const name of removed) {
    const rows = hits((await gitGrep($, '-nw', '-e', name))?.stdout ?? '')
    if (rows.some((r) => defsIn(r.file, r.text.trimStart()).includes(name))) continue
    const call = new RegExp(`(?<![\\w$])${name.replace(/\$/g, '\\$')}\\s*\\(`)
    const refs = rows.filter((r) => call.test(r.text)).map((r) => `${r.file}:${r.line}`)
    if (refs.length === 0) continue
    stillRemoved.push(name)
    callers.push(...refs)
  }
  return { removed: stillRemoved, openCallers: callers }
}
