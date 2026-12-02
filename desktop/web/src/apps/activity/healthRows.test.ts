import type { Drive, Sample, Unit } from '../../api'
import { MOCK_DRIVES } from '../../api/mockDrives'
import { makeI18n } from '../../i18n'
import { emptyStats, type Stats } from '../../shell/useStats'
import { healthRows, type Asked, type HealthRow } from './healthRows'

const GB = 1024 ** 3
const i18n = makeI18n('en')

const sample = (over: Partial<Sample> = {}): Sample => ({
  t: 0, cpu: 5, memUsed: 4 * GB, memCache: 2 * GB, memTotal: 16 * GB, netRx: 0, netTx: 0, tempC: 40,
  disks: [{ mount: '/', used: 6 * GB, size: 20 * GB }], ...over,
})
const unit = (name: string, over: Partial<Unit> = {}): Unit => ({ name: `${name}.service`, state: 'active', mem: 1, since: 0, restarts: 0, ...over })
const ready = <T,>(value: T): Asked<T> => ({ state: 'ready', value })

function rows(stats: Partial<Stats> = {}, drives: Asked<Drive[]> = ready([]), kernel: Asked<number> = ready(0)): Record<string, HealthRow> {
  const all = healthRows({ stats: { ...emptyStats, latest: sample(), units: [unit('ssh')], ...stats }, drives, kernelErrors: kernel }, i18n)
  return Object.fromEntries(all.map((row) => [row.key, row]))
}

describe('healthRows', () => {
  it('finds a well machine fine on every line', () => {
    const well = rows({ sensors: [{ name: 'cpu', tempC: 41.5 }, { name: 'nvme', tempC: 33 }] }, ready([MOCK_DRIVES[0]]))
    expect(Object.values(well).map((row) => [row.label, row.value, row.verdict])).toEqual([
      ['Services', '1 of 1 running', 'fine'],
      ['Restarts', 'None', 'fine'],
      ['Memory', '25% · 4 GB of 16 GB', 'fine'],
      ['Storage · /', '30% · 6 GB of 20 GB', 'fine'],
      ['Temperature', 'cpu · 41.5 °C', 'fine'],
      ['Drive · Example SSD 500GB', 'Own check passed', 'fine'],
      ['Kernel errors, last 24 hours', '0', 'fine'],
    ])
  })

  it('names the services that failed or restarted', () => {
    const got = rows({ units: [unit('ssh'), unit('docker', { state: 'failed' }), unit('kura-desktopd', { restarts: 2 }), unit('cron', { state: 'inactive' })] })
    expect([got.services.value, got.services.verdict]).toEqual(['Failed: docker', 'act'])
    expect([got.restarts.value, got.restarts.verdict]).toEqual(['kura-desktopd × 2', 'watch'])
  })

  it('does not judge what it was not told', () => {
    const blind = rows({ latest: null, units: [], sensors: [] })
    expect(Object.keys(blind)).toEqual(['services', 'restarts', 'memory', 'temperature', 'drives', 'kernel'])
    expect(['services', 'restarts', 'memory', 'temperature'].map((key) => [blind[key].value, blind[key].verdict]))
      .toEqual(Array(4).fill(['—', 'unknown']))
    const old = rows({ units: [{ name: 'a.service', state: 'active', mem: null, since: null }] })
    expect(old.restarts.verdict).toBe('unknown')
  })

  it.each([
    [89, 'fine'], [90, 'watch'], [100, 'watch'],
  ])('memory at %i%% is %s', (percent, verdict) => {
    expect(rows({ latest: sample({ memUsed: percent, memTotal: 100 }) }).memory.verdict).toBe(verdict)
  })

  it.each([
    [89, 'fine'], [90, 'watch'], [95, 'act'],
  ])('a volume %i%% full is %s', (percent, verdict) => {
    const got = rows({ latest: sample({ disks: [{ mount: '/', used: 1, size: 100 }, { mount: '/srv', used: percent, size: 100 }, { mount: '/none', used: 0, size: 0 }] }) })
    expect(got['disk:/srv'].verdict).toBe(verdict)
    expect(got['disk:/none'].verdict).toBe('fine')
  })

  it.each([
    [79.9, 'fine'], [80, 'watch'], [95, 'act'],
  ])('the hottest sensor at %f °C is %s', (tempC, verdict) => {
    const got = rows({ sensors: [{ name: 'cool', tempC: 30 }, { name: 'hot', tempC }] })
    expect(got.temperature.value).toBe(`hot · ${tempC.toFixed(1)} °C`)
    expect(got.temperature.verdict).toBe(verdict)
  })

  it('reads each drive: watch what wears, act on what fails', () => {
    const [well, worn] = MOCK_DRIVES
    const got = rows({}, ready([
      worn,
      { ...well, name: 'sdb', model: '', sparePercent: 4, attention: ['spare_low'] },
      { ...well, name: 'sdc', passed: false, attention: ['failed', 'media_errors'] },
      { ...well, name: 'sdd', attention: ['critical_warning'] },
      { ...well, name: 'sdf', attention: ['later' as never] },
      { ...well, name: 'sde', passed: null },
    ]))
    expect(['nvme0', 'sdb', 'sdc', 'sdd', 'sde', 'sdf'].map((name) => [got[`drive:${name}`].label, got[`drive:${name}`].value, got[`drive:${name}`].verdict])).toEqual([
      ['Drive · Samsung SSD 980 PRO 250GB', 'Media errors: 136', 'watch'],
      ['Drive · sdb', 'Spare: 4%', 'watch'],
      ['Drive · Example SSD 500GB', 'Own check failed, Media errors: 0', 'act'],
      ['Drive · Example SSD 500GB', 'The drive reports a critical warning.', 'watch'],
      ['Drive · Example SSD 500GB', 'No health report', 'unknown'],
      ['Drive · Example SSD 500GB', 'later', 'watch'],
    ])
  })

  it('says why an administrator’s reading is missing', () => {
    const waiting = rows({}, { state: 'loading' }, { state: 'unavailable' })
    expect([waiting.drives.label, waiting.drives.value, waiting.drives.verdict]).toEqual(['Drives', 'Reading…', 'unknown'])
    expect([waiting.kernel.value, waiting.kernel.verdict]).toEqual(['Not available', 'unknown'])
    const guest = rows({}, { state: 'adminOnly' }, { state: 'adminOnly' })
    expect([guest.drives.value, guest.kernel.value]).toEqual(['For administrators', 'For administrators'])
    expect(rows({}, ready([])).drives.value).toBe('No drive here reports its health.')
  })

  it('counts kernel errors, and says when there are more than it asked for', () => {
    expect([rows({}, ready([]), ready(3)).kernel.value, rows({}, ready([]), ready(3)).kernel.verdict]).toEqual(['3', 'watch'])
    expect(rows({}, ready([]), ready(100)).kernel.value).toBe('100+')
  })
})
