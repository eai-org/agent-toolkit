import type { FileInfo, Task, TaskView } from '../types'

export type { Action, CompactItem, FileInfo, Row, Status, Task, TaskView } from '../types'

export type Reader = { read: (path: string) => Promise<string> }
export type Run = { skill: string; args: string; task: string; at: number; session: string; checkout: string; endedAt?: number; item?: string; group?: number; wrote?: string }
export type Workflow = {
  id: string
  name: string
  roots: readonly string[]
  skills: readonly string[]
  tasks: (files: FileInfo[], io: Reader) => Promise<Task[]>
  taskOf: (skill: string, args: string, tasks: Task[]) => string | undefined
  // false when the skill works on the task shown, whatever its arguments say
  takesTask: (skill: string) => boolean
  annotate: (run: Run, task: Task, earlier: Run[], io: Reader) => Promise<Run>
  view: (task: Task, runs: Run[], io: Reader) => Promise<TaskView>
}
