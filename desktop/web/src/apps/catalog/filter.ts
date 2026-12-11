/** Which apps of the catalog show: by what is typed and the kind chosen, installed ones first. */
import { CATEGORIES, type CatalogApp, type Category } from '../../api'

/** Every app, the installed ones, or one kind. */
export type Kind = 'all' | 'installed' | Category

/** The kinds the catalog has apps of, in the filter's order. */
export const kindsOf = (apps: CatalogApp[]): Category[] => CATEGORIES.filter((kind) => apps.some((a) => a.category === kind))

/** The apps whose name holds `query` and that are of `kind`; installed ones come first, each group in the order given. */
export function visibleApps(apps: CatalogApp[], query: string, kind: Kind): CatalogApp[] {
  const asked = query.trim().toLowerCase()
  const shown = apps.filter(
    (a) =>
      a.name.toLowerCase().includes(asked) &&
      (kind === 'all' || (kind === 'installed' ? a.installed !== null : a.category === kind)),
  )
  return [...shown.filter((a) => a.installed), ...shown.filter((a) => !a.installed)]
}
