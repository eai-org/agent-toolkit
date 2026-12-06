import type { EngineInterface } from 'claude-code'
import { expect, test } from 'claude-code/testing'
import { EMPTY, cleared, edited, inProject, isTestCommand, openCallers, scanDefs, started, testRan, tokensUsed, turnEnded, type Defs } from '../src/numbers'

const NONE = { removed: [], openCallers: [] }
const use = (input: number, output: number, read: number) => ({ input_tokens: input, output_tokens: output, cache_read_input_tokens: read, cache_creation_input_tokens: 0 })

test('a turn adds its tokens, its time and its own cost', () => {
  const one = turnEnded(started(EMPTY, { project: 'shop', session: 's1', cost: 2 }), { cost: 2.5, used: use(10, 90, 1000), durationMs: 1000, callers: NONE })
  expect(one).toMatchObject({ cost: 2.5, spent: 2.5, turns: 1, turnCosts: [0.5], busyMs: 1000, tokens: { input: 10, output: 90, cacheRead: 1000, cacheWrite: 0 } })
  expect(tokensUsed(one, use(0, 10, 140)).tokens.output).toBe(100)
})

test('a cost below the baseline counts whole, and no cost keeps the baseline', () => {
  const n = { ...EMPTY, cost: 5, spent: 5 }
  expect(turnEnded(n, { cost: 1, durationMs: 0, callers: NONE }).turnCosts).toEqual([1])
  expect(turnEnded(n, { durationMs: 0, callers: NONE })).toMatchObject({ cost: 5, spent: 5, turnCosts: [0] })
})

test('a resumed conversation brings its turns, /clear keeps only the cost baseline', () => {
  const n = started(EMPTY, { project: 'shop', session: 's1', cost: 3, turns: 4 })
  expect(n).toMatchObject({ turns: 4, talking: true, cost: 3 })
  expect(cleared({ ...n, spent: 3, reused: ['a'] })).toMatchObject({ turns: 0, talking: false, spent: 0, reused: [], cost: 3, project: 'shop' })
})

test('an edit counts new definitions and calls of existing helpers, never test files or generic names', () => {
  const known: Defs = new Map([['to_cents', 'utils/money.py:4'], ['load', 'utils/io.py:1']])
  const n = edited(EMPTY, 'cart.py', 'x = 1', 'x = 1\ny = to_cents(p)\nz = load(f)\nw = parse_price(s)\ndef parse_price(s):\n    pass', known)
  expect(n).toMatchObject({ reused: ['to_cents'], created: ['parse_price'], removed: [] })
  expect(edited(EMPTY, 'tests/test_cart.py', '', 'def helper():\n    to_cents(1)', known)).toMatchObject({ reused: [], created: [] })
  expect(edited(EMPTY, 'README.md', '', 'def nope():', known).created).toEqual([])
  expect(edited(EMPTY, 'a.ts', 'export function formatMoney() {}\nfunction local() {}', 'function local() {}', known).removed).toEqual(['formatMoney'])
})

test('a test run sets the counts and a later code edit makes them stale', () => {
  const ran = testRan(EMPTY, false, '===== 14 passed, 1 failed in 0.31s =====')
  expect(ran.tests).toEqual({ state: 'pass', passed: 14, failed: 1 })
  expect(testRan(EMPTY, true, 'ℹ pass 141\nℹ fail 1').tests).toEqual({ state: 'fail', passed: 141, failed: 1 })
  expect(edited(ran, 'cart.py', '', 'x = 1', new Map()).tests.state).toBe('stale')
  expect(edited(ran, 'README.md', '', 'x', new Map()).tests.state).toBe('pass')
  expect(edited(EMPTY, 'cart.py', '', 'x = 1', new Map()).tests.state).toBe('none')
})

test('recognises test runs', () => {
  expect(isTestCommand('npm test')).toBe(true)
  expect(isTestCommand('cd api && python -m pytest -q')).toBe(true)
  expect(isTestCommand('npm install')).toBe(false)
})

test('only files under the project root count, with either slash', () => {
  expect(inProject('/repo/shop/cart.py', '/repo/shop')).toBe(true)
  expect(inProject('/repo/shop/cart.py', '/repo/shop/')).toBe(true)
  expect(inProject('/tmp/scratch/drive.py', '/repo/shop')).toBe(false)
  expect(inProject('/repo/shop-old/cart.py', '/repo/shop')).toBe(false)
  expect(inProject('C:\\Users\\a\\shop\\cart.py', 'C:/Users/a/shop')).toBe(true)
})

test('the scan keeps source definitions, and a removed one with a caller left stays open', async () => {
  // git grep output by the last argument: the definitions pattern, else the name looked for
  const grep: Record<string, string> = {
    gone: 'cart.py:9:    total = gone(x)',
    moved: 'utils/io.py:2:def moved(p):\ncart.py:3:moved(f)',
  }
  const defs = 'utils/money.py:4:def to_cents(v):\ntests/test_x.py:1:def helper():'
  const run = async (argv: string[]) => ({ exitCode: 0, stdout: argv.includes('-nE') ? defs : (grep[argv[argv.length - 1]!] ?? ''), stderr: '' })
  const $ = { process: { run } } as unknown as EngineInterface
  expect([...(await scanDefs($)).entries()]).toEqual([['to_cents', 'utils/money.py:4']])
  expect(await openCallers($, ['gone', 'moved', 'unused'])).toEqual({ removed: ['gone'], openCallers: ['cart.py:9'] })
})
