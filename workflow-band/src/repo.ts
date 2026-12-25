import type { EngineInterface } from 'claude-code'
import type { Repo } from '../types'
import type { FileInfo, Reader } from './workflow'

const parent = (p: string) => p.replace(/\/+$/, '').replace(/\/[^/]*$/, '') || '/'

export async function repoOf($: EngineInterface): Promise<Repo> {
  const cwd = await $.session.cwd()
  try {
    // $.session.repo() names the main checkout, also from a linked worktree
    const git = await $.process.run(['git', 'rev-parse', '--show-toplevel', '--path-format=absolute', '--git-common-dir'], { cwd })
    const [checkout, common] = git.stdout.trim().split(/\r?\n/)
    if (git.exitCode !== 0 || !checkout || !common) return { root: cwd, checkout: cwd }
    // the parent of a `name.git` or submodule git dir also holds other repos
    return { root: /\/\.(git|bare)$/.test(common) ? parent(common) : common, checkout }
  } catch {
    return { root: cwd, checkout: cwd }
  }
}

type Entries = Awaited<ReturnType<EngineInterface['fs']['list']>>

const mdFiles = (dir: string, entries: Entries): FileInfo[] =>
  entries.filter((e) => e.kind === 'file' && e.name.endsWith('.md')).map((e) => ({ path: `${dir}/${e.name}`, mtimeMs: e.mtimeMs }))

// the folder and one level of subfolders
async function mdIn($: EngineInterface, dir: string): Promise<FileInfo[]> {
  const entries = await $.fs.list(dir).catch(() => undefined)
  if (!entries) return []
  const subdirs = entries.filter((e) => e.kind === 'dir').map((e) => `${dir}/${e.name}`)
  const nested = await Promise.all(subdirs.map((sub) => $.fs.list(sub).then((inside) => mdFiles(sub, inside), () => [])))
  return [...mdFiles(dir, entries), ...nested.flat()]
}

export async function listFiles($: EngineInterface, repo: Repo, roots: readonly string[]): Promise<FileInfo[]> {
  const out = await Promise.all(roots.map(async (r) => {
    const mdUnder = async (base: string) => (await mdIn($, `${base}/${r}`)).map((file) => ({ file, name: file.path.slice(base.length) }))
    const here = await mdUnder(repo.checkout)
    if (repo.root === repo.checkout) return here.map((f) => f.file)
    // gitignored or uncommitted planning files are only in the main checkout, the worktree's own copy of a file wins
    const own = new Set(here.map((f) => f.name))
    const main = (await mdUnder(repo.root)).filter((f) => !own.has(f.name))
    return [...here, ...main].map((f) => f.file)
  }))
  return out.flat()
}

export function reader($: EngineInterface): Reader {
  return { read: async (path) => String(await $.fs.read(path)) }
}
