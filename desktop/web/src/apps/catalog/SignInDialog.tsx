/**
 * The first sign-in Kura made for an app (ADR-043): asks for the
 * administrator's own password, then shows the user name and the password
 * the app started with. The password is text, not a field, so a browser's
 * password manager has nothing to save, and it is gone when this closes.
 */
import { useState, type FormEvent } from 'react'
import { Alert, Box, Button, Dialog, DialogActions, DialogContent, DialogTitle, TextField } from '@mui/material'
import { ApiError, type AppSignIn, type CatalogApp } from '../../api'
import { useI18n, type MessageKey } from '../../i18n'
import { useApi } from '../../shell/DesktopData'

const PAPER = { paper: { sx: { width: 420 } } }

function Shown({ signIn }: { signIn: AppSignIn }) {
  const { t } = useI18n()
  const [copied, setCopied] = useState(false)
  const copy = () => {
    navigator.clipboard.writeText(signIn.password).then(() => setCopied(true), () => setCopied(false))
  }
  const row = { display: 'flex', gap: 2, alignItems: 'baseline', mb: 1 }
  return (
    <>
      <Box sx={row}>
        <Box component="span" sx={{ color: 'text.secondary', minWidth: 96 }}>{t('signin.user')}</Box>
        <Box component="span" sx={{ userSelect: 'all' }}>{signIn.user}</Box>
      </Box>
      <Box sx={row}>
        <Box component="span" sx={{ color: 'text.secondary', minWidth: 96 }}>{t('signin.password')}</Box>
        <Box component="span" sx={{ fontFamily: 'monospace', wordBreak: 'break-all', userSelect: 'all' }}>{signIn.password}</Box>
      </Box>
      <Button size="small" onClick={copy}>{t(copied ? 'catalog.signIn.copied' : 'catalog.signIn.copy')}</Button>
      <Box sx={{ mt: 1.5, fontSize: 12.5, color: 'text.secondary' }}>{t('catalog.signIn.note')}</Box>
    </>
  )
}

export function SignInDialog({ app, onClose }: { app: CatalogApp; onClose(): void }) {
  const api = useApi()
  const { t } = useI18n()
  const [current, setCurrent] = useState('')
  const [busy, setBusy] = useState(false)
  const [refused, setRefused] = useState<MessageKey | null>(null)
  const [signIn, setSignIn] = useState<AppSignIn | null>(null)
  const submit = (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setRefused(null)
    api.appSignIn(app.id, current).then(
      (found) => {
        setCurrent('')
        setSignIn(found)
      },
      (err: unknown) => setRefused(err instanceof ApiError && err.code === 'bad_request' ? 'catalog.signIn.wrong' : 'catalog.signIn.failed'),
    ).finally(() => setBusy(false))
  }
  return (
    <Dialog open onClose={onClose} aria-labelledby="catalog-sign-in" slotProps={PAPER}>
      <Box component="form" onSubmit={submit}>
        <DialogTitle id="catalog-sign-in">{t('catalog.signIn.title', { name: app.name })}</DialogTitle>
        <DialogContent>
          {signIn ? <Shown signIn={signIn} /> : (
            <>
              <Box sx={{ mb: 1.5 }}>{t('catalog.signIn.ask')}</Box>
              {refused && <Alert severity="error" sx={{ mb: 1.5 }}>{t(refused)}</Alert>}
              <TextField size="small" fullWidth autoFocus type="password" autoComplete="current-password" label={t('catalog.signIn.current')}
                value={current} onChange={(e) => setCurrent(e.target.value)} />
            </>
          )}
        </DialogContent>
        <DialogActions>
          {signIn ? <Button onClick={onClose}>{t('files.close')}</Button> : (
            <>
              <Button onClick={onClose}>{t('power.cancel')}</Button>
              <Button type="submit" variant="contained" disabled={busy || !current}>{t('catalog.signIn.show')}</Button>
            </>
          )}
        </DialogActions>
      </Box>
    </Dialog>
  )
}
