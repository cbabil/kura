import { screen, within } from '@testing-library/react'
import { ApiError, type Api, type Drive } from '../../api'
import { createMockApi, MOCK_PASSWORD } from '../../api/mock'
import { MOCK_DRIVES } from '../../api/mockDrives'
import { CHRIS, renderWithTheme } from '../../test/render'
import { Settings } from './Settings'

async function show(drives: () => Promise<Drive[]>, lang: 'en' | 'fr' = 'en') {
  const mock = createMockApi()
  await mock.login(CHRIS.name, MOCK_PASSWORD)
  const api: Api = { ...mock, drives: vi.fn(drives) }
  renderWithTheme(<Settings view="Storage" setView={() => {}} compact={false} minimized={false} />, { api, lang })
  return api
}

const UNKNOWN: Drive = {
  name: 'sdb', model: '', kind: 'other', size: null, passed: null, wearPercent: null, sparePercent: null, spareThreshold: null,
  tempC: null, powerOnHours: null, unsafeShutdowns: null, mediaErrors: null, attention: [],
}

describe('Settings › Storage › Drives', () => {
  it('shows each drive with what it reports, and marks the one that needs attention', async () => {
    await show(async () => MOCK_DRIVES)
    const worn = within(await screen.findByRole('group', { name: 'Samsung SSD 980 PRO 250GB' }))
    expect(worn.getByText('nvme0')).toBeInTheDocument()
    expect(worn.getByText('Own check passed')).toBeInTheDocument()
    const figures = Object.fromEntries(worn.getAllByRole('term').map((term) => [term.textContent, term.nextElementSibling?.textContent]))
    expect(figures).toEqual({
      Wear: '2%', Spare: '97%', Temperature: '33 °C', 'Powered on': '6608 h', 'Unsafe shutdowns': '101', 'Media errors': '136',
    })
    expect(worn.getByRole('alert')).toHaveTextContent('The drive failed to read or write some data. Keep a backup and plan to replace it.')

    const well = within(screen.getByRole('group', { name: 'Example SSD 500GB' }))
    expect(well.queryByRole('alert')).toBeNull()
    expect(well.getByText('Spare').nextElementSibling).toHaveTextContent('—')
  })

  it('names every reason, and a failed check loudest', async () => {
    const failing: Drive = { ...MOCK_DRIVES[1], passed: false, attention: ['failed', 'critical_warning', 'spare_low', 'media_errors'] }
    await show(async () => [failing])
    const drive = within(await screen.findByRole('group', { name: failing.model }))
    expect(drive.getByText('Own check failed')).toBeInTheDocument()
    const alert = drive.getByRole('alert')
    expect(alert).toHaveClass('MuiAlert-colorError')
    for (const text of [/own check failed\. Copy/, /critical warning/, /spare space is down/, /failed to read or write/]) {
      expect(alert).toHaveTextContent(text)
    }
  })

  it('lists a drive that says nothing by its name, without a mark', async () => {
    await show(async () => [UNKNOWN])
    const drive = within(await screen.findByRole('group', { name: 'sdb' }))
    expect(drive.getByText('No health report')).toBeInTheDocument()
    expect(drive.queryByRole('alert')).toBeNull()
    expect(drive.getByText('Wear').nextElementSibling).toHaveTextContent('—')
  })

  it('says when it is reading, when there is no drive and when the drives cannot be read', async () => {
    await show(() => new Promise(() => {}))
    expect(await screen.findByText('Reading the drives…')).toBeInTheDocument()
    await show(async () => [])
    expect(await screen.findByText('No drive here reports its health.')).toBeInTheDocument()
    await show(() => Promise.reject(new ApiError('unavailable')))
    expect(await screen.findByText('The drives cannot be read right now.')).toBeInTheDocument()
  })

  it('speaks French', async () => {
    await show(async () => MOCK_DRIVES, 'fr')
    const worn = within(await screen.findByRole('group', { name: 'Samsung SSD 980 PRO 250GB' }))
    expect(worn.getByText('Autotest réussi')).toBeInTheDocument()
    expect(worn.getByText('Erreurs de support')).toBeInTheDocument()
  })
})
