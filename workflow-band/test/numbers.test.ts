import type { EngineInterface } from 'claude-code'
import { expect, test } from 'claude-code/testing'
import { EMPTY, cleared, edited, isTestCommand, openCallers, pathIn, scanDefs, started, testRan, tokensUsed, turnEnded, type Defs } from '../src/numbers'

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
  const ran = testRan(EMPTY, 'pytest', false, '===== 14 passed, 1 failed in 0.31s =====')
  expect(ran.tests).toEqual({ state: 'pass', passed: 14, failed: 1 })
  expect(testRan(EMPTY, 'npm test', true, 'ℹ pass 141\nℹ fail 1').tests).toEqual({ state: 'fail', passed: 141, failed: 1 })
  expect(edited(ran, 'cart.py', '', 'x = 1', new Map()).tests.state).toBe('stale')
  expect(edited(ran, 'README.md', '', 'x', new Map()).tests.state).toBe('pass')
  expect(edited(EMPTY, 'cart.py', '', 'x = 1', new Map()).tests.state).toBe('none')
})

test('counted failures are a failed run when the exit code is not the test run\'s own', () => {
  const state = (command: string, output: string) => testRan(EMPTY, command, false, output).tests.state
  for (const command of ['pytest 2>&1 | tail -5', 'pytest; echo done', 'pytest || true']) {
    expect(state(command, '14 passed, 1 failed in 0.31s')).toBe('fail')
    expect(state(command, '15 passed in 0.31s')).toBe('pass')
  }
})

test('a number of failures outside the summary fails no run', () => {
  const tests = (output: string) => testRan(EMPTY, 'cd web\nnpm test 2>&1 | tail -30', false, output).tests
  for (const output of [
    '  ✓ shows 1 failed upload (3 ms)\nTest Suites: 2 passed, 2 total\nTests:       12 passed, 12 total',
    'Imported 10 rows, 2 failed\n Test Files  3 passed (3)\n      Tests  12 passed (12)',
    '✔ gives up after 3 failed attempts (1ms)\nℹ pass 12\nℹ fail 0',
    'WARNING 2 failed logins\n===== 12 passed, 1 warning in 0.31s =====',
    '3 uploaded, 2 failed\nTests:       12 passed, 12 total',
    '2 failed, retrying\nTests:       12 passed, 12 total',
  ]) expect(tests(output)).toMatchObject({ state: 'pass', passed: 12 })
  expect(tests(' Test Files  1 failed | 2 passed (3)\n      Tests  12 passed (12)')).toMatchObject({ state: 'fail', failed: 1 })
  expect(tests('===== 1 failed, 12 passed in 63.21s (0:01:03) =====')).toMatchObject({ state: 'fail', failed: 1 })
})

test('after a pipe a run fails on a summary line that counts failures, whichever runner prints it', () => {
  const tests = (output: string) => testRan(EMPTY, 'npm test 2>&1 | tail -30', false, output).tests
  const jest = 'Tests:       12 passed, 12 total'
  for (const output of [
    '  ✓ shows 1 failed upload\n\n  12 passing (31ms)',
    '  ✓  1 a.spec.ts › shows 1 failed upload (1.2s)\n  12 passed (5.3s)',
    ' ✓ a.test.ts > Upload Tests > shows 1 failed upload 3ms\n      Tests  12 passed (12)',
    'sync: 2 failed in 3.1s\nok  \tx/sync\t0.2s',
  ]) expect(tests(output).state).toBe('pass')
  for (const output of [
    '  12 passing (31ms)\n  2 failing', '  2 failed\n    a.spec.ts\n  12 passed (3.2s)', 'FAILED | 12 passed | 2 failed (15ms)', '14 tests completed, 2 failed',
    'FAILED | 12 passed (3 steps) | 2 failed (1 step) (15ms)', '3 tests run: 1 passed (1 slow), 2 failed, 0 skipped', '3 scenarios (2 failed, 1 passed)',
    `${jest}\n  2 failed\n    a.spec.ts\n  4 passed (8.2s)`, 'ℹ pass 12\nℹ fail 0\nℹ pass 1\nℹ fail 2',
    '\x1b[2m      Tests \x1b[22m \x1b[1m\x1b[31m2 failed\x1b[39m\x1b[22m\x1b[2m | \x1b[22m\x1b[32m10 passed\x1b[39m (12)',
  ]) expect(tests(output)).toMatchObject({ state: 'fail', failed: 2 })
})

test('counts tests, not test files, and adds up the targets of a cargo run', () => {
  const counts = (output: string) => {
    const { passed, failed } = testRan(EMPTY, 'npm test', false, output).tests
    return [passed, failed]
  }
  expect(counts('Test Suites: 1 failed, 3 passed, 4 total\nTests:       2 failed, 13 passed, 15 total')).toEqual([13, 2])
  expect(counts('Test Suites: 1 failed, 3 passed, 4 total\nTests:       13 passed, 13 total')).toEqual([13, 1])
  expect(counts(' Test Files  3 passed (3)\n      Tests  12 passed (12)')).toEqual([12, undefined])
  expect(counts('test result: ok. 12 passed; 0 failed; 0 ignored\n\ntest result: ok. 3 passed; 0 failed; 1 ignored')).toEqual([15, 0])
  expect(counts('  14 passing (31ms)\n  2 failing')).toEqual([14, 2])
})

test('recognises test runs', () => {
  expect(isTestCommand('npm test')).toBe(true)
  expect(isTestCommand('cd api && python -m pytest -q')).toBe(true)
  expect(isTestCommand('npm install')).toBe(false)
})

test('a test runner in any part of the command counts, naming one without running it does not', () => {
  const runs = [
    'npm ci && npm test', 'CI=1 npm test 2>&1 | tail -30', 'uv run pytest', 'docker compose exec app pytest', 'npx jest --config jest.config.js',
    'echo start\nnpm test', "cat > a.test.js <<'EOF'\nx\nEOF\nnpm test", 'bash <<EOF\nnpm test\nEOF',
    'npm --prefix web test', 'pnpm --filter web test', 'yarn workspace web test', 'pnpm --filter web exec vitest', '.venv/bin/python -m pytest', 'uv tool run pytest',
    'npm install && npm test', 'CI=1 npx vitest run', '(cd web && npx jest)', 'if npm test; then echo ok; fi', 'for p in a b; do npm test -w $p; done', 'ls *.test.js | xargs npx jest', 'X=$(cat .env) npm test', 'out="$(npm test -- --ci 2>&1)"',
  ]
  const others = [
    'npm install -D vitest', 'pip install pytest', 'python -m pip install pytest', 'uv add --dev pytest', 'cat jest.config.js', 'npx eslint jest.config.js', 'grep -rn pytest .',
    'git commit -m "fix: npm test"', 'git commit -m "fix\n\nnpm test; pytest"', "cat > run.md <<'EOF'\nnpm test\nEOF",
    'npm ls vitest', 'pnpm ls vitest', 'npm outdated jest', 'npm un jest', 'npm r jest', 'pnpm up vitest', 'npm pkg get devDependencies.jest',
    'pnpm --filter web add -D vitest', 'npm --prefix web install -D jest', 'yarn workspace web add -D jest', 'npm -w web i -D jest', 'pnpm -w add -D vitest', 'pnpm --filter test add jest',
    '.venv/bin/pip install pytest', '.venv/bin/python -m pip install pytest', 'python3.11 -m pip install pytest', 'uv tool install pytest', 'composer require --dev phpunit/phpunit',
    "find . -name '*.py' | xargs grep -l pytest", 'git ls-files | xargs -n 1 grep -l pytest', "cat package.json | jq '.devDependencies.jest'",
    'if grep -q vitest package.json; then echo y; fi', 'if [ -d node_modules/jest ]; then echo y; fi', 'for f in a b; do grep -n pytest $f; done', '(grep -rn jest .)',
  ]
  expect(runs.filter((c) => !isTestCommand(c))).toEqual([])
  expect(others.filter(isTestCommand)).toEqual([])
})

test('a shell comment neither counts as a run nor hides the commands around it', () => {
  const runs = [
    "git status  # check what's changed\nnpm test -- -t 'cart'", "npm test # it's fine", "npm test -- -t '#42'", 'echo "#1" && npm test', 'echo a#b && npm test', 'echo $# && npm test', 'ls my\\ #1 && npm test',
    "bash <<EOF\n# don't stop\nnpm test\nEOF",
  ]
  const others = ['# see which jest version is used\ncat package.json', 'cd web # then npm test', 'ls;# npm test', "cat > run.md <<'EOF'\n# npm test\nEOF"]
  expect(runs.filter((c) => !isTestCommand(c))).toEqual([])
  expect(others.filter(isTestCommand)).toEqual([])
})

test('only files under the project root have a path in it, with either slash', () => {
  expect(pathIn('/repo/shop', '/repo/shop/cart.py')).toBe('cart.py')
  expect(pathIn('/repo/shop/', '/repo/shop/api/cart.py')).toBe('api/cart.py')
  expect(pathIn('/repo/shop', '/tmp/scratch/drive.py')).toBeUndefined()
  expect(pathIn('/repo/shop', '/repo/shop-old/cart.py')).toBeUndefined()
  expect(pathIn('C:/Users/a/shop', 'c:\\Users\\a\\shop\\api\\cart.py')).toBe('api/cart.py')
})

test('the scan keeps source definitions, and a removed one with a caller left stays open', async () => {
  // git grep output by the last argument: the definitions pattern, else the name looked for
  const grep: Record<string, string> = {
    gone: 'cart.py:9:    total = gone(x)',
    moved: 'utils/io.py:2:def moved(p):\ncart.py:3:moved(f)',
  }
  const defs = 'utils/money.py:4:def to_cents(v):\ntests/test_x.py:1:def helper():'
  const cwds = new Set<string | undefined>()
  const run = async (argv: string[], opts?: { cwd?: string }) => (cwds.add(opts?.cwd), { exitCode: 0, stdout: argv.includes('-nE') ? defs : (grep[argv[argv.length - 1]!] ?? ''), stderr: '' })
  const $ = { process: { run } } as unknown as EngineInterface
  expect([...(await scanDefs($, '/r')).entries()]).toEqual([['to_cents', 'utils/money.py:4']])
  expect(await openCallers($, '/r', ['gone', 'moved', 'unused'])).toEqual({ removed: ['gone'], openCallers: ['cart.py:9'] })
  expect([...cwds]).toEqual(['/r'])
})
