/**
 * The server at a glance: how busy it is, how full, what runs on it and
 * whether it wants anything. It slides in from the edge of the screen,
 * over the windows, when its button in the menu bar is pressed, and goes
 * on Escape or a click elsewhere. Everything shown already reaches the
 * desktop (the stats stream, the update check); only the containers are
 * asked for, and only while it shows. A click opens Activity Monitor.
 */
import { useCallback, useEffect, useState, type ReactNode } from 'react'
import { Box, ButtonBase, ClickAwayListener, Slide } from '@mui/material'
import { useTheme } from '@mui/material/styles'
import { Meter } from '../apps/activity/Charts'
import { DISK_ACT, DISK_WATCH, level, MEMORY_WATCH, percentOf, type Verdict } from '../apps/activity/healthRows'
import { useAwake, usePolled } from '../apps/usePolled'
import { useI18n } from '../i18n'
import { colors } from '../theme'
import { useApi, useBootedAt, useStats, useUpdates } from './DesktopData'
import { MENU_BAR } from './layout'

const CONTAINERS_MS = 15_000
/** A processor this busy, in percent, is worth a look. */
const CPU_WATCH = 90

const TONE: Record<Verdict, string> = { fine: colors.primary, watch: colors.warning, act: colors.error, unknown: colors.primary }

interface RowProps {
  label: string
  value: ReactNode
  /** With a share of the whole, a bar is drawn under the row. */
  percent?: number
  verdict?: Verdict
  color?: string
}

function Row({ label, value, percent, verdict = 'fine', color }: RowProps) {
  return (
    <Box sx={{ py: '5px' }}>
      <Box sx={{ display: 'flex', gap: 2, justifyContent: 'space-between' }}>
        <Box component="span" sx={{ color: 'text.secondary' }}>{label}</Box>
        <Box component="span" sx={{ color, textAlign: 'end', fontVariantNumeric: 'tabular-nums' }}>{value}</Box>
      </Box>
      {percent !== undefined && (
        <Box sx={{ mt: '4px' }}><Meter label={label} total={100} parts={[{ value: percent, color: TONE[verdict] }]} /></Box>
      )}
    </Box>
  )
}

/**
 * What the stats stream says, in whole numbers: a new sample comes every
 * two seconds, and the rows are drawn again only when a number changed.
 */
function Readings() {
  const { t, format } = useI18n()
  const cpu = useStats((s) => (s.latest ? Math.round(s.latest.cpu) : null))
  const memory = useStats((s) => (s.latest ? Math.round(percentOf(s.latest.memUsed, s.latest.memTotal)) : null))
  const disk = useStats((s) => {
    const root = s.latest?.disks.find((d) => d.mount === '/') ?? s.latest?.disks[0]
    return root ? Math.round(percentOf(root.used, root.size)) : null
  })
  const temp = useStats((s) => s.latest?.tempC ?? null)
  if (cpu === null || memory === null) return null
  return (
    <>
      <Row label={t('activity.view.CPU')} value={format.percent(cpu)} percent={cpu} verdict={level(cpu, CPU_WATCH)} />
      <Row label={t('activity.view.Memory')} value={format.percent(memory)} percent={memory} verdict={level(memory, MEMORY_WATCH)} />
      {disk !== null && (
        <Row label={t('activity.view.Storage')} value={format.percent(disk)} percent={disk} verdict={level(disk, DISK_WATCH, DISK_ACT)} />
      )}
      {temp !== null && <Row label={t('glance.temperature')} value={`${Math.round(temp)}°`} />}
    </>
  )
}

/** How many containers run and how many are stopped; nothing when Docker does not answer. */
function ContainersRow() {
  const { t } = useI18n()
  const api = useApi()
  const load = useCallback(() => api.containers(), [api])
  const { data } = usePolled(load, CONTAINERS_MS, useAwake(false))
  if (!data) return null
  const running = data.filter((c) => c.state === 'running').length
  return <Row label={t('app.containers.name')} value={t('glance.containers', { running, stopped: data.length - running })} />
}

function ServicesRow() {
  const { t } = useI18n()
  const known = useStats((s) => s.latest !== null)
  const failed = useStats((s) => s.units.filter((u) => u.state === 'failed').length)
  if (!known) return null
  return (
    <Row label={t('activity.view.Services')} color={failed > 0 ? colors.error : undefined}
      value={failed > 0 ? t('glance.services.failed', { count: failed }) : t('glance.services.ok')} />
  )
}

/** Whether Kura is up to date, has a version ready, or waits for a restart. */
function UpdatesRow() {
  const { t } = useI18n()
  const { status } = useUpdates()
  if (!status) return null
  if (status.restartRequired) return <Row label={t('glance.updates')} value={t('glance.updates.restart')} color={colors.warning} />
  if (status.available) return <Row label={t('glance.updates')} value={t('glance.updates.available', { version: status.available })} color={colors.info} />
  return <Row label={t('glance.updates')} value={t('glance.updates.none')} />
}

/** How long the server has run, counted on each minute. */
function UptimeRow() {
  const { t, format } = useI18n()
  const since = useBootedAt()
  // The minute's tick only draws the row again: the time is read when it is drawn,
  // so it is never from before the server said how long it has run
  const [, setTick] = useState(0)
  useEffect(() => {
    const timer = setInterval(() => setTick((n) => n + 1), 60_000)
    return () => clearInterval(timer)
  }, [])
  if (!since) return null
  return <Row label={t('glance.uptime')} value={format.uptime(since.getTime())} />
}

/** Over the windows, under the menu bar and its menus. */
const LAYER = 1050
/** The menu-bar button that shows and hides the panel: a click on it is not a click elsewhere. */
export const STATUS_TOGGLE = 'data-status-toggle'

interface Props {
  open: boolean
  /** Opens Activity Monitor. */
  onOpen(): void
  onClose(): void
}

export function StatusPanel({ open, onOpen, onClose }: Props) {
  const theme = useTheme()
  const { t } = useI18n()
  useEffect(() => {
    if (!open) return undefined
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [open, onClose])
  const away = (e: MouseEvent | TouchEvent) => {
    if (!(e.target instanceof Element && e.target.closest(`[${STATUS_TOGGLE}]`))) onClose()
  }
  return (
    <Slide in={open} direction={theme.direction === 'rtl' ? 'right' : 'left'} mountOnEnter unmountOnExit>
      <Box sx={{ position: 'absolute', top: MENU_BAR + 8, insetInlineEnd: 8, zIndex: LAYER, width: 260, maxWidth: 'calc(100vw - 16px)' }}>
        {/* A click anywhere opens Activity Monitor; the title is the button a keyboard reaches */}
        <ClickAwayListener onClickAway={away}>
          <Box component="section" aria-label={t('glance.title')} onClick={onOpen} sx={{
            cursor: 'pointer', p: '12px 16px', borderRadius: '14px', fontSize: 13, color: 'text.primary',
            bgcolor: theme.kura.dock, backdropFilter: 'blur(24px)', border: 1, borderColor: 'divider',
          }}>
            <ButtonBase autoFocus aria-label={t('glance.open')} sx={{ display: 'block', width: '100%', mb: '4px', font: 'inherit', fontWeight: 600, textAlign: 'start' }}>
              {t('glance.title')}
            </ButtonBase>
            <Readings />
            <ContainersRow />
            <ServicesRow />
            <UpdatesRow />
            <UptimeRow />
          </Box>
        </ClickAwayListener>
      </Box>
    </Slide>
  )
}
