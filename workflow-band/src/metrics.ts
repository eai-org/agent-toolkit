import type { Numbers, Tests, Tokens } from '../types'

export const duration = (minutes: number) =>
  minutes < 60 ? `${minutes}m` : `${Math.floor(minutes / 60)}h ${minutes % 60}m`

export const elapsed = (ms: number) => {
  const s = Math.round(ms / 1000)
  if (s < 60) return `${s}s`
  if (s < 3600) return `${Math.floor(s / 60)}m ${s % 60}s`
  return duration(Math.round(s / 60))
}

export const fmtTokens = (n: number) =>
  n < 1000 ? `${n}` : n < 1e6 ? `${+(n / 1e3).toFixed(1)}k` : `${+(n / 1e6).toFixed(1)}M`

export const totalTokens = (t: Tokens) => t.input + t.output + t.cacheRead + t.cacheWrite

const stamp = (ms: number) => {
  const d = new Date(ms)
  const two = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())} ${two(d.getHours())}:${two(d.getMinutes())}`
}

const testsLabel = (t: Tests) =>
  ({ pass: `${t.passed ?? ''} passed`.trim(), fail: `${t.failed ?? ''} failed`.trim(), stale: 'stale', none: 'not run' })[t.state]

const per = (total: number, n: number) => (n > 0 ? total / n : 0)

// Below 3 functions one new helper would read as 0% reuse, so no share is shown.
export const percent = (reused: number, created: number) =>
  reused + created < 3 ? undefined : Math.round((reused / (reused + created)) * 100)

export function markdown(n: Numbers, title: string, startedAt: number): string {
  const t = n.tokens
  const reuse = percent(n.reused.length, n.created.length)
  const last = n.turnCosts[n.turnCosts.length - 1]
  const rows = [
    ['Project', n.project],
    ['Started', stamp(startedAt)],
    ['Cost', `$${n.spent.toFixed(2)}${last === undefined ? '' : ` · last turn $${last.toFixed(2)}`} · ⌀ $${per(n.spent, n.turns).toFixed(2)} / turn`],
    ['Turns', `${n.turns}`],
    ['Agent time', `${elapsed(n.busyMs)} · ⌀ ${elapsed(per(n.busyMs, n.turns))} / turn`],
    ['Tokens', `${fmtTokens(totalTokens(t))} (input ${fmtTokens(t.input)}, output ${fmtTokens(t.output)}, cache read ${fmtTokens(t.cacheRead)}, cache write ${fmtTokens(t.cacheWrite)})`],
    ['Reuse', `${reuse === undefined ? '–' : `${reuse}%`} (${n.reused.length} used, ${n.created.length} new)`],
    ['Callers open', `${n.openCallers.length}`],
    ['Tests', testsLabel(n.tests)],
    ['Session', `\`${n.session}\``],
  ]
  const cell = (v: string) => v.replace(/\|/g, '\\|')
  return [`## ${cell(title || 'Untitled session')}`, '', '| | |', '|---|---|', ...rows.map(([k, v]) => `| ${k} | ${cell(v ?? '')} |`)].join('\n')
}
