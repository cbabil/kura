import { ApiError } from './types'
import { createMockApi, MOCK_PASSWORD } from './mock'

describe('the mock drives', () => {
  it('are for administrators who are signed in', async () => {
    const api = createMockApi()
    await expect(api.drives()).rejects.toEqual(new ApiError('signed_out'))
    await api.login('guest', MOCK_PASSWORD)
    await expect(api.drives()).rejects.toEqual(new ApiError('admin'))
    await api.login('chris', MOCK_PASSWORD)
    const drives = await api.drives()
    expect(drives.map((d) => [d.name, d.attention])).toEqual([['sda', []], ['nvme0', ['media_errors']]])
  })
})
