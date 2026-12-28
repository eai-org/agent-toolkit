import type { EngineInterface, Register } from 'claude-code'
import { cleared, edited, isTestCommand, openCallers, pathIn, scanDefs, started, testRan, tokensUsed, turnEnded, unified, type Defs } from './src/numbers'
import { logFailure } from './src/actions'
import { endRuns, addRun, argsOf, readRuns, runsKey, skillName } from './src/runs'
import { readFolders, rootsFor } from './src/config'
import { listFiles, reader, repoOf } from './src/repo'
import type { Repo } from './types'
import type { Run } from './src/workflow'
import { WORKFLOWS } from './workflows'
import { PANE, readNumbers, readShown, readUi, refresh, setNumbers, setUi, syncPane } from './src/state'
import { drawBand } from './ui/band'
import { drawPane } from './ui/pane'

const base = (path: string) => path.replace(/\/+$/, '').split('/').pop() ?? path
const passOn = <E, R>(_$: unknown, e: E, next: (e: E) => R): R => next(e)

// a worktree goes by its repo's name
const projectName = async ($: EngineInterface) =>
  base((await $.session.repo().catch(() => null))?.root ?? (await $.session.cwd()))

const drawState = async ($: EngineInterface) => ({
  numbers: await readNumbers($),
  shown: await readShown($),
  ui: await readUi($),
})

async function start($: EngineInterface, resumed: boolean): Promise<Defs> {
  const known = await scanDefs($, (await repoOf($)).checkout)
  const project = await projectName($)
  const session = await $.session.id()
  const usage = await $.session.usage().catch(() => undefined)
  // a cleared conversation's turns() reads 1
  const turns = resumed ? await $.session.turns().catch(() => undefined) : undefined
  await setNumbers($, (n) => started(n, { project, session, cost: usage?.cost?.usd, turns }))
  return known
}

async function recordRun($: EngineInterface, skill: string, args: string): Promise<void> {
  const wf = WORKFLOWS.find((w) => w.skills.includes(skill))
  if (!wf) return
  const repo = await repoOf($)
  const io = reader($)
  const folders = await readFolders($, repo)
  const tasks = await wf.tasks(await listFiles($, repo, rootsFor(wf, folders)), io)

  const shown = await readShown($)
  const onShow = shown?.workflow === wf.id ? shown.task.key : undefined
  // arguments that match no task yet give a run without one: refresh ties it to its task once the files exist
  const key = wf.takesTask(skill) ? wf.taskOf(skill, args, tasks) ?? (args ? '' : onShow) : onShow
  const task = tasks.find((t) => t.key === key)
  if (!task && key !== '') return

  const plain: Run = { skill, args, task: task?.key ?? '', at: await $.clock.now(), session: await $.session.id(), checkout: repo.checkout }
  const runs = await readRuns($, repo.root)
  const run = task ? await wf.annotate(plain, task, runs, io) : plain
  await $.store.set(runsKey(repo.root), addRun(runs, run))
  await setUi($, (u) => ({ ...u, pinned: undefined }))
  await refresh($)
}

async function endSessionRuns($: EngineInterface): Promise<void> {
  const repo = await repoOf($)
  const runs = await readRuns($, repo.root)
  if (runs.length === 0) return
  await $.store.set(runsKey(repo.root), endRuns(runs, await $.session.id(), await $.clock.now()))
}

// a run without a task follows the planning files its own session writes
async function noteWrite($: EngineInterface, repo: Repo, file: string): Promise<void> {
  const session = await $.session.id()
  const runs = await readRuns($, repo.root)
  const last = runs.filter((r) => r.session === session).at(-1)
  // only .md files are listed, so another path would match no task
  if (!file.endsWith('.md') || last?.task !== '' || last.wrote === file) return
  await $.store.set(runsKey(repo.root), runs.map((r) => (r === last ? { ...r, wrote: file } : r)))
}

async function isPlanningFile($: EngineInterface, repo: Repo, file: string): Promise<boolean> {
  const folders = await readFolders($, repo)
  return WORKFLOWS.some((w) => rootsFor(w, folders).some((root) => file.includes(`/${root}/`)))
}

export const register: Register = (on) => {
  let known: Defs = new Map()

  on('session.start', async ($, e, next) => {
    known = await start($, true)
    await $.command.register({ name: 'workflow-band', description: 'Hide or show the workflow band: /workflow-band off|on' }).catch(() => undefined)
    const hidden = (await $.store.get('hidden').catch(() => false)) === true
    await setUi($, (u) => ({ ...u, hidden }))
    await syncPane($)
    await refresh($)
    return next(e)
  }).catch(passOn)

  // /clear, /resume and /branch go on under another session id, with no session.start and the old $.state.
  // Only these commands: a hook on every command labels other plugins' command output with this plugin.
  on('command.run', { command: ['clear', 'resume', 'branch'] }, async ($, e, next) => {
    const session = await $.session.id()
    const result = await next(e)
    if ((await $.session.id()) !== session) {
      // a branch goes on with the same conversation, and session.end already cleared for /clear
      if (e.command === 'resume') await setNumbers($, cleared)
      known = await start($, e.command !== 'clear').catch(() => known)
      await syncPane($)
      await refresh($)
    }
    return result
  }).catch(passOn)

  on('command.run', { command: 'workflow-band' }, async ($, e) => {
    const word = e.args?.trim()
    if (word && word !== 'on' && word !== 'off') return { text: 'Usage: /workflow-band off|on' }
    const hidden = word ? word === 'off' : !(await readUi($)).hidden
    await $.store.set('hidden', hidden)
    await setUi($, (u) => ({ ...u, hidden, paneOpen: hidden ? false : u.paneOpen }))
    if (hidden) await $.ui.close({ id: PANE }).catch(() => undefined)
    return { text: hidden ? 'Workflow band hidden. /workflow-band on brings it back.' : 'Workflow band shown.' }
  }).catch(passOn)

  // a turn still running counts as a conversation too: turns only rise at turn.complete
  on('prompt.submit', async ($, e, next) => {
    await setNumbers($, (n) => ({ ...n, talking: true }))
    return next(e)
  }).catch(passOn)

  on('skill.prompt', async ($, e, next) => {
    const result = await next(e)
    try {
      await setNumbers($, (n) => ({ ...n, talking: true }))
      await recordRun($, skillName(e.skill), argsOf(e.text))
    } catch (err) {
      logFailure($, 'recording a run', err)
    }
    return result
  }).catch(passOn)

  on('session.end', async ($, e, next) => {
    await endSessionRuns($).catch((err) => logFailure($, 'ending runs', err))
    if (e.reason === 'clear') await setNumbers($, cleared)
    return next(e)
  }).catch(passOn)

  on('tool.call', async ($, e, next) => {
    if (e.tool === 'Bash') {
      const ran = await next(e)
      // a run in the background has no result yet
      const isDone = ran.deny === undefined && (ran.isError || !ran.result.backgroundTaskId)
      if (isDone && isTestCommand(e.command)) await setNumbers($, (n) => testRan(n, e.command, ran.isError, ran.text ?? ''))
      return ran
    }

    if (e.tool !== 'Edit' && e.tool !== 'Write') return next(e)

    const file = unified(e.file_path)
    const repo = await repoOf($)
    const planning = await isPlanningFile($, repo, file)
    // a scratch script outside the project is never reused or called by it
    const path = pathIn(repo.checkout, file)
    const before = e.tool === 'Edit' ? e.old_string : path ? await $.fs.read(e.file_path).catch(() => '') : ''
    const after = e.tool === 'Edit' ? e.new_string : e.content

    const ran = await next(e)
    if (ran.deny !== undefined || ran.isError) return ran
    if (planning) {
      await noteWrite($, repo, file).catch((err) => logFailure($, 'noting a planning file', err))
      await refresh($)
    }
    if (path) await setNumbers($, (n) => edited(n, path, before, after, known))
    return ran
  }).catch(passOn)

  on('turn.complete', async ($, e, next) => {
    const used = e.usage
    if (e.agentId !== undefined) {
      // a subagent's cost is already in the session cost the main turn reads, its tokens aren't
      if (used) await setNumbers($, (n) => tokensUsed(n, used))
      return next(e)
    }

    const usage = await $.session.usage()
    const callers = await openCallers($, (await repoOf($)).checkout, (await readNumbers($)).removed)

    await setNumbers($, (n) => turnEnded(n, { cost: usage.cost?.usd, used, durationMs: e.durationMs, callers }))
    await refresh($)
    return next(e)
  }).catch(passOn)

  on('ui.close', { id: PANE }, async ($, e, next) => {
    await setUi($, (u) => ({ ...u, paneOpen: false }))
    return next(e)
  }).catch(passOn)

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => drawPane($, e, await drawState($))).catch(passOn)

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.props.hasSurvey || (await readUi($)).hidden) return next(e)
    // other mods share this slot and theirs goes below ours. next(e) rejects only when nothing answers beneath
    const below = await next(e).catch(() => undefined)
    return drawBand($, e, below, await drawState($))
  }).catch(passOn)
}
