import type { EngineInterface } from 'claude-code'
import type { Run } from './workflow'

export const RUNS_CAP = 200

export const skillName = (name: string): string => name.slice(name.indexOf(':') + 1)

const ARGS = 'ARGUMENTS: '

export const argsOf = (text: string): string => {
  const i = text.lastIndexOf(`\n${ARGS}`)
  if (i >= 0) return text.slice(i + 1 + ARGS.length).trim()
  return text.startsWith(ARGS) ? text.slice(ARGS.length).trim() : ''
}

export const addRun = (runs: Run[], run: Run): Run[] => [...runs, run].slice(-RUNS_CAP)

export const endRuns = (runs: Run[], session: string, at: number): Run[] =>
  runs.map((r) => (r.session === session && r.endedAt === undefined ? { ...r, endedAt: at } : r))

export const runsKey = (repo: string): string => `runs:${repo}`

export async function readRuns($: EngineInterface, repo: string): Promise<Run[]> {
  const stored = await $.store.get(runsKey(repo))
  return Array.isArray(stored) ? (stored as Run[]) : []
}
