/**
 * Activity Monitor › Health (ADR-040): the readings that say whether the
 * machine is well, each with a verdict. Everything here is worked out from
 * what the desktop already has; nothing is asked of the server.
 */
import type { Drive, DriveAttention, Unit } from '../../api'
import type { I18n, MessageKey } from '../../i18n'
import type { Stats } from '../../shell/useStats'
import { driveLevel } from '../driveLevel'
import { unitName } from '../parts'
import { NEARLY_FULL } from '../Volumes'

/** `unknown`: nothing to judge (not told, not allowed, or still asking). */
export type Verdict = 'fine' | 'watch' | 'act' | 'unknown'

export interface HealthRow {
  key: string
  label: string
  value: string
  verdict: Verdict
}

/** A reading only administrators get: its answer, or why there is none. */
export type Asked<T> = { state: 'ready'; value: T } | { state: 'loading' | 'unavailable' | 'adminOnly' }

interface HealthInput {
  stats: Stats
  drives: Asked<Drive[]>
  /** Kernel messages of priority "error" or worse in the last day, at most KERNEL_LINES. */
  kernelErrors: Asked<number>
}

/** Memory in use by programs (cache left out), in percent. */
export const MEMORY_WATCH = 90
/** How full a volume is, in percent: from where Storage turns its bar red. */
export const DISK_WATCH = NEARLY_FULL * 100
export const DISK_ACT = 95
/** The hottest sensor, in °C. */
const TEMP_WATCH = 80
const TEMP_ACT = 95
/** The most kernel errors asked for; that many reads as "or more". */
export const KERNEL_LINES = 100

/** Shown where there is nothing to show. */
export const NONE = '—'

const MISSING: Record<Exclude<Asked<never>['state'], 'ready'>, MessageKey> = {
  loading: 'health.loading',
  unavailable: 'health.unavailable',
  adminOnly: 'health.adminOnly',
}

export const level = (value: number, watch: number, act = Infinity): Verdict => (value >= act ? 'act' : value >= watch ? 'watch' : 'fine')
export const percentOf = (part: number, whole: number) => (whole > 0 ? (part / whole) * 100 : 0)
const unknown = (key: string, label: string, value = NONE): HealthRow => ({ key, label, value, verdict: 'unknown' })

function serviceRows(units: Unit[], { t }: I18n): HealthRow[] {
  const [services, restarts] = [t('activity.view.Services'), t('activity.col.restarts')]
  if (units.length === 0) return [unknown('services', services), unknown('restarts', restarts)]
  const failed = units.filter((u) => u.state === 'failed')
  const running = units.filter((u) => u.state === 'active').length
  const counted = units.some((u) => u.restarts != null)
  const restarted = units.filter((u) => (u.restarts ?? 0) > 0)
  return [
    {
      key: 'services', label: services, verdict: failed.length > 0 ? 'act' : 'fine',
      value: failed.length > 0
        ? t('health.services.failed', { names: failed.map((u) => unitName(u.name)).join(', ') })
        : t('health.services.value', { active: running, total: units.length }),
    },
    !counted ? unknown('restarts', restarts) : {
      key: 'restarts', label: restarts, verdict: restarted.length > 0 ? 'watch' : 'fine',
      value: restarted.length > 0 ? restarted.map((u) => `${unitName(u.name)} × ${u.restarts}`).join(', ') : t('health.none'),
    },
  ]
}

function memoryAndStorage({ latest }: Stats, { t, format }: I18n): HealthRow[] {
  if (!latest) return [unknown('memory', t('activity.view.Memory'))]
  const used = (part: number, whole: number) =>
    `${format.percent(percentOf(part, whole))} · ${t('activity.of', { used: format.bytes(part), size: format.bytes(whole) })}`
  return [
    {
      key: 'memory', label: t('activity.view.Memory'), value: used(latest.memUsed, latest.memTotal),
      verdict: level(percentOf(latest.memUsed, latest.memTotal), MEMORY_WATCH),
    },
    ...latest.disks.map((d) => ({
      key: `disk:${d.mount}`, label: t('health.storage', { mount: d.mount }), value: used(d.used, d.size),
      verdict: level(percentOf(d.used, d.size), DISK_WATCH, DISK_ACT),
    })),
  ]
}

function temperature({ sensors }: Stats, { t }: I18n): HealthRow {
  const label = t('activity.col.temp')
  if (sensors.length === 0) return unknown('temperature', label)
  const hottest = sensors.reduce((a, b) => (b.tempC > a.tempC ? b : a))
  return { key: 'temperature', label, value: `${hottest.name} · ${hottest.tempC.toFixed(1)} °C`, verdict: level(hottest.tempC, TEMP_WATCH, TEMP_ACT) }
}

/** What a drive says is wrong, shortly, or its own check in words. */
function driveRow(d: Drive, { t, format }: I18n): HealthRow {
  const reason = (r: DriveAttention): string => {
    if (r === 'failed') return t('settings.drives.failed')
    if (r === 'critical_warning') return t('settings.drives.attention.critical_warning')
    if (r === 'spare_low') return `${t('settings.drives.spare')}: ${d.sparePercent === null ? NONE : format.percent(d.sparePercent)}`
    return r === 'media_errors' ? `${t('settings.drives.mediaErrors')}: ${d.mediaErrors ?? NONE}` : r
  }
  const own: MessageKey = d.passed === null ? 'settings.drives.unknown' : d.passed ? 'settings.drives.passed' : 'settings.drives.failed'
  return {
    key: `drive:${d.name}`, label: t('health.drive', { name: d.model || d.name }), verdict: driveLevel(d),
    value: d.attention.length > 0 ? d.attention.map(reason).join(', ') : t(own),
  }
}

function drives(asked: Asked<Drive[]>, i18n: I18n): HealthRow[] {
  const label = i18n.t('settings.drives.title')
  if (asked.state !== 'ready') return [unknown('drives', label, i18n.t(MISSING[asked.state]))]
  if (asked.value.length === 0) return [unknown('drives', label, i18n.t('settings.drives.none'))]
  return asked.value.map((d) => driveRow(d, i18n))
}

function kernel(asked: Asked<number>, { t }: I18n): HealthRow {
  const label = t('health.kernel')
  if (asked.state !== 'ready') return unknown('kernel', label, t(MISSING[asked.state]))
  const count = asked.value
  return { key: 'kernel', label, value: count >= KERNEL_LINES ? `${KERNEL_LINES}+` : String(count), verdict: count > 0 ? 'watch' : 'fine' }
}

/** One line per reading, in the order the view shows them. */
export function healthRows({ stats, drives: askedDrives, kernelErrors }: HealthInput, i18n: I18n): HealthRow[] {
  return [
    ...serviceRows(stats.units, i18n),
    ...memoryAndStorage(stats, i18n),
    temperature(stats, i18n),
    ...drives(askedDrives, i18n),
    kernel(kernelErrors, i18n),
  ]
}
