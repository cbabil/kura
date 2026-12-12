import { detect, DEVICES, FILES, STEPS } from './devices'

const AGENTS: [string, string, number, string | null][] = [
  ['an iPhone', 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1', 5, 'ios'],
  ['an iPad that says it is a Mac', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15', 5, 'ios'],
  ['Firefox on an iPhone, which uses the phone\'s certificates', 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) FxiOS/130.0 Mobile/15E148 Safari/605.1.15', 5, 'ios'],
  ['Safari on a Mac', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15', 0, 'mac'],
  ['Chrome on a Mac', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36', 0, 'mac'],
  ['Chrome on Android', 'Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36', 5, 'android'],
  ['Edge on Windows', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36 Edg/130.0.0.0', 0, 'windows'],
  ['Firefox on Windows, which keeps its own certificates', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:130.0) Gecko/20100101 Firefox/130.0', 0, 'firefox'],
  ['Firefox on a Mac', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:130.0) Gecko/20100101 Firefox/130.0', 0, 'firefox'],
  ['Chrome on Linux', 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36', 0, 'linux'],
  ['a Chromebook', 'Mozilla/5.0 (X11; CrOS x86_64 14541.0.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36', 0, 'linux'],
  ['something it does not know', 'curl/8.7.1', 0, null],
  ['nothing at all', '', 0, null],
]

describe('the device a browser runs on', () => {
  it.each(AGENTS)('knows %s', (_name, agent, touch, device) => {
    expect(detect(agent, touch)).toBe(device)
  })

  it('gives an iPhone a profile, and every other device the certificate', () => {
    expect(FILES.ios).toBe('/kura.mobileconfig')
    for (const d of DEVICES.filter((d) => d !== 'ios')) expect(FILES[d]).toBe('/ca.crt')
  })

  it('has a few steps for every device', () => {
    for (const d of DEVICES) expect(STEPS[d]).toBeGreaterThanOrEqual(3)
    for (const d of DEVICES) expect(STEPS[d]).toBeLessThanOrEqual(5)
  })
})
