import type { CatalogApp, Category } from '../../api'
import { kindsOf, visibleApps } from './filter'

const app = (name: string, category: Category, installed = false): CatalogApp => ({
  id: name.toLowerCase(), name, version: '1', port: 3000, fixedPorts: [], shared: [], homepage: 'https://example.org', category, memoryMb: 256,
  installed: installed ? { port: 3000, version: '1', hasSignIn: false } : null,
})
const APPS = [app('Alpha', 'tools'), app('Beta', 'media', true), app('Gamma', 'media'), app('Delta', 'home')]
const names = (apps: CatalogApp[]) => apps.map((a) => a.name)

describe('the catalog filter', () => {
  it('shows installed apps first and keeps the order otherwise', () => {
    expect(names(visibleApps(APPS, '', 'all'))).toEqual(['Beta', 'Alpha', 'Gamma', 'Delta'])
  })

  it('finds by a part of the name, whatever the case', () => {
    expect(names(visibleApps(APPS, ' AM ', 'all'))).toEqual(['Gamma'])
    expect(visibleApps(APPS, 'zzz', 'all')).toEqual([])
  })

  it('keeps one kind, or the installed apps', () => {
    expect(names(visibleApps(APPS, '', 'media'))).toEqual(['Beta', 'Gamma'])
    expect(names(visibleApps(APPS, '', 'installed'))).toEqual(['Beta'])
    expect(names(visibleApps(APPS, 'g', 'media'))).toEqual(['Gamma'])
  })

  it('lists the kinds the catalog has, in a fixed order', () => {
    expect(kindsOf(APPS)).toEqual(['media', 'home', 'tools'])
  })
})
