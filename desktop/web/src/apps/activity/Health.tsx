/**
 * Activity Monitor › Health (ADR-040): one line per reading with a verdict.
 * The stats come with the desktop; the drives and the kernel's errors are
 * asked for here, once a minute, and only for an administrator.
 */
import { useCallback } from 'react'
import { useI18n, type I18n, type MessageKey } from '../../i18n'
import { useApi, useUser } from '../../shell/DesktopData'
import { colors } from '../../theme'
import { DataTable, Dot, ViewBody, type Column } from '../parts'
import { useAwake, usePolled, type Polled } from '../usePolled'
import { healthRows, KERNEL_LINES, NONE, type Asked, type HealthRow, type Verdict } from './healthRows'
import type { ViewProps } from './views'

/** Drives and the kernel log move slowly; reading them takes the helper a moment. */
const REFRESH_MS = 60_000
/** Priority "error" and worse, over the last day. */
const KERNEL_FILTER = { kernel: true, hours: 24, priority: 3, lines: KERNEL_LINES } as const

const VERDICTS: Record<Verdict, { color: string; label: MessageKey | null }> = {
  fine: { color: colors.success, label: 'health.verdict.fine' },
  watch: { color: colors.warning, label: 'health.verdict.watch' },
  act: { color: colors.error, label: 'health.verdict.act' },
  unknown: { color: 'text.disabled', label: null },
}

function asked<T>({ data, failed }: Polled<T>, admin: boolean): Asked<T> {
  if (!admin) return { state: 'adminOnly' }
  if (data !== null) return { state: 'ready', value: data }
  return { state: failed ? 'unavailable' : 'loading' }
}

function columns({ t }: I18n): Column<HealthRow>[] {
  return [
    { label: t('health.col.reading'), cell: (row) => row.label },
    { label: t('health.col.value'), cell: (row) => row.value },
    {
      label: t('health.col.verdict'),
      cell: ({ verdict }) => {
        const { color, label } = VERDICTS[verdict]
        return <><Dot color={color} />{label ? t(label) : NONE}</>
      },
    },
  ]
}

export function HealthView({ stats, minimized }: ViewProps) {
  const i18n = useI18n()
  const api = useApi()
  const { admin } = useUser()
  const awake = useAwake(minimized) && admin
  const loadDrives = useCallback(() => api.drives(), [api])
  const loadKernel = useCallback(() => api.journal(KERNEL_FILTER).then((page) => page.entries.length), [api])
  const drives = asked(usePolled(loadDrives, REFRESH_MS, awake), admin)
  const kernelErrors = asked(usePolled(loadKernel, REFRESH_MS, awake), admin)
  const rows = healthRows({ stats, drives, kernelErrors }, i18n)
  return (
    <ViewBody>
      <DataTable label={i18n.t('activity.view.Health')} rows={rows} columns={columns(i18n)} rowKey={(row) => row.key} />
    </ViewBody>
  )
}
