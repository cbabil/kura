import { screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { ApiError, type Api, type User } from '../../api'
import { createMockApi, MOCK_PASSWORD } from '../../api/mock'
import { CHRIS, renderWithTheme } from '../../test/render'
import { Catalog } from './Catalog'

const GUEST: User = { name: 'guest', uid: 1002, admin: false }

async function show(change: (api: Api) => Partial<Api> = () => ({}), user = CHRIS, lang: 'en' | 'fr' = 'en') {
  const mock = createMockApi()
  await mock.login(user.name, MOCK_PASSWORD)
  const api = { ...mock, ...change(mock) }
  renderWithTheme(<Catalog view="" setView={() => {}} compact={false} minimized={false} />, { api, user, lang })
  return api
}

const card = (name: string) => screen.findByRole('listitem', { name })

describe('App Catalog', () => {
  it('shows what Kura ships and what is installed', async () => {
    const api = await show()
    const { apps } = await api.catalog()
    const version = (id: string) => apps.find((a) => a.id === id)!.version
    const jellyfin = await card('Jellyfin')
    expect(jellyfin).toHaveTextContent(`Version ${version('jellyfin')}`)
    expect(jellyfin).toHaveTextContent('Not installed')
    expect(jellyfin).toHaveTextContent('Your films, shows and music')
    expect(within(screen.getByRole('list', { name: 'Apps' })).getAllByRole('listitem')).toHaveLength(apps.length)
    const gitea = await card('Gitea')
    expect(gitea).toHaveTextContent('Installed, on port 3003')
    expect(gitea).toHaveTextContent(`Version 1.22.0 is installed; ${version('gitea')} is ready.`)
    expect(within(gitea).getByRole('link', { name: 'Open' })).toHaveAttribute('href', 'https://localhost:30443')
    expect(within(jellyfin).queryByRole('link', { name: 'Open' })).toBeNull()
  })

  it('says what kind of app each is and what it needs, installed apps first', async () => {
    await show()
    const jellyfin = await card('Jellyfin')
    expect(jellyfin).toHaveTextContent('Media')
    expect(jellyfin).toHaveTextContent('Needs 2 GB of memory')
    expect(within(screen.getByRole('list', { name: 'Apps' })).getAllByRole('listitem')[0]).toHaveAccessibleName('Gitea')
  })

  it('warns when the server has less memory than an app needs', async () => {
    await show((mock) => ({ system: async () => ({ ...(await mock.system()), memTotal: 1024 ** 3 }) }))
    expect(await card('Jellyfin')).toHaveTextContent('Needs 2 GB of memory; this server has 1 GB.')
    expect(await card('Syncthing')).toHaveTextContent('Needs 256 MB of memory')
    expect(await card('Syncthing')).not.toHaveTextContent('this server has')
  })

  it('finds apps by name or kind', async () => {
    await show()
    await card('Jellyfin')
    const list = () => within(screen.getByRole('list', { name: 'Apps' })).getAllByRole('listitem').map((el) => el.getAttribute('aria-label'))
    await userEvent.type(screen.getByRole('searchbox', { name: 'Search apps' }), 'jelly')
    expect(list()).toEqual(['Jellyfin'])
    await userEvent.clear(screen.getByRole('searchbox', { name: 'Search apps' }))
    const kinds = screen.getByRole('group', { name: 'Kind of app' })
    await userEvent.click(within(kinds).getByRole('button', { name: 'Network' }))
    expect(list()).toEqual(['AdGuard Home'])
    expect(within(kinds).getByRole('button', { name: 'Network' })).toHaveAttribute('aria-pressed', 'true')
    await userEvent.click(within(kinds).getByRole('button', { name: 'Installed' }))
    expect(list()).toEqual(['Gitea'])
    await userEvent.type(screen.getByRole('searchbox', { name: 'Search apps' }), 'zzz')
    expect(screen.getByText('No app matches.')).toBeInTheDocument()
    await userEvent.clear(screen.getByRole('searchbox', { name: 'Search apps' }))
    await userEvent.click(within(kinds).getByRole('button', { name: 'All' }))
    expect(list().length).toBeGreaterThan(5)
  })

  it('installs on the port chosen and shows what the job wrote', async () => {
    const api = await show((mock) => ({ changeApp: vi.fn(mock.changeApp) }))
    await userEvent.click(within(await card('AdGuard Home')).getByRole('button', { name: 'Install…' }))
    const ask = screen.getByRole('dialog', { name: 'Install AdGuard Home' })
    expect(ask).toHaveTextContent('It also uses port 53, which cannot be changed.')
    const port = within(ask).getByLabelText('Port')
    expect(port).toHaveValue('3000')
    await userEvent.clear(port)
    await userEvent.type(port, '80')
    expect(within(ask).getByRole('button', { name: 'Install' })).toBeDisabled()
    await userEvent.clear(port)
    await userEvent.type(port, '3100')
    await userEvent.click(within(ask).getByRole('button', { name: 'Install' }))
    expect(api.changeApp).toHaveBeenCalledWith({ what: 'install', id: 'adguard-home', port: 3100 })
    expect(await within(await card('AdGuard Home')).findByText('Installed, on port 3100')).toBeInTheDocument()
    expect(await screen.findByText('kura-apps install adguard-home')).toBeInTheDocument()
    expect(screen.getByText('Done.', { selector: '[role=status]' })).toBeInTheDocument()
  })

  it('updates, and removes after asking whether the data goes too', async () => {
    const api = await show((mock) => ({ changeApp: vi.fn(mock.changeApp) }))
    const gitea = await card('Gitea')
    await userEvent.click(within(gitea).getByRole('button', { name: 'Update' }))
    expect(api.changeApp).toHaveBeenLastCalledWith({ what: 'update', id: 'gitea' })
    await vi.waitFor(() => expect(gitea).not.toHaveTextContent('is ready'))
    expect(within(gitea).queryByRole('button', { name: 'Update' })).toBeNull()

    await userEvent.click(within(gitea).getByRole('button', { name: 'Remove…' }))
    const sure = screen.getByRole('dialog', { name: 'Remove Gitea?' })
    expect(sure).toHaveTextContent('/srv/apps/gitea/data')
    await userEvent.click(within(sure).getByRole('checkbox', { name: 'Also delete its data' }))
    await userEvent.click(within(sure).getByRole('button', { name: 'Remove' }))
    expect(api.changeApp).toHaveBeenLastCalledWith({ what: 'remove', id: 'gitea', data: true })
    expect(await within(gitea).findByText('Not installed')).toBeInTheDocument()
  })

  it('says when the server does not start a job, and while one runs nothing else can be started', async () => {
    let running = false
    await show((mock) => ({
      changeApp: () => Promise.reject(new ApiError('busy')),
      catalog: async () => ({ ...(await mock.catalog()), job: running ? { state: 'running', output: ['Pulling'] } : { state: 'failed', output: ['no space left'] } }),
    }))
    expect(await screen.findByText('It did not finish. The lines below say why.')).toBeInTheDocument()
    expect(screen.getByText('no space left')).toBeInTheDocument()
    await userEvent.click(within(await card('Gitea')).getByRole('button', { name: 'Update' }))
    expect(await screen.findByText(/The server did not start it/)).toBeInTheDocument()
    running = true
    await userEvent.click(within(await card('Gitea')).getByRole('button', { name: 'Update' }))
    expect(await screen.findByRole('progressbar', { name: 'Working…' })).toBeInTheDocument()
    await vi.waitFor(() => expect(within(screen.getByRole('listitem', { name: 'Gitea' })).getByRole('button', { name: 'Update' })).toBeDisabled())
  })

  it('shows the first sign-in Kura made for an app, after the administrator gives their own password', async () => {
    const api = await show((mock) => ({ appSignIn: vi.fn(mock.appSignIn) }))
    const writeText = vi.fn(() => Promise.resolve())
    Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true })
    const grafana = await card('Grafana')
    // Not installed yet: nothing to show, and Kura will make its password, so no published one to warn of
    expect(within(grafana).queryByRole('button', { name: 'First sign-in…' })).toBeNull()
    expect(grafana).not.toHaveTextContent('admin / admin')
    await userEvent.click(within(grafana).getByRole('button', { name: 'Install…' }))
    await userEvent.click(within(screen.getByRole('dialog', { name: 'Install Grafana' })).getByRole('button', { name: 'Install' }))
    await userEvent.click(await within(await card('Grafana')).findByRole('button', { name: 'First sign-in…' }))
    const ask = screen.getByRole('dialog', { name: 'First sign-in for Grafana' })
    expect(within(ask).getByRole('button', { name: 'Show' })).toBeDisabled()
    await userEvent.type(within(ask).getByLabelText('Your password'), 'not it')
    await userEvent.click(within(ask).getByRole('button', { name: 'Show' }))
    expect(await within(ask).findByText('That password is not right.')).toBeInTheDocument()
    await userEvent.clear(within(ask).getByLabelText('Your password'))
    await userEvent.type(within(ask).getByLabelText('Your password'), MOCK_PASSWORD)
    await userEvent.click(within(ask).getByRole('button', { name: 'Show' }))
    expect(api.appSignIn).toHaveBeenLastCalledWith('grafana', MOCK_PASSWORD)
    const shown = await within(ask).findByText('development-only-0000')
    // Text, not a field: a browser's password manager has nothing to save
    expect(shown.closest('input')).toBeNull()
    expect(ask).toHaveTextContent('admin')
    expect(within(ask).queryByLabelText('Your password')).toBeNull()
    await userEvent.click(within(ask).getByRole('button', { name: 'Copy password' }))
    expect(writeText).toHaveBeenCalledWith('development-only-0000')
    expect(await within(ask).findByRole('button', { name: 'Copied' })).toBeInTheDocument()
    await userEvent.click(within(ask).getByRole('button', { name: 'Close' }))
    await vi.waitFor(() => expect(screen.queryByText('development-only-0000')).toBeNull())
  })

  it('keeps the warning for an app that started with a published sign-in', async () => {
    await show((mock) => ({
      catalog: async () => {
        const seen = await mock.catalog()
        // Installed by an earlier Kura: its password is not one Kura made
        return { ...seen, apps: seen.apps.map((a) => (a.id === 'grafana' ? { ...a, installed: { port: 3010, version: a.version, hasSignIn: false } } : a)) }
      },
      appSignIn: () => Promise.reject(new ApiError('unavailable')),
    }))
    const grafana = await card('Grafana')
    expect(grafana).toHaveTextContent('It starts with the sign-in admin / admin: change that password at once.')
    expect(within(grafana).queryByRole('button', { name: 'First sign-in…' })).toBeNull()
    // An app Kura makes no password for says so whether installed or not
    expect(await card('Mealie')).toHaveTextContent('change that password at once')
  })

  it('says so when the sign-in cannot be read', async () => {
    await show((mock) => ({
      catalog: async () => {
        const seen = await mock.catalog()
        return { ...seen, apps: seen.apps.map((a) => (a.id === 'grafana' ? { ...a, installed: { port: 3010, version: a.version, hasSignIn: true } } : a)) }
      },
      appSignIn: () => Promise.reject(new ApiError('unavailable')),
    }))
    await userEvent.click(within(await card('Grafana')).getByRole('button', { name: 'First sign-in…' }))
    const ask = screen.getByRole('dialog', { name: 'First sign-in for Grafana' })
    await userEvent.type(within(ask).getByLabelText('Your password'), 'any')
    await userEvent.click(within(ask).getByRole('button', { name: 'Show' }))
    expect(await within(ask).findByText('The sign-in could not be read.')).toBeInTheDocument()
    await userEvent.click(within(ask).getByRole('button', { name: 'Cancel' }))
    expect(screen.queryByRole('dialog')).toBeNull()
  })

  it('is for administrators, says when it cannot be read, and speaks French', async () => {
    await show(() => ({}), GUEST)
    expect(await screen.findByText('Apps are installed by administrators.')).toBeInTheDocument()
    await show(() => ({ catalog: () => Promise.reject(new ApiError('unavailable')) }), CHRIS, 'fr')
    expect(await screen.findByText("Le serveur n'a pas pu montrer son catalogue.")).toBeInTheDocument()
  })
})
