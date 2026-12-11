/** The catalog's search field and its kinds: every app, the installed ones, or one kind. */
import { Box, Button, TextField } from '@mui/material'
import type { Category } from '../../api'
import { useI18n } from '../../i18n'
import type { Kind } from './filter'

interface Props {
  query: string
  kind: Kind
  /** The kinds the catalog has apps of. */
  kinds: Category[]
  onQuery(query: string): void
  onKind(kind: Kind): void
}

export function CatalogFilter({ query, kind, kinds, onQuery, onKind }: Props) {
  const { t } = useI18n()
  const all: Kind[] = ['all', 'installed', ...kinds]
  return (
    <Box sx={{ display: 'flex', alignItems: 'center', gap: 1, flexWrap: 'wrap', mb: 1.5, flexShrink: 0 }}>
      <TextField type="search" size="small" value={query} onChange={(e) => onQuery(e.target.value)} placeholder={t('catalog.search')}
        slotProps={{ htmlInput: { 'aria-label': t('catalog.search') } }} sx={{ width: 220 }} />
      <Box role="group" aria-label={t('catalog.filter')} sx={{ display: 'flex', gap: 0.5, flexWrap: 'wrap' }}>
        {all.map((one) => (
          <Button key={one} size="small" aria-pressed={one === kind} variant={one === kind ? 'contained' : 'text'}
            color={one === kind ? 'primary' : 'inherit'} onClick={() => onKind(one)} sx={{ minWidth: 0, px: 1.25 }}>
            {t(`catalog.category.${one}`)}
          </Button>
        ))}
      </Box>
    </Box>
  )
}
