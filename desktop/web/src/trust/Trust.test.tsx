import { screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { ApiError, type Api } from '../api'
import { createMockApi } from '../api/mock'
import { renderWithTheme } from '../test/render'
import type { Device } from './devices'
import { Trust } from './Trust'

function show(device: Device | null, { host = 'kura-nuc.local', change = {}, lang = 'en' as 'en' | 'fr' }: { host?: string; change?: Partial<Api>; lang?: 'en' | 'fr' } = {}) {
  // Nobody is signed in: the page is for a device that does not trust Kura yet
  // ...so everything but the fingerprint is refused, as the server refuses it
  const refused = () => Promise.reject(new ApiError('signed_out'))
  renderWithTheme(<Trust api={{ ...createMockApi(), system: refused, ...change }} device={device} host={host} />, { lang })
}

describe('the page that tells a device how to trust Kura', () => {
  it('shows an iPhone its steps and the profile, with the fingerprint to compare', async () => {
    show('ios')
    expect(screen.getByRole('heading', { name: 'Trust Kura on this device' })).toBeInTheDocument()
    expect(await screen.findByRole('link', { name: 'Download the profile' })).toHaveAttribute('href', '/kura.mobileconfig')
    expect(within(screen.getByRole('list', { name: 'iPhone or iPad' })).getAllByRole('listitem')).toHaveLength(5)
    expect(screen.getByText(/Certificate Trust Settings/)).toBeInTheDocument()
    expect(screen.getByText(/^5F:1C:/)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'iPhone or iPad' })).toHaveAttribute('aria-pressed', 'true')
  })

  it('shows the steps of another device when asked', async () => {
    show('ios')
    await userEvent.click(await screen.findByRole('button', { name: 'Windows' }))
    expect(await screen.findByRole('link', { name: 'Download the certificate' })).toHaveAttribute('href', '/ca.crt')
    expect(within(screen.getByRole('list', { name: 'Windows' })).getAllByRole('listitem')).toHaveLength(4)
    expect(screen.getByText(/Trusted Root Certification Authorities/)).toBeInTheDocument()
    expect(screen.queryByRole('link', { name: 'Download the profile' })).toBeNull()
  })

  it('asks which device it is when it cannot tell', async () => {
    show(null)
    expect(await screen.findByText('Choose your device to see the steps.')).toBeInTheDocument()
    expect(screen.queryByRole('link', { name: /^Download/ })).toBeNull()
    for (const name of ['iPhone or iPad', 'Mac', 'Android', 'Windows', 'Firefox', 'Linux']) {
      expect(screen.getByRole('button', { name })).toHaveAttribute('aria-pressed', 'false')
    }
  })

  it('says to use the name when Kura was opened by its address, which the certificate does not cover', async () => {
    show('mac', { host: '192.168.1.20' })
    expect(await screen.findByRole('link', { name: 'https://kura-nuc.local/trust' })).toHaveAttribute('href', 'https://kura-nuc.local/trust')
    expect(screen.getByText(/not for an address/)).toBeInTheDocument()
  })

  it('says nothing about the address when Kura was opened by its name', async () => {
    show('mac')
    await screen.findByRole('link', { name: 'Download the certificate' })
    expect(screen.queryByText(/not for an address/)).toBeNull()
  })

  it('says so on a server that has no certificate of its own', async () => {
    show('mac', { change: { authority: () => Promise.reject(new ApiError('not_found')) } })
    expect(await screen.findByText('This server has no certificate of its own yet.')).toBeInTheDocument()
    expect(screen.queryByRole('link', { name: /^Download/ })).toBeNull()
  })

  it('leads back to the sign-in page', () => {
    show('mac')
    expect(screen.getByRole('link', { name: 'Back to sign-in' })).toHaveAttribute('href', '/')
  })

  it('is written in French too', async () => {
    show('mac', { lang: 'fr' })
    expect(screen.getByRole('heading', { name: 'Faire confiance à Kura sur cet appareil' })).toBeInTheDocument()
    expect(await screen.findByRole('link', { name: 'Télécharger le certificat' })).toBeInTheDocument()
  })
})
