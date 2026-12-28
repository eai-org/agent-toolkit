import { expect, test } from 'claude-code/testing'
import type { Run } from '../src/workflow'
import { PLN, ROOT, band } from './world'

const OTHER = '/r/.agents/plans/99-old/99-old.TICKET.md'
const stored = (saved: Record<string, unknown>) => (saved['runs:/r'] ?? []) as Run[]

test('a typed run is remembered and moves the band', async ($, on) => {
  const { ui, saved } = await band($, on, { runs: [] })
  await $.skill.prompt({ skill: 'agent-toolkit:refine-ticket', text: `x\n\nARGUMENTS: ${OTHER}` } as never)
  const runs = stored(saved)
  expect(runs).toHaveLength(1)
  expect(runs[0]).toMatchObject({ skill: 'refine-ticket', task: '99-old', session: 's1', checkout: '/r' })
  expect(await ui.find({ type: 'Text', text: '▣ requirements' })).toBeDefined()
  await ui.unmount()
})

test('a run without a path goes to the shown task', async ($, on) => {
  const { ui, saved } = await band($, on)
  await $.skill.prompt({ skill: 'self-review', text: 'x' } as never)
  const last = (stored(saved)).at(-1)
  expect(last).toMatchObject({ skill: 'self-review', task: '123-x', group: 1 })
  await ui.unmount()
})

test('other skills are ignored and a path matching no task stays off the shown task', async ($, on) => {
  const { ui, saved } = await band($, on, { runs: [] })
  expect((await ui.find({ key: 'run' }))?.text).toBe('▶ Run task 2.2')
  const a = await $.skill.prompt({ skill: 'grill-me', text: 'x' } as never)
  const b = await $.skill.prompt({ skill: 'refine-ticket', text: 'x\n\nARGUMENTS: /elsewhere/x.md' } as never)
  expect(a.text).toBe('x')
  expect(b.text).toBe('x\n\nARGUMENTS: /elsewhere/x.md')
  expect(stored(saved).map((r) => [r.skill, r.task])).toEqual([['refine-ticket', '']])
  expect((await ui.find({ key: 'run' }))?.text).toBe('▶ Run task 2.2')
  await ui.unmount()
})

test('a ticket fetched before its folder exists shows once the folder appears', async ($, on) => {
  const { ui, saved, tree } = await band($, on)
  await $.skill.prompt({ skill: 'fetch-ticket', text: 'x\n\nARGUMENTS: 555' } as never)
  expect(stored(saved).at(-1)).toMatchObject({ skill: 'fetch-ticket', task: '', session: 's1', checkout: '/r' })
  expect(await ui.find({ type: 'Text', text: '▣ requirements' })).toBeUndefined()
  tree[ROOT] = [...tree[ROOT]!, { name: '555-y', kind: 'dir' }]
  tree[`${ROOT}/555-y`] = [{ name: '555-y.TICKET.md', kind: 'file', mtimeMs: 20 }]
  await $.turn.complete({ answer: '', durationMs: 1 } as never)
  expect(await ui.find({ type: 'Text', text: '▣ requirements' })).toBeDefined()
  await ui.unmount()
})

test('a refined idea shows the task created after it', async ($, on) => {
  const { ui, saved, tree } = await band($, on)
  await $.skill.prompt({ skill: 'refine-ticket', text: 'x\n\nARGUMENTS: add dark mode' } as never)
  expect(stored(saved).at(-1)).toMatchObject({ skill: 'refine-ticket', task: '' })
  tree[ROOT] = [...tree[ROOT]!, { name: 'dark-mode', kind: 'dir' }]
  tree[`${ROOT}/dark-mode`] = [{ name: 'dark-mode.REQUIREMENTS.md', kind: 'file', mtimeMs: 20 }]
  await $.turn.complete({ answer: '', durationMs: 1 } as never)
  expect((await ui.find({ key: 'run' }))?.text).toBe('▶ Run plan')
  await ui.unmount()
})

test('a refined idea stays on the task this session wrote when another one changes', async ($, on) => {
  const { ui, tree } = await band($, on)
  await $.skill.prompt({ skill: 'refine-ticket', text: 'x\n\nARGUMENTS: add dark mode' } as never)
  tree[ROOT] = [...tree[ROOT]!, { name: 'dark-mode', kind: 'dir' }]
  tree[`${ROOT}/dark-mode`] = [{ name: 'dark-mode.REQUIREMENTS.md', kind: 'file', mtimeMs: 20 }]
  await $.tool.call({ tool: 'Write', file_path: `${ROOT}/dark-mode/dark-mode.REQUIREMENTS.md`, content: 'x' } as never)
  await $.tool.call({ tool: 'Write', file_path: `${ROOT}/dark-mode/notes.txt`, content: 'x' } as never)
  tree[`${ROOT}/99-old`] = [{ name: '99-old.TICKET.md', kind: 'file', mtimeMs: 30 }]
  await $.turn.complete({ answer: '', durationMs: 1 } as never)
  expect((await ui.find({ key: 'run' }))?.text).toBe('▶ Run plan')
  await ui.unmount()
})

test('a planning file written with a Windows path shows at once', async ($, on) => {
  const { ui, saved, tree } = await band($, on)
  await $.skill.prompt({ skill: 'refine-ticket', text: 'x\n\nARGUMENTS: add dark mode' } as never)
  tree[ROOT] = [...tree[ROOT]!, { name: 'dark-mode', kind: 'dir' }]
  tree[`${ROOT}/dark-mode`] = [{ name: 'dark-mode.REQUIREMENTS.md', kind: 'file', mtimeMs: 20 }]
  const file = `${ROOT}/dark-mode/dark-mode.REQUIREMENTS.md`
  await $.tool.call({ tool: 'Write', file_path: file.replaceAll('/', '\\'), content: 'x' } as never)
  expect(stored(saved).at(-1)?.wrote).toBe(file)
  expect((await ui.find({ key: 'run' }))?.text).toBe('▶ Run plan')
  await ui.unmount()
})

test('noting a planning file keeps a run another session stored meanwhile', async ($, on) => {
  const other: Run = { skill: 'handover', args: '', task: '99-old', at: 2, session: 's2', checkout: '/r' }
  let arrives = false
  const { ui, saved } = await band($, on, {
    runs: [],
    onSessionId: (store) => {
      if (!arrives) return
      arrives = false
      store['runs:/r'] = [...stored(store), other]
    },
  })
  await $.skill.prompt({ skill: 'refine-ticket', text: 'x\n\nARGUMENTS: add dark mode' } as never)
  arrives = true
  await $.tool.call({ tool: 'Write', file_path: `${ROOT}/dark-mode/dark-mode.REQUIREMENTS.md`, content: 'x' } as never)
  expect(stored(saved).map((r) => [r.session, r.wrote !== undefined])).toEqual([['s1', true], ['s2', false]])
  await ui.unmount()
})

test('a self-review with arguments belongs to the shown task and its group', async ($, on) => {
  const { ui, saved, tree } = await band($, on, { runs: [] })
  await $.skill.prompt({ skill: 'self-review', text: 'x\n\nARGUMENTS: autoaccept' } as never)
  expect(stored(saved).at(-1)).toMatchObject({ skill: 'self-review', task: '123-x', group: 1 })
  tree[`${ROOT}/123-x`] = [...tree[`${ROOT}/123-x`]!, { name: '123-x.SELF-REVIEW.md', kind: 'file' }]
  await $.turn.complete({ answer: '', durationMs: 1 } as never)
  expect((await ui.find({ key: 'run' }))?.text).not.toBe('▶ Run self-review')
  await ui.unmount()
})

test('a self-review stays on the shown task when its arguments name another one', async ($, on) => {
  const { ui, saved } = await band($, on, { runs: [] })
  await $.skill.prompt({ skill: 'self-review', text: 'x\n\nARGUMENTS: 99' } as never)
  expect(stored(saved).at(-1)).toMatchObject({ task: '123-x' })
  await ui.unmount()
})

test('a worktree shows its own planning files, and those only the main checkout has', async ($, on) => {
  const own = '/w/.agents/plans'
  const { ui, saved } = await band($, on, {
    checkout: '/w', runs: [],
    tree: { [own]: [{ name: 'README.md', kind: 'file' }, { name: '7-b', kind: 'dir' }], [`${own}/7-b`]: [{ name: '7-b.TICKET.md', kind: 'file', mtimeMs: 5 }] },
  })
  expect((await ui.find({ key: 'run' }))?.text).toBe('▶ Run refine')
  await $.skill.prompt({ skill: 'execute-plan-tasks', text: `x\n\nARGUMENTS: ${PLN}` } as never)
  expect(stored(saved).at(-1)).toMatchObject({ task: '123-x', checkout: '/w' })
  expect(await ui.find({ type: 'Text', text: 'PR 2/2 · task 2.2' })).toBeDefined()
  await ui.unmount()
})

test('the end of a session marks its runs ended', async ($, on) => {
  const { ui, saved } = await band($, on, { runs: [] })
  await $.skill.prompt({ skill: 'refine-ticket', text: `x\n\nARGUMENTS: ${OTHER}` } as never)
  await $.session.end({ reason: 'other', sessionId: 's1' } as never)
  expect((stored(saved))[0]?.endedAt).toBeDefined()
  await ui.unmount()
})

test('off hides the band, on brings it back', async ($, on) => {
  const { ui, saved } = await band($, on)
  expect((await $.command.run({ command: 'workflow-band', args: 'off' } as never)).text).toBe('Workflow band hidden. /workflow-band on brings it back.')
  expect(await ui.find({ key: 'run' })).toBeUndefined()
  expect((await $.command.run({ command: 'workflow-band', args: 'on' } as never)).text).toBe('Workflow band shown.')
  expect(await ui.find({ key: 'run' })).toBeDefined()
  expect((await $.command.run({ command: 'workflow-band', args: 'x' } as never)).text).toBe('Usage: /workflow-band off|on')
  await ui.unmount()
})

test('three groups ticked before any review: the band walks every group and each run lands on the group shown', async ($, on) => {
  const plan = ['## Tasks', ...[1, 2, 3].flatMap((n) => [`### Group ${n} — G${n}`, `- [x] **${n}.1 T** — step`])].join('\n')
  const { ui, saved } = await band($, on, { runs: [], files: { [PLN]: plan } })
  const seen: [string | undefined, number | undefined][] = []
  for (let i = 0; i < 6; i++) {
    const label = (await ui.find({ key: 'run' }))?.text
    await $.skill.prompt({ skill: label?.includes('self-review') ? 'self-review' : 'handover', text: 'x' } as never)
    seen.push([label, stored(saved).at(-1)?.group])
  }
  expect(seen.map(([, g]) => g).sort()).toEqual([1, 1, 2, 2, 3, 3])
  expect(await ui.find({ key: 'run' })).toBeUndefined()
  await ui.unmount()
})
