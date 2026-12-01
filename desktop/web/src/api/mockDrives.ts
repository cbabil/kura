/**
 * The mock API's drives (see mock.ts): one that is well and one that passes
 * its own check with media errors, the figures of the drive ADR-039 began
 * with. Kept close to kura-desktopd's own development helper.
 */
import { ApiError, type Api, type Drive, type User } from './types'

const GB = 1000 ** 3

export const MOCK_DRIVES: Drive[] = [
  {
    name: 'sda', model: 'Example SSD 500GB', kind: 'sata', size: 500 * GB, passed: true, wearPercent: 9, sparePercent: null,
    spareThreshold: null, tempC: 29, powerOnHours: 12345, unsafeShutdowns: 7, mediaErrors: 0, attention: [],
  },
  {
    name: 'nvme0', model: 'Samsung SSD 980 PRO 250GB', kind: 'nvme', size: 250 * GB, passed: true, wearPercent: 2, sparePercent: 97,
    spareThreshold: 10, tempC: 33, powerOnHours: 6608, unsafeShutdowns: 101, mediaErrors: 136, attention: ['media_errors'],
  },
]

export function createMockDrives(user: () => User | null): Pick<Api, 'drives'> {
  return {
    async drives() {
      const who = user()
      if (!who) throw new ApiError('signed_out')
      if (!who.admin) throw new ApiError('admin')
      return MOCK_DRIVES
    },
  }
}
