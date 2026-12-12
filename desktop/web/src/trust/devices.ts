/**
 * The devices the trust page (ADR-046) has steps for: which one a browser
 * runs on, the file each is given and how many steps each has.
 */

/** Firefox is one of them: it keeps its own certificates, whatever it runs on. */
export const DEVICES = ['ios', 'mac', 'android', 'windows', 'firefox', 'linux'] as const
export type Device = (typeof DEVICES)[number]

/** An iPhone installs a profile; every other device takes the certificate itself. */
export const FILES: Record<Device, string> = {
  ios: '/kura.mobileconfig',
  mac: '/ca.crt',
  android: '/ca.crt',
  windows: '/ca.crt',
  firefox: '/ca.crt',
  linux: '/ca.crt',
}

/** How many steps each has: the messages `trust.<device>.1` and up. */
export const STEPS: Record<Device, number> = { ios: 5, mac: 4, android: 4, windows: 4, firefox: 4, linux: 4 }

/**
 * The device a browser runs on, from what it says of itself; null when
 * that does not tell. An iPad says it is a Mac, but has a touch screen.
 * Every browser on an iPhone uses the phone's own certificates.
 */
export function detect(agent: string, touchPoints: number): Device | null {
  if (/iPhone|iPad|iPod/.test(agent)) return 'ios'
  if (/Macintosh/.test(agent) && touchPoints > 1) return 'ios'
  if (/Android/.test(agent)) return 'android'
  if (/Firefox\//.test(agent)) return 'firefox'
  if (/Windows/.test(agent)) return 'windows'
  if (/Macintosh/.test(agent)) return 'mac'
  if (/Linux|CrOS|X11/.test(agent)) return 'linux'
  return null
}

/** Whether a host is an address, which Kura's certificate does not cover: it names `<host>.local`. */
export function isAddress(host: string): boolean {
  return /^\d{1,3}(\.\d{1,3}){3}$/.test(host) || host.includes(':')
}
