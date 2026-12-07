import type { Status } from '../types'

export const ICON: Record<Status, string> = { done: '☑', current: '▣', todo: '☐', skipped: '☐', unknown: '?', stopped: '⚠' }
export const isDim = (s: Status) => s === 'todo' || s === 'unknown' || s === 'skipped'
export const TONE: Partial<Record<Status, 'success' | 'suggestion' | 'warning'>> = { done: 'success', current: 'suggestion', stopped: 'warning' }
