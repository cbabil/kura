/** HTTPS for apps (ADR-045) in the App Catalog: the card's links and the ports Kura keeps. */
import { screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import type { Api } from '../../api'
import { createMockApi, MOCK_PASSWORD } from '../../api/mock'
import { CHRIS, renderWithTheme } from '../../test/render'
import { Catalog } from './Catalog'

/** The catalog with Gitea installed on port 3003, with that HTTPS port or none. */
async function show(tlsPort?: number, httpsOnly = false) {
  const mock = createMockApi()
  await mock.login(CHRIS.name, MOCK_PASSWORD)
  const api: Api = {
    ...mock,
    catalog: async () => {
      const seen = await mock.catalog()
      const gitea = { port: 3003, version: '1.22.0', hasSignIn: false, ...(tlsPort ? { tlsPort } : {}) }
      return { ...seen, apps: seen.apps.map((a) => (a.id === 'gitea' ? { ...a, ...(httpsOnly ? { httpsOnly } : {}), installed: gitea } : a)) }
    },
  }
  renderWithTheme(<Catalog view="" setView={() => {}} compact={false} minimized={false} />, { api, user: CHRIS, lang: 'en' })
}

describe('App Catalog over HTTPS', () => {
  it('opens an app over HTTPS when it has a port there, and keeps its own port beside it', async () => {
    await show(30444)
    const gitea = await screen.findByRole('listitem', { name: 'Gitea' })
    expect(within(gitea).getByRole('link', { name: 'Open' })).toHaveAttribute('href', 'https://localhost:30444')
    expect(within(gitea).getByRole('link', { name: 'Without HTTPS' })).toHaveAttribute('href', 'http://localhost:3003')
  })

  it('opens an app without one on its own port, with nothing beside it', async () => {
    await show()
    const gitea = await screen.findByRole('listitem', { name: 'Gitea' })
    expect(within(gitea).getByRole('link', { name: 'Open' })).toHaveAttribute('href', 'http://localhost:3003')
    expect(within(gitea).queryByRole('link', { name: 'Without HTTPS' })).toBeNull()
  })

  it('offers an app for HTTPS only no link to its own port, which the network cannot reach', async () => {
    await show(30444, true)
    const gitea = await screen.findByRole('listitem', { name: 'Gitea' })
    expect(within(gitea).getByRole('link', { name: 'Open' })).toHaveAttribute('href', 'https://localhost:30444')
    expect(within(gitea).queryByRole('link', { name: 'Without HTTPS' })).toBeNull()
  })

  it('cannot open an app for HTTPS only while the proxy does not answer it', async () => {
    await show(undefined, true)
    const gitea = await screen.findByRole('listitem', { name: 'Gitea' })
    expect(within(gitea).queryByRole('link', { name: 'Open' })).toBeNull()
    expect(within(gitea).getByRole('button', { name: 'Open' })).toBeDisabled()
  })

  it('does not take one of the ports kept for HTTPS as an app\'s own', async () => {
    await show()
    const jellyfin = await screen.findByRole('listitem', { name: 'Jellyfin' })
    await userEvent.click(within(jellyfin).getByRole('button', { name: 'Install…' }))
    const ask = await screen.findByRole('dialog')
    const port = within(ask).getByLabelText('Port')
    for (const [typed, taken] of [['30443', false], ['30542', false], ['30442', true], ['30543', true]] as const) {
      await userEvent.clear(port)
      await userEvent.type(port, typed)
      expect(port).toHaveAttribute('aria-invalid', taken ? 'false' : 'true')
    }
  })
})
