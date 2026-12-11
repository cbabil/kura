/**
 * The mock API's App Catalog (see mock.ts): the apps Kura ships, read from
 * the templates themselves, Gitea installed in an older version, and jobs
 * that are done as soon as asked.
 */
import { ApiError, type Api, type AppChange, type Catalog, type CatalogApp, type User } from './types'

type Part = Pick<Api, 'catalog' | 'changeApp' | 'appSignIn'>

/** The first password of every app here: nothing is started, so it opens nothing. */
const MOCK_APP_PASSWORD = 'development-only-0000'

/** Every template's facts, from the repository (packages/os-desktop/catalog). */
const FACTS = import.meta.glob<Omit<CatalogApp, 'installed'> & { secrets?: string[]; signIn?: { user: string; secret?: string } }>('../../../../packages/os-desktop/catalog/*/app.json', { eager: true, import: 'default' })

const shipped = (): CatalogApp[] =>
  Object.values(FACTS)
    // As the server sends them: the user of a first sign-in, never which secret holds its password
    .map((facts) => ({
      ...facts,
      secrets: undefined,
      signIn: facts.signIn && { user: facts.signIn.user },
      installed: facts.id === 'gitea' ? { port: facts.port, version: '1.22.0', hasSignIn: false, tlsPort: 30443 } : null,
    }))
    .sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()))

export function createMockCatalog(currentUser: () => User | null, mockPassword: string): Part {
  const state: Catalog = { apps: shipped(), job: null }
  const admin = () => {
    if (!currentUser()?.admin) throw new ApiError('admin')
  }
  const apply = (change: AppChange) => {
    const found = state.apps.find((a) => a.id === change.id)
    const taken = (port: number) => state.apps.some((a) => a.installed?.port === port)
    const ok =
      found !== undefined &&
      (change.what === 'install'
        ? !found.installed && Number.isInteger(change.port) && change.port >= 1024 && change.port <= 65535 && !taken(change.port)
        : found.installed !== null)
    if (!ok) throw new ApiError('bad_request')
    if (change.what === 'install') found.installed = { port: change.port, version: found.version, hasSignIn: found.signIn !== undefined }
    else if (change.what === 'update') found.installed = { ...found.installed!, version: found.version }
    else found.installed = null
    state.job = { state: 'done', output: [`kura-apps ${change.what} ${change.id}`, 'Done.'] }
  }
  return {
    async catalog() {
      admin()
      return structuredClone(state)
    },
    async changeApp(change) {
      admin()
      apply(change)
    },
    async appSignIn(id, current) {
      admin()
      const found = state.apps.find((a) => a.id === id)
      if (!found?.signIn || !found.installed?.hasSignIn) throw new ApiError('not_found')
      if (current !== mockPassword) throw new ApiError('bad_request')
      return { user: found.signIn.user, password: MOCK_APP_PASSWORD }
    },
  }
}
