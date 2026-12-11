/**
 * An app's icon in the catalog: its own mark where there is one, the tile
 * with its initial otherwise. The marks are fetched when a catalog first
 * shows, not with the desktop; until then the tile stands in.
 */
import { lazy, Suspense } from 'react'
import { InitialTile } from '../../icons/AppIcon'

const CatalogMark = lazy(() => import('./CatalogMark'))

export function CatalogIcon({ id, name, size }: { id: string; name: string; size: number }) {
  const tile = <InitialTile name={name} size={size} />
  return (
    <Suspense fallback={tile}>
      <CatalogMark id={id} size={size} fallback={tile} />
    </Suspense>
  )
}
