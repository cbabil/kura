/** How a drive is doing, decided once for Settings › Storage and Activity Monitor › Health. */
import type { Drive } from '../api'

/** `unknown`: the drive gives no health report. */
export type DriveLevel = 'fine' | 'watch' | 'act' | 'unknown'

/** Act when the drive's own check failed, watch anything else the server marked. */
export function driveLevel(d: Drive): DriveLevel {
  if (d.passed === false || d.attention.includes('failed')) return 'act'
  if (d.attention.length > 0) return 'watch'
  return d.passed === null ? 'unknown' : 'fine'
}
