/**
 * Drive health (ADR-039), as kura-desktop-core/src/drives.rs sends it: what
 * each drive reports about itself (SMART), read by the helper with smartctl.
 * Keep both sides in step.
 */

export type DriveKind = 'nvme' | 'sata' | 'other'

/** Why a drive needs its owner's attention; the server decides. */
export type DriveAttention = 'failed' | 'critical_warning' | 'spare_low' | 'media_errors'

/** One drive. A figure the drive does not report is null, never zero. */
export interface Drive {
  /** The device's name, such as "nvme0" or "sda". */
  name: string
  /** "" when the drive did not say. */
  model: string
  kind: DriveKind
  /** Bytes. */
  size: number | null
  /** The drive's own overall check. */
  passed: boolean | null
  /** Life used, in percent; NVMe drives count past 100. */
  wearPercent: number | null
  sparePercent: number | null
  /** The spare space under which the drive itself warns. */
  spareThreshold: number | null
  tempC: number | null
  powerOnHours: number | null
  unsafeShutdowns: number | null
  mediaErrors: number | null
  /** Empty for a drive that is well, or that says nothing. */
  attention: DriveAttention[]
}
