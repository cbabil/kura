import { CATEGORIES } from '../../api'
import { hasMessage } from '../../i18n'
import { en } from '../../i18n/en'
import { fr } from '../../i18n/fr'

/** The facts of the templates Kura ships, from the repository itself. */
const FACTS = import.meta.glob<{ id: string; category: string }>('../../../../../packages/os-desktop/catalog/*/app.json', { eager: true, import: 'default' })

/** Every language translated by machine, by its file. */
const LOCALES = import.meta.glob<Record<string, string>>('../../i18n/locales/*.json', { eager: true, import: 'default' })

describe('the shipped catalog', () => {
  const apps = Object.values(FACTS)

  it('has a sentence for every app, so no card is empty', () => {
    expect(apps.length).toBeGreaterThanOrEqual(6)
    expect(apps.filter((a) => !hasMessage(`catalog.blurb.${a.id}`)).map((a) => a.id)).toEqual([])
  })

  it('has only apps of a kind the filter knows', () => {
    expect(apps.filter((a) => !(CATEGORIES as readonly string[]).includes(a.category)).map((a) => a.id)).toEqual([])
  })

  it('says to change the password of an app that starts with a published sign-in', () => {
    expect(en['catalog.hint.grafana']).toMatch(/admin \/ admin.*password/)
    expect(en['catalog.hint.mealie']).toMatch(/password/)
    expect(en['catalog.blurb.grafana']).not.toMatch(/password/)
    // The sign-in itself is the same in every language
    const all = [fr as Record<string, string>, ...Object.values(LOCALES)]
    expect(all.length).toBeGreaterThan(20)
    expect(all.filter((words) => !words['catalog.hint.grafana'].includes('admin / admin'))).toEqual([])
    expect(all.filter((words) => words['catalog.blurb.grafana'].includes('admin / admin'))).toEqual([])
  })

  it('has a hint only for an app of the catalog', () => {
    const hints = Object.keys(en).filter((key) => key.startsWith('catalog.hint.')).map((key) => key.slice('catalog.hint.'.length))
    expect(hints.filter((id) => !apps.some((a) => a.id === id))).toEqual([])
  })
})
