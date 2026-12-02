import { screen, within } from '@testing-library/react'
import { ApiError, type Api, type User } from '../../api'
import { createMockApi, MOCK_PASSWORD } from '../../api/mock'
import { CHRIS, renderWithTheme } from '../../test/render'
import { ActivityMonitor } from './ActivityMonitor'

const GUEST: User = { name: 'guest', uid: 1001, admin: false }

async function show(over: Partial<Api> = {}, user: User = CHRIS, lang: 'en' | 'fr' = 'en') {
  const mock = createMockApi()
  await mock.login(CHRIS.name, MOCK_PASSWORD)
  const api: Api = { ...mock, ...over }
  renderWithTheme(<ActivityMonitor view="Health" setView={() => {}} compact={false} minimized={false} />, { api, user, lang })
  return api
}

/** The table's lines as reading → [value, verdict], once a line reads `settled`. */
async function lines(settled: string, name = 'Health'): Promise<Record<string, string[]>> {
  const table = await screen.findByRole('table', { name })
  await within(table).findAllByText(settled)
  return Object.fromEntries(Array.from(table.querySelectorAll('tbody tr')).map((row) => {
    const [reading, ...rest] = Array.from(row.querySelectorAll('td')).map((cell) => cell.textContent ?? '')
    return [reading, rest]
  }))
}

describe('Activity Monitor › Health', () => {
  it('gives every reading a verdict', async () => {
    const api = await show({ journal: vi.fn(createMockApi().journal) })
    const got = await lines('Media errors: 136')
    expect(got.Services).toEqual(['6 of 7 running', 'Fine'])
    expect(got.Restarts).toEqual(['unattended-upgrades × 2', 'Watch'])
    expect(got['Storage · /srv'][1]).toBe('Fine')
    expect(got.Temperature).toEqual(['coretemp Package id 0 · 47.0 °C', 'Fine'])
    expect(got['Drive · Example SSD 500GB']).toEqual(['Own check passed', 'Fine'])
    expect(got['Drive · Samsung SSD 980 PRO 250GB']).toEqual(['Media errors: 136', 'Watch'])
    expect(api.journal).toHaveBeenCalledWith({ kernel: true, hours: 24, priority: 3, lines: 100 })
  })

  it('counts the kernel’s errors of the last day', async () => {
    const mock = createMockApi()
    await mock.login(CHRIS.name, MOCK_PASSWORD)
    await show({ journal: mock.journal })
    expect((await lines('1'))['Kernel errors, last 24 hours']).toEqual(['1', 'Watch'])
  })

  it('asks nothing for a user who is not an administrator', async () => {
    const drives = vi.fn(async () => [])
    const journal = vi.fn(async () => ({ entries: [], cursor: null }))
    await show({ drives, journal }, GUEST)
    const got = await lines('6 of 7 running')
    expect(got.Drives).toEqual(['For administrators', '—'])
    expect(got['Kernel errors, last 24 hours']).toEqual(['For administrators', '—'])
    expect(drives).not.toHaveBeenCalled()
    expect(journal).not.toHaveBeenCalled()
  })

  it('says when the server cannot read the drives or the journal', async () => {
    const down = async () => { throw new ApiError('unavailable') }
    await show({ drives: down, journal: down })
    const got = await lines('Not available')
    expect(got.Drives).toEqual(['Not available', '—'])
  })

  it('speaks the desktop’s language', async () => {
    await show({}, CHRIS, 'fr')
    const got = await lines('6 sur 7 en marche', 'Santé')
    expect(got['Redémarrages']).toEqual(['unattended-upgrades × 2', 'À surveiller'])
  })
})
