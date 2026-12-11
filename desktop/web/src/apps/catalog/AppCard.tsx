/** One app of the catalog: what it is, whether it is installed, and what can be done with it. */
import { Box, Button, Link } from '@mui/material'
import type { CatalogApp } from '../../api'
import { hasMessage, useI18n } from '../../i18n'
import { useSystem } from '../../shell/DesktopData'
import { colors } from '../../theme'
import { Card, Dot } from '../parts'
import { CatalogIcon } from './CatalogIcon'

const MIB = 1024 * 1024

interface Props {
  app: CatalogApp
  /** A job runs or is being started: nothing else can be. */
  busy: boolean
  onInstall(): void
  onUpdate(): void
  onRemove(): void
  onSignIn(): void
}

export function AppCard({ app, busy, onInstall, onUpdate, onRemove, onSignIn }: Props) {
  const { t, format } = useI18n()
  const system = useSystem()
  const { installed } = app
  const outdated = installed !== null && installed.version !== app.version
  /** What the app is, in a sentence. An app without one shows its name only. */
  const blurb = `catalog.blurb.${app.id}`
  /**
   * A warning about a sign-in everybody knows. Not for an app whose first
   * password Kura makes, unless it was installed before Kura made one.
   */
  const hint = `catalog.hint.${app.id}`
  const published = app.signIn === undefined || (installed !== null && !installed.hasSignIn)
  const needs = app.memoryMb * MIB
  const plain = installed ? `http://${location.hostname}:${installed.port}` : ''
  // Over HTTPS through Kura's proxy when it has a port there (ADR-045), else on its own port, which an app for HTTPS only keeps off the network.
  const page = installed?.tlsPort ? `https://${location.hostname}:${installed.tlsPort}` : app.httpsOnly ? '' : plain
  const short = system !== null && needs > system.memTotal
  return (
    <Card sx={{ display: 'flex', flexDirection: 'column', gap: 1 }}>
      <Box role="listitem" aria-label={app.name} sx={{ display: 'flex', flexDirection: 'column', gap: 1, flex: 1 }}>
        <Box sx={{ display: 'flex', alignItems: 'center', gap: 1.25 }}>
          <CatalogIcon id={app.id} name={app.name} size={40} />
          <Box sx={{ minWidth: 0 }}>
            <Box sx={{ fontWeight: 600, fontSize: 15, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{app.name}</Box>
            <Box sx={{ fontSize: 12, color: 'text.secondary' }}>
              {t(`catalog.category.${app.category}`)} · {t('catalog.version', { version: app.version })}
            </Box>
          </Box>
        </Box>
        <Box sx={{ fontSize: 12.5, color: 'text.secondary', flex: 1 }}>
          {hasMessage(blurb) && t(blurb)}{published && hasMessage(hint) && ` ${t(hint)}`}
        </Box>
        {app.memoryMb > 0 && (
          <Box sx={{ fontSize: 12.5, color: short ? colors.warning : 'text.secondary' }}>
            {short
              ? t('catalog.needsMore', { size: format.bytes(needs), total: format.bytes(system.memTotal) })
              : t('catalog.needs', { size: format.bytes(needs) })}
          </Box>
        )}
        <Box sx={{ fontSize: 12.5 }}>
          <Dot color={installed ? colors.success : 'text.disabled'} />
          {installed ? t('catalog.installed', { port: installed.port }) : t('catalog.notInstalled')}
        </Box>
        {outdated && <Box sx={{ fontSize: 12.5, color: colors.warning }}>{t('catalog.updateTo', { installed: installed.version, version: app.version })}</Box>}
        <Box sx={{ display: 'flex', alignItems: 'center', gap: 0.5, flexWrap: 'wrap' }}>
          {installed ? (
            <>
              {page
                ? <Button size="small" variant="contained" component="a" href={page} target="_blank" rel="noopener noreferrer">{t('catalog.open')}</Button>
                : <Button size="small" variant="contained" disabled>{t('catalog.open')}</Button>}
              {/* Its own port stays, for a TV or a phone app that cannot trust Kura's certificate. */}
              {installed.tlsPort && !app.httpsOnly && <Button size="small" component="a" href={plain} target="_blank" rel="noopener noreferrer">{t('catalog.openPlain')}</Button>}
              {installed.hasSignIn && <Button size="small" onClick={onSignIn}>{t('catalog.signIn')}</Button>}
              {outdated && <Button size="small" disabled={busy} onClick={onUpdate}>{t('catalog.update')}</Button>}
              <Button size="small" color="error" disabled={busy} onClick={onRemove}>{t('catalog.remove')}</Button>
            </>
          ) : (
            <Button size="small" variant="contained" disabled={busy} onClick={onInstall}>{t('catalog.install')}</Button>
          )}
          <Link href={app.homepage} target="_blank" rel="noopener noreferrer" sx={{ marginInlineStart: 'auto', fontSize: 12.5 }}>{t('catalog.website')}</Link>
        </Box>
      </Box>
    </Card>
  )
}
