/**
 * Settings › Storage › Drives (ADR-039): what each drive reports about
 * itself, read by the helper with smartctl, and a mark on the one that
 * needs attention. The server decides which; this only shows it.
 */
import { useCallback } from 'react'
import { Alert, Box } from '@mui/material'
import type { Drive, DriveAttention } from '../../api'
import { useI18n, type I18n, type MessageKey } from '../../i18n'
import { useApi } from '../../shell/DesktopData'
import { colors } from '../../theme'
import { driveLevel, type DriveLevel } from '../driveLevel'
import { Card, Dot, MONO, SectionTitle } from '../parts'
import { useAwake, usePolled } from '../usePolled'

/** SMART figures move slowly, and reading them wakes nothing but takes a moment. */
const REFRESH_MS = 60_000

const REASONS: Record<DriveAttention, MessageKey> = {
  failed: 'settings.drives.attention.failed',
  critical_warning: 'settings.drives.attention.critical_warning',
  spare_low: 'settings.drives.attention.spare_low',
  media_errors: 'settings.drives.attention.media_errors',
}

const SECONDARY = { color: 'text.secondary', fontSize: 12.5 } as const

const LEVEL_COLORS: Record<DriveLevel, string> = { act: colors.error, watch: colors.warning, fine: colors.success, unknown: 'text.disabled' }

/** The drive's own check in words, and the colour of its dot. */
function verdict(d: Drive): { label: MessageKey; color: string } {
  const label = d.passed === null ? 'settings.drives.unknown' : d.passed ? 'settings.drives.passed' : 'settings.drives.failed'
  return { label, color: LEVEL_COLORS[driveLevel(d)] }
}

/** The six figures, each "—" when the drive does not report it. */
function figures(d: Drive, { t, format }: I18n): [label: string, value: string][] {
  const shown = <T,>(value: T | null, show: (v: T) => string) => (value === null ? '—' : show(value))
  return [
    [t('settings.drives.wear'), shown(d.wearPercent, format.percent)],
    [t('settings.drives.spare'), shown(d.sparePercent, format.percent)],
    [t('settings.drives.temp'), shown(d.tempC, (c) => `${c} °C`)],
    [t('settings.drives.hours'), shown(d.powerOnHours, (hours) => t('settings.drives.hoursValue', { hours }))],
    [t('settings.drives.unsafe'), shown(d.unsafeShutdowns, String)],
    [t('settings.drives.mediaErrors'), shown(d.mediaErrors, String)],
  ]
}

function DriveCard({ drive }: { drive: Drive }) {
  const i18n = useI18n()
  const { t, format } = i18n
  const { label, color } = verdict(drive)
  return (
    <Card sx={{ mb: 1.25 }}>
      <Box role="group" aria-label={drive.model || drive.name}>
        <Box sx={{ display: 'flex', flexWrap: 'wrap', alignItems: 'baseline', columnGap: 1 }}>
          <Box component="span"><Dot color={color} />{drive.model || drive.name}</Box>
          {drive.model && <Box component="span" sx={{ ...SECONDARY, fontFamily: MONO }}>{drive.name}</Box>}
          {drive.size !== null && <Box component="span" sx={SECONDARY}>{format.bytes(drive.size)}</Box>}
          <Box component="span" sx={{ marginInlineStart: 'auto', color: 'text.secondary' }}>{t(label)}</Box>
        </Box>
        <Box component="dl" sx={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(118px, 1fr))', gap: '8px 12px', m: 0, mt: 1.25 }}>
          {figures(drive, i18n).map(([name, value]) => (
            <Box key={name}>
              <Box component="dt" sx={SECONDARY}>{name}</Box>
              <Box component="dd" sx={{ m: 0, fontVariantNumeric: 'tabular-nums' }}>{value}</Box>
            </Box>
          ))}
        </Box>
        {drive.attention.length > 0 && (
          <Alert severity={drive.attention.includes('failed') ? 'error' : 'warning'} sx={{ mt: 1.25 }}>
            {drive.attention.map((reason) => <Box key={reason}>{t(REASONS[reason])}</Box>)}
          </Alert>
        )}
      </Box>
    </Card>
  )
}

export function Drives({ minimized }: { minimized: boolean }) {
  const { t } = useI18n()
  const api = useApi()
  const load = useCallback(() => api.drives(), [api])
  const { data, failed } = usePolled(load, REFRESH_MS, useAwake(minimized))
  const state = !data ? (failed ? 'settings.drives.unavailable' : 'settings.drives.loading') : data.length === 0 ? 'settings.drives.none' : null
  return (
    <Box sx={{ mb: 2.5 }}>
      <SectionTitle>{t('settings.drives.title')}</SectionTitle>
      {state && <Box role="status" sx={{ color: 'text.secondary' }}>{t(state)}</Box>}
      {data?.map((drive) => <DriveCard key={drive.name} drive={drive} />)}
      {data && failed && <Alert severity="warning" sx={{ mt: 1 }}>{t('settings.drives.unavailable')}</Alert>}
    </Box>
  )
}
