import { screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import type { Api, Container } from '../api'
import { createMockApi, MOCK_PASSWORD } from '../api/mock'
import { CHRIS, renderWithTheme } from '../test/render'
import { StatusPanel } from './StatusPanel'

const container = (name: string, state: string): Container =>
  ({ id: name, name, image: 'x', state, status: '', created: 0, project: null, service: null, ports: [] })

async function show(change: (api: Api) => Partial<Api> = () => ({}), lang: 'en' | 'fr' = 'en') {
  const mock = createMockApi()
  await mock.login(CHRIS.name, MOCK_PASSWORD)
  const onOpen = vi.fn()
  const onClose = vi.fn()
  renderWithTheme(
    <>
      <button data-status-toggle>toggle</button>
      <button>elsewhere</button>
      <StatusPanel open onOpen={onOpen} onClose={onClose} />
    </>,
    { api: { ...mock, ...change(mock) }, user: CHRIS, lang },
  )
  const panel = await screen.findByRole('region', { name: lang === 'fr' ? 'État du serveur' : 'Server status' })
  const name = lang === 'fr' ? "Ouvrir le Moniteur d'activité" : 'Open Activity Monitor'
  return { onOpen, onClose, panel, button: within(panel).getByRole('button', { name }) }
}

const row = (panel: HTMLElement, label: string) => within(panel).getAllByText(label)[0].parentElement as HTMLElement

describe('the status panel', () => {
  it('shows the device at a glance, and opens Activity Monitor', async () => {
    const { panel, button, onOpen } = await show((mock) => ({
      containers: async () => [container('a', 'running'), container('b', 'running'), container('c', 'exited')],
      updates: async () => ({ ...(await mock.updates()), available: null }),
    }))
    expect(panel).toHaveTextContent('Server status')
    expect(await within(panel).findByText('2 running, 1 stopped')).toBeInTheDocument()
    await vi.waitFor(() => expect(row(panel, 'CPU')).toHaveTextContent(/\d+%/))
    expect(row(panel, 'Memory')).toHaveTextContent(/\d+%/)
    expect(row(panel, 'Storage')).toHaveTextContent(/\d+%/)
    expect(row(panel, 'Services')).toHaveTextContent('All running')
    expect(await within(panel).findByText('Up to date')).toBeInTheDocument()
    // the mock server has run 3 days and 4 hours
    expect(row(panel, 'Uptime')).toHaveTextContent('3 days 4 hr')
    expect(within(panel).queryByText('Running since')).toBeNull()
    expect(within(panel).getByRole('meter', { name: 'CPU' })).toBeInTheDocument()
    await userEvent.click(button)
    expect(onOpen).toHaveBeenCalledTimes(1)
  })

  it('says when an update waits', async () => {
    const first = await show()
    expect(await within(first.panel).findByText('Kura 0.6.2 is ready')).toBeInTheDocument()
  })

  it('puts a needed restart before an update', async () => {
    const { panel } = await show((mock) => ({ updates: async () => ({ ...(await mock.updates()), restartRequired: true }) }))
    expect(await within(panel).findByText('Restart needed')).toBeInTheDocument()
  })

  it('counts the services that failed, and leaves out what the device cannot say', async () => {
    const { panel } = await show((mock) => ({
      containers: () => Promise.reject(new Error('no docker')),
      stats(onMessage) {
        return mock.stats((m) => {
          if (m.type !== 'snapshot') return onMessage(m)
          const history = { ...m.history, '1h': m.history['1h'].map((s) => ({ ...s, tempC: null })) }
          onMessage({ ...m, history, units: m.units.map((u, i) => (i < 2 ? { ...u, state: 'failed' as const } : u)) })
        })
      },
    }))
    expect(await within(panel).findByText('2 failed')).toBeInTheDocument()
    expect(within(panel).queryByText('Temperature')).toBeNull()
    expect(within(panel).queryByText('Containers')).toBeNull()
  })

  it('is not there until it is asked for', () => {
    renderWithTheme(<StatusPanel open={false} onOpen={vi.fn()} onClose={vi.fn()} />, { api: createMockApi(), user: CHRIS })
    expect(screen.queryByRole('region', { name: 'Server status' })).toBeNull()
  })

  it('closes on Escape and on a click elsewhere, not on its own button in the menu bar', async () => {
    const { onClose, panel } = await show()
    await userEvent.click(screen.getByRole('button', { name: 'toggle' }))
    await userEvent.click(within(panel).getByText('Services'))
    expect(onClose).not.toHaveBeenCalled()
    await userEvent.click(screen.getByRole('button', { name: 'elsewhere' }))
    expect(onClose).toHaveBeenCalledTimes(1)
    await userEvent.keyboard('{Escape}')
    expect(onClose).toHaveBeenCalledTimes(2)
  })

  it('speaks French', async () => {
    const { panel } = await show(() => ({}), 'fr')
    expect(panel).toHaveTextContent('État du serveur')
  })
})
