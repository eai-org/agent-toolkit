import { expect, test } from 'claude-code/testing'
import { duration, elapsed, fmtTokens, markdown, percent } from '../src/metrics'
import type { Numbers } from '../types'

const BASE: Numbers = {
  cost: 31.9, spent: 3.1, turns: 6, talking: true, turnCosts: [0.42], tokens: { input: 5000, output: 85_000, cacheRead: 1_100_000, cacheWrite: 10_000 },
  busyMs: 1_560_000, project: 'shop', session: '4c69e3db-57a0', reused: ['to_cents'], created: [],
  removed: [], openCallers: [], tests: { state: 'pass', passed: 14 },
}

test('prints tokens short', () => {
  expect([fmtTokens(950), fmtTokens(1234), fmtTokens(1_240_000), fmtTokens(2000)]).toEqual(['950', '1.2k', '1.2M', '2k'])
})

test('agent time reads in seconds, minutes, hours', () => {
  expect([elapsed(45_000), elapsed(130_000), elapsed(4_320_000)]).toEqual(['45s', '2m 10s', '1h 12m'])
})

test('the Markdown export holds every value and the task name', () => {
  const md = markdown(BASE, '123-x', Date.UTC(2026, 9, 15, 12, 0))
  expect(md.split('\n')[0]).toBe('## 123-x')
  expect(md).toContain('| Cost | $3.10 · last turn $0.42 · ⌀ $0.52 / turn |')
  expect(md).toContain('| Agent time | 26m 0s · ⌀ 4m 20s / turn |')
  expect(md).toContain('| Tokens | 1.2M (input 5k, output 85k, cache read 1.1M, cache write 10k) |')
  expect(md).toContain('| Tests | 14 passed |')
  expect(md).not.toContain('level')
  expect(md).not.toContain('Model')
  expect(markdown(BASE, '', 0).split('\n')[0]).toBe('## Untitled session')
})

test('shows the reuse share only once there is something to share, and a readable time', () => {
  expect(percent(5, 1)).toBe(83)
  expect(percent(0, 1)).toBeUndefined()
  expect(percent(0, 0)).toBeUndefined()
  expect(duration(45)).toBe('45m')
  expect(duration(210)).toBe('3h 30m')
})
