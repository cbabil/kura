/**
 * How a phone or computer comes to trust Kura's certificate (ADR-046): the
 * steps for the device at hand and the file it needs. Open to anyone, at
 * /trust: a device has to get here before it trusts anything.
 */
import { useEffect, useState } from 'react'
import { Alert, Box, Button, Link } from '@mui/material'
import { useTheme } from '@mui/material/styles'
import type { Api } from '../api'
import { useI18n, type MessageKey } from '../i18n'
import { detect, DEVICES, FILES, isAddress, STEPS, type Device } from './devices'

interface Props {
  api: Api
  /** The device to show first; the browser's own when not given. */
  device?: Device | null
  /** The host Kura was opened by; the address bar's when not given. */
  host?: string
}

export function Trust({ api, device = detect(navigator.userAgent, navigator.maxTouchPoints), host = location.hostname }: Props) {
  const k = useTheme().kura
  const { t } = useI18n()
  const [chosen, setChosen] = useState<Device | null>(device)
  /** undefined while it is asked for, null on a server without an authority. */
  const [fingerprint, setFingerprint] = useState<string | null | undefined>(undefined)
  const [name, setName] = useState<string | null>(null)

  useEffect(() => {
    // One request that needs no sign-in: the rest of the API does
    api.authority().then((a) => {
      setFingerprint(a.fingerprint)
      setName(a.name ?? null)
    }, () => setFingerprint(null))
  }, [api])

  const steps = chosen ? Array.from({ length: STEPS[chosen] }, (_, i) => `trust.${chosen}.${i + 1}` as MessageKey) : []
  const byName = name ? `https://${name}/trust` : ''
  return (
    <Box component="main" sx={{ position: 'fixed', inset: 0, display: 'grid', placeItems: 'start center', background: k.wall, p: 2, overflow: 'auto' }}>
      <Box sx={{ width: 'min(560px, 100%)', py: 4, fontSize: 14, lineHeight: 1.6 }}>
        <Box component="h1" sx={{ fontSize: 'clamp(1.25rem, 2vw, 1.75rem)', fontWeight: 700, m: 0 }}>{t('trust.title')}</Box>
        <Box sx={{ color: 'text.secondary', mt: 0.5, mb: 3 }}>{t('trust.lead')}</Box>
        {fingerprint === null && <Alert severity="warning" sx={{ mb: 3 }}>{t('trust.none')}</Alert>}
        {fingerprint && isAddress(host) && name && (
          <Alert severity="warning" sx={{ mb: 3 }}>
            {t('trust.byAddress', { name })} <Link href={byName}>{byName}</Link>
          </Alert>
        )}
        {fingerprint && (
          <>
            <Box role="group" aria-label={t('trust.devices')} sx={{ display: 'flex', flexWrap: 'wrap', gap: 1, mb: 2 }}>
              {DEVICES.map((d) => (
                <Button key={d} size="small" variant={d === chosen ? 'contained' : 'outlined'} aria-pressed={d === chosen} onClick={() => setChosen(d)}>
                  {t(`trust.device.${d}`)}
                </Button>
              ))}
            </Box>
            {chosen ? (
              <>
                <Box component="ol" aria-label={t(`trust.device.${chosen}`)} sx={{ pl: 2.5, m: 0, mb: 2, '& li': { mb: 0.75 } }}>
                  {steps.map((key) => <li key={key}>{t(key)}</li>)}
                </Box>
                <Button variant="contained" href={FILES[chosen]}>
                  {t(chosen === 'ios' ? 'trust.file.profile' : 'trust.file.certificate')}
                </Button>
              </>
            ) : (
              <Box sx={{ color: 'text.secondary' }}>{t('trust.pick')}</Box>
            )}
            <Box sx={{ fontSize: 12.5, color: 'text.secondary', mt: 4 }}>{t('trust.fingerprint')}</Box>
            <Box sx={{ fontFamily: 'monospace', fontSize: 12, overflowWrap: 'anywhere', mt: 0.5 }}>{fingerprint}</Box>
          </>
        )}
        <Box sx={{ mt: 4 }}><Link href="/">{t('trust.back')}</Link></Box>
      </Box>
    </Box>
  )
}
