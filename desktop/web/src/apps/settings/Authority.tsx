/**
 * Settings › General: Kura's own certificate (ADR-044). A device that
 * trusts it opens Kura, and later its apps, without a warning. Shown to
 * everyone: each person's phone has to trust it for itself. Nothing is
 * shown on a server that has no authority yet.
 */
import { useEffect, useState } from 'react'
import { Box, Button } from '@mui/material'
import { useI18n } from '../../i18n'
import { useApi } from '../../shell/DesktopData'
import { Card, SectionTitle } from '../parts'

/** The page with the steps and the file for the device at hand (ADR-046), signed in or not. */
const TRUST = '/trust'

export function Authority() {
  const api = useApi()
  const { t } = useI18n()
  const [fingerprint, setFingerprint] = useState<string | null>(null)
  useEffect(() => {
    let shown = true
    api.authority().then((a) => shown && setFingerprint(a.fingerprint), () => {})
    return () => {
      shown = false
    }
  }, [api])
  if (!fingerprint) return null
  return (
    <Card sx={{ mb: 2 }}>
      <SectionTitle>{t('settings.authority')}</SectionTitle>
      <Box sx={{ fontSize: 12.5, color: 'text.secondary', mb: 1.5 }}>{t('settings.authority.text')}</Box>
      <Button variant="contained" href={TRUST} target="_blank" rel="noopener">{t('settings.authority.setup')}</Button>
      <Box sx={{ fontSize: 12.5, color: 'text.secondary', mt: 1.5 }}>{t('settings.authority.fingerprint')}</Box>
      <Box sx={{ fontFamily: 'monospace', fontSize: 12, overflowWrap: 'anywhere' }}>{fingerprint}</Box>
    </Card>
  )
}
