import { screen } from '@testing-library/react'
import { ApiError, type Api, type User } from '../../api'
import { createMockApi, MOCK_PASSWORD } from '../../api/mock'
import { CHRIS, renderWithTheme } from '../../test/render'
import { Settings } from './Settings'

const GUEST: User = { name: 'guest', uid: 1002, admin: false }

async function show(view: string, change: (api: Api) => Partial<Api> = () => ({}), user = CHRIS, lang: 'en' | 'fr' = 'en') {
  const mock = createMockApi()
  await mock.login(user.name, MOCK_PASSWORD)
  const api = { ...mock, ...change(mock) }
  renderWithTheme(<Settings view={view} setView={() => {}} compact={false} minimized={false} />, { api, user, lang })
  return api
}

describe("Settings › General: Kura's certificate", () => {
  it('offers the certificate to everyone, with the fingerprint to check it by', async () => {
    await show('General', undefined, GUEST)
    const link = await screen.findByRole('link', { name: 'Set up this device' })
    expect(link).toHaveAttribute('href', '/trust')
    expect(screen.getByText(/open there without a warning/)).toBeInTheDocument()
    expect(screen.getByText('SHA-256 fingerprint')).toBeInTheDocument()
    expect(screen.getByText(/^5F:1C:/)).toBeInTheDocument()
  })

  it('says nothing on a server that has no authority yet', async () => {
    await show('General', () => ({ authority: () => Promise.reject(new ApiError('not_found')) }))
    await screen.findByLabelText('Server name')
    expect(screen.queryByRole('link', { name: 'Set up this device' })).toBeNull()
  })

  it('is offered in French too', async () => {
    await show('General', undefined, CHRIS, 'fr')
    expect(await screen.findByRole('link', { name: 'Configurer cet appareil' })).toBeInTheDocument()
  })
})
