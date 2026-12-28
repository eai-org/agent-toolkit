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

// Windows paths may use either slash and either case for the drive.
export const unified = (path: string) => path.replace(/\\/g, '/').replace(/^[a-z]:/, (drive) => drive.toUpperCase())

// the file's path below root, undefined outside it
export function pathIn(root: string, file: string): string | undefined {
  const f = unified(file)
  const r = `${unified(root).replace(/\/+$/, '')}/`
  return f.startsWith(r) ? f.slice(r.length) : undefined
}

const TEST_CMD = /\b(npm (run )?test|pnpm (run )?test|yarn test|bun test|npx (jest|vitest)|jest|vitest|pytest|python3? -m pytest|go test|cargo test|mvn test|gradle test|rspec|phpunit|dotnet test|node --test|deno test|make test)\b/

// the single commands and comments: cut at &&, ||, ;, |, & and line ends, never inside quotes or a heredoc
const PARTS = /(?<=^|(?<!\\)[\s;&|()])#.*|(?:<<-?\s*(["']?)(\w+)\1[\s\S]*?\n\s*\2\b|"(?:\\[\s\S]|[^"\\])*"|'[^']*'|\\[\s\S]|(?<=>)&|&(?=>)|(?<!^|(?<!\\)[\s;&|()])#|[^"'\\&;|\n#])+/g
// what can stand before the command itself: `if`, `(`, `CI=1`, `xargs -0`
const LEAD = /^(?:[\s({!]|(?:if|then|elif|else|while|until|do|time|sudo)\s|\w+=\S*\s|xargs(?:\s+(?:-\S+|[\d%{}]+))*\s)+/
// options between the tool and its subcommand: `pnpm --filter web add`, npm's -w takes a value and pnpm's doesn't
const OPTIONS = /(?<=\b(?:npm|pnpm|yarn|bun|uv|poetry))(?:(?:(?<=\bnpm)\s+-w|\s+(?:workspace|-[CF]|--(?:filter|prefix|cwd|dir|directory|workspace)))\s+\S+|\s+-\S+)+/
// these name a test runner without running it
const NO_RUN = /^(?:#|(?:\S*\/)?(?:(?:git|gh|cat|head|tail|less|ls|[ef]?grep|rg|sed|awk|jq|yq|wc|diff|tree|stat|echo|printf|tee|cp|mv|rm|mkdir|touch|which|cd|\[\[?)\s|(?:npm|pnpm|yarn|bun|pip[\d.]*|pipx|pipenv|uv|poetry|conda|cargo|gem|bundle|composer|brew|apt|apt-get)\s+(?:(?:global|tool|pm)\s+)?(?:i|install|ci|add|require|r|rm|un|remove|uninstall|up|update|upgrade|outdated|view|info|show|ls|list|tree|why|explain|search|pkg|lock|sync|pip)\s|python[\d.]*\s+-m\s+pip\s))/
const CONFIG_FILE = /\b(?:jest|vitest|pytest)\.(?:config|setup|workspace|ini)\b/g

const isTestRun = (part: string) => {
  const command = part.replace(OPTIONS, '')
  return TEST_CMD.test(command) && !NO_RUN.test(command.replace(LEAD, ''))
}

export const isTestCommand = (command: string) => (command.replace(CONFIG_FILE, '').match(PARTS) ?? []).some(isTestRun)

// jest and vitest count the test files on the line before, cargo prints a line per target
const SUMMARY = /^.{0,200}\b(?:Tests:?\s+|test result: \w+\. )(?=\d).{0,200}\d (?:passed|failed)\b.*$|^.{0,200}\d (?:passed|failed)\b.{0,200} in [\d.]+s\b.*$/gm

// failures on a summary line: a label or a runner's counts can stand before them, words after a comma can't
const FAILURES = /^(?:.{0,200}\b(?:Tests|Test Suites|Test Files|Spec Files|test result|tests run):?[ \t]+|[ \t=]*)(?:(?:FAILED|ok)[.| ]+)?(?:\d+ (?:(?:passed|skipped|tests completed)(?: \([^)\n]*\))? *[,;|]|(?:scenarios?|steps?) \() *)*([1-9]\d*) fail(?:ed|ing)?(?= *(?:[,;] *(?:\d|$)|[|()=]|in \d|$))|^[ \t]*[ℹ#] fail ([1-9]\d*)/m

const sum = (text: string, re: RegExp) => {
  const found = [...text.matchAll(re)]
  return found.length ? found.reduce((n, m) => n + Number(m[1]), 0) : undefined
}

// Pass and fail counts from pytest, jest/vitest, cargo, node --test and TAP.
function testCounts(output: string): { passed?: number; failed?: number } {
  const summary = output.match(SUMMARY)?.join('\n')
  const num = (re: RegExp) => {
    const m = re.exec(output)
    return m ? Number(m[1]) : undefined
  }
  // "2 failed" outside the summary can be a log line or the name of a test
  if (summary) {
    return { passed: sum(summary, /(\d+) passed\b/g), failed: sum(summary, /(\d+) failed\b/g) ?? num(/^.*\bTest (?:Suites:|Files)\s.*?(\d+) failed\b/m) }
  }
  return {
    passed: num(/(?:ℹ |# )pass (\d+)/) ?? num(/(\d+) (?:passed|passing)\b/),
    failed: num(/(?:ℹ |# )fail (\d+)/) ?? num(/(\d+) (?:failed|failing)\b/),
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

export function testRan(n: Numbers, command: string, failed: boolean | undefined, output: string): Numbers {
  const text = output.replace(/\x1b\[[\d;]*m/g, '')
  const counts = testCounts(text)
  const failures = FAILURES.exec(text)
  // after a pipe, `;` or `||` the exit code is another command's
  const isFail = failed || (/[|;\n]/.test(command) && failures !== null)
  // the first of two runners in a command can count none where the second one fails
  if (isFail && !counts.failed && failures) counts.failed = Number(failures[1] ?? failures[2])
  return { ...n, tests: { state: isFail ? 'fail' : 'pass', ...counts } }
}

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

// git grep only searches from its cwd down
function gitGrep($: EngineInterface, root: string, ...args: string[]) {
  return $.process.run(['git', 'grep', '--untracked', ...args], { cwd: root }).catch(() => undefined)
}

// the definitions that exist now: what new code can reuse
export async function scanDefs($: EngineInterface, root: string): Promise<Defs> {
  const grep = await gitGrep($, root, '-nE', GREP_DEFS)
  return grep?.exitCode === 0 ? parseDefs(grep.stdout) : new Map()
}

// a removed or renamed definition that isn't defined again but still called somewhere
// shortcut: name match with git grep, so a same-named call in another module counts too
export async function openCallers($: EngineInterface, root: string, removed: string[]): Promise<Callers> {
  const stillRemoved: string[] = []
  const callers: string[] = []
  for (const name of removed) {
    const rows = hits((await gitGrep($, root, '-nw', '-e', name))?.stdout ?? '')
    if (rows.some((r) => defsIn(r.file, r.text.trimStart()).includes(name))) continue
    const call = new RegExp(`(?<![\\w$])${name.replace(/\$/g, '\\$')}\\s*\\(`)
    const refs = rows.filter((r) => call.test(r.text)).map((r) => `${r.file}:${r.line}`)
    if (refs.length === 0) continue
    stillRemoved.push(name)
    callers.push(...refs)
  }
  return { removed: stillRemoved, openCallers: callers }
}
