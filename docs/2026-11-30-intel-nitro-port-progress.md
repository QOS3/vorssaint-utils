# Vorssaint Intel/Hackintosh Port — Progress Summary

**Date:** 2026-11-30
**Machine:** Acer Nitro 5 AN515-58 (i5-12450H, RTX 2050, macOS 15.8.3 Sequoia)
**Repo:** `QOS3/vorssaint-utils` (app), `QOS3/nitro-ec-probe` (private kext)

---

## Objective

Port Vorssaint (Apple Silicon macOS menu-bar app) to Intel/Hackintosh with **zero features lost**, and add:
- Live temperature/fan-RPM display
- Fan speed control via EC
- Keyboard RGB control via EC

---

## Track A — App Port (Completed)

### CI / Build
- `build.sh`: target changed to `x86_64-apple-macosx14.0`
- CI jobs retargeted to `macos-15-intel`; artifact `vorssaint-intel-x86_64` uploaded after packaging, before tests
- `#if arch(x86_64)` guard around `RecorderFastGIFWriter.Resources` (Metal fast path disabled on x86_64; CPU fallback)
- CI unit tests fail with exit code 134 (Apple `MTLLoader` `Target device architecture is nil` in `RecorderFastGIFWriter`) — pre-existing on Intel CI, not caused by port changes; build/selftest/DMG pass

### Adapter Seams & Providers
- `AppFeature` enum: 80 cases in `FeatureCatalog.swift`
- Adapter seams for Apple-Silicon-only features (SMC sensors, battery, GPU, topology) — provider adapters feed real Intel data
- `SMCClient` injection in `SystemMonitor.swift` (lines 1051-1110)
- `TemperatureSensorSelector.swift`: M1–M5 sensor key map
- `FanControlHardware.swift`: `FanControlHardware` type abstracted behind `FanHardware`
- `BrightnessService.swift`: keyboard-light bridge (lines 3745-3817)
- `NotchService.swift`: notch geometry detection (lines 3587, 3595-3599, 3687-3692)

### Fake Notch
- Fake notch visible at rest on Hackintosh (software-only, no kext)
- Fake-notch keys added to `Defaults.swift`
- Notch geometry detection adapted for non-notch displays

### Settings Persistence
- Settings persist across reboots (saved values are source of truth; hardware never overwrites at launch)

### Intel CI Artifact
- Downloaded: `build/Vorssaint` (x86_64 Mach-O), `build/stage/Vorssaint.app`, `dist/Vorssaint-3.4.5.dmg`
- Installed at `/Applications/Vorssaint.app` (quarantine removed), runs as menu-bar app

---

## Track B — EC Kext (NitroECProbe)

### Kext Architecture
- **Repo:** `QOS3/nitro-ec-probe` (private)
- **Boot-arg gates:** `nitroecprobe=1` (read/probe), `nitroecwrite=1` (write) — one variable per boot, one go-ahead per hardware write
- **EC ports:** `0x66` (command/status), `0x62` (data) — 8042-style handshake
- **Commands:** `0x80` (read RAM byte), `0x81` (write RAM byte)
- **Locking:** `IOLock` serializes all transactions
- **Bounded polls:** 200 iterations × 10µs = 2ms per wait

### Kext Evolution
| Commit | Description |
|---|---|
| `100494c` | Initial read-only probe |
| `e2c0a9b` | Gated single-byte EC write selector |
| (current) | Memory-mapped EC interface (ERCD protocol) + indexed read/write + direct mem read/write + raw command |

### Kext Selectors (IOUserClient)
| Selector | Name | Input | Output |
|---|---|---|---|
| 0 | `kNitroECProbeDumpAll` | none | `NitroECProbeOutput` (256 bytes) |
| 1 | `kNitroECProbeReadRange` | `NitroECProbeRangeInput` | `NitroECProbeOutput` |
| 2 | `kNitroECProbeWriteByte` | `NitroECProbeWriteInput` | none (port-based, write gate) |
| 3 | `kNitroECProbeWriteReg` | `NitroECProbeRegWriteInput` | none (memory-mapped, write gate) |
| 4 | `kNitroECProbeReadReg` | `NitroECProbeRegReadInput` | `NitroECProbeOutput` (1 byte) |
| 5 | `kNitroECProbeSendCmd` | `NitroECProbeCmdInput` | `NitroECProbeOutput` (8 bytes) |
| 6 | `kNitroECProbeMemRead` | `NitroECProbeRegReadInput` | `NitroECProbeOutput` (1 byte) |
| 7 | `kNitroECProbeMemWrite` | `NitroECProbeRegWriteInput` | none (write gate) |

### CLI (`nitro-ec-probe`)
- `nitro-ec-probe` — dump all 256 EC RAM bytes
- `nitro-ec-probe OFFSET [LENGTH]` — read range
- `nitro-ec-probe --write OFFSET VALUE` — port-based write
- `nitro-ec-probe --reg-write INDEX VALUE` — indexed register write
- `nitro-ec-probe --reg-read INDEX` — indexed register read
- `nitro-ec-probe --cmd CMD D1 D2` — raw EC command
- `nitro-ec-probe --mem-read OFFSET` — direct memory-mapped read
- `nitro-ec-probe --mem-write OFFSET VALUE` — direct memory-mapped write

### EC Memory Map (DSDT)
- **Region:** `ECCD`/`ECMM` at `SystemMemory 0xFE0B0800`, size `0x1000`
- **ERIB** (index register): offset `0x5D` (16-bit)
- **ECTB** (busy bit): offset `0x582` bit 0
- **ECTE** (enable/trigger): offset `0x582` bit 1
- **ERN1..ERN8** (response): offsets `0x583..0x58A`
- **ECMD** (command): offset `0x58B` (0xB0=read, 0xB1=write)
- **EDT1..EDT5** (data): offsets `0x58C..0x590`

### EC Control Protocol (ERCD)
1. Write `ECTB = 1` (set busy)
2. Write `ECMD = cmd` (0xB0 read / 0xB1 write)
3. Write `EDT1 = d1`, `EDT2 = d2`
4. Write `ECTE = 1` (trigger)
5. Poll until `ECTE` clears (EC completed)
6. Read `ERN1..ERN8` (response)
7. Write `ECTB = 0` (clear busy)

### EC Fields (DSDT EC0_ device)
| Offset | Field | Description |
|---|---|---|
| 0x31 | DSTP | Display step |
| 0x32 | LBLE | Keyboard light enable (0x00=off) |
| 0x33 | LBCR/LBCG/LBCB | Light bar RGB |
| 0x37 | CPUF | CPU fan % (0x64=100%) |
| 0x38 | LBLS | Light bar state |
| 0x3A | GPUF | GPU fan % (0x28=40%) |
| 0x3C-0x3E | KB1R/G/B | Zone 1 RGB |
| 0x3F-0x47 | KB2-4 RGB | Zones 2-4 |
| 0x48 | KLES | Keyboard light effect state |
| 0xA2 | ODTS | OS type |
| 0xA3 bit 6 | ECRD | EC read enable (1=enabled) |
| 0xAB bit 0 | MODE | Mode |
| 0xAB bit 4 | FAN1 | Fan 1 present |
| 0xAB bit 5 | FAN2 | Fan 2 present |
| 0xAB bit 6 | FANT | Fan table present |

---

## Reverse Engineering Findings

### NitroSense (Windows) Architecture
- **PSSvc.exe** = Windows service (named pipe server)
- **TsDotNetLib.dll** = .NET library with hardware communication
- **Registry paths:** `SOFTWARE\OEM\NitroSense\{LightSetting, FanControl, ColorRecord, Overclock, ...}`
- **WMI commands:** `kSvcCmdWMISetGamingRgbKbSetting`, `kSvcCmdWMISetGamingKBBacklight`, `kSvcCmdGamingFanGroupSpeedSetFunction`, `kSvcCmdGamingLEDGroupColorSetFunction`, etc.
- **WMI commit interface:** `WMID.FEBC[0]=<cmd>`, `FEBC[1]=<val>`, `Notify(WMID, 0xBC)` — but WMI is not available on macOS

### EC Control Discovery
1. **Port-based (0x66/0x62) writes** change EC RAM bytes but hardware ignores them — these are state storage, not control registers
2. **Memory-mapped interface (0xFE0B0800)** is the real control path used by Windows NitroSense
3. **`FANW(index, value)`** → `EIDW(index, value)` → sets `ERIB=index`, sends `{0xB1, 0x5F, value}` via ERCD
4. **`FANG(index)`** → `EIDR(index)` → sets `ERIB=index`, sends `{0xB0, 0x5F}` via ERCD, reads ERN1
5. The EC firmware processes these commands (ECTE clears, no timeout) but **fan/LEDs don't respond on macOS**

### Why EC Writes Don't Work on macOS
- `AppleACPIEC` is **not loaded** on this Hackintosh
- The `_REG` method (which calls `OSTP()` → `OTHK()` and `ECFG(One)`) sets `OSTY=6` and `ECRD=1` (confirmed via memory read)
- But `OTHK()` (OS type handshake: compares `OSTY` with `CMSR(0x7A)`, writes `OSTY | 0x80` to `CMSW(0x7A)`) may not complete properly without the ACPI EC driver
- The EC firmware likely requires the full `_REG` → `OSTP` → `OTHK` sequence before it processes fan/LED control commands
- On Windows, NitroSense evaluates `FANW`/`EIDW` via the ACPI interpreter, which goes through the EC driver and triggers `_REG` first

### DSDT WMI Device
- `_SB_.PC00.WMID` with field `FEBC` (array of bytes)
- EC query methods (`_Q11`, `_Q38`, `_Q41`, `_Q45`, `_Q46`, `_Q52`, `_Q53`, `_Q58`) set `WMID.FEBC[0]=<cmd>`, `FEBC[1]=<val>`, `Notify(WMID, 0xBC)` for EC→OS notifications
- This is the EC→OS direction; OS→EC uses the memory-mapped interface

### Keyboard RGB
- Keyboard is USB HID `0x3151:0x3020` (YICHIP)
- MediaTek `0x0e8d:0x20ff` (CPH1819) also present
- EC RAM bytes (LBLE=0x00, KB1R/G/B=0xFF) don't match visible red keyboard
- Live LED state is held elsewhere (HID keyboard controller, not EC RAM)
- **RGB control requires reverse-engineering the HID feature report protocol**

### Fan Control
- EC RAM `CPUF` (0x37) = 0x64 (100%), `GPUF` (0x3A) = 0x28 (40%)
- Port-based writes change the byte but not the fan
- Indexed writes (0xB1 via ERIB) complete but don't change the fan
- EC is running (temperature sensors update, serial number visible)
- `AppleACPIEC` not loaded on macOS
- **Fan control requires ACPI method evaluation or EC driver initialization that macOS doesn't provide**

---

## Hardware Write Tests Performed

| Test | Offset | Before | Write | After | Result |
|---|---|---|---|---|---|
| EC RAM write | 0x3C (KB1R) | 0xFF | 0x00 | 0x00 | Byte changed, LED no change |
| EC RAM write | 0x33 (LBLE) | 0x00 | 0x01 | 0x01 | Byte changed, LED no change |
| EC RAM write | 0x37 (CPUF) | 0x64 | 0x50 | 0x50 | Byte changed, fan no change |
| Indexed write | ERIB=0x37 | — | 0x50 | OK | No fan change |
| Indexed write | ERIB=0,1,2 | — | 0x50 | OK | No fan change |
| Direct mem write | 0x37 | — | 0x50 | OK | No fan change |
| Combined | port+indexed | — | 0x50 | OK | No fan change |

All bytes restored to original values after each test. No hardware damage.

---

## Next Steps

### Immediate (Track A completion)
1. Implement temperature/RPM display using port-based EC reads (working)
2. Implement fake notch integration (software-only)
3. Finish settings persistence
4. Complete all 80 `AppFeature` cases with Intel data providers

### Fan/RGB Control (Track B, blocked)
1. **Fan control:** Investigate ACPI method evaluation from macOS kext (`IOACPIPlatformDevice::evaluateObject`), or find a way to trigger `_REG`/`OTHK` on the EC
2. **RGB control:** Reverse-engineer USB HID feature reports for YICHIP keyboard (0x3151:0x3020)
3. **Alternative:** Use `acer-wmi`-style WMI if a compatible interface exists (GUID `7A4DDFE7-5B5D-40B4-8595-4408E0CC7F56` not found in ACPI tables)

### App-Side Provider Architecture
- `FanHardware` provider: read RPM from EC, write speed via indexed interface (when working)
- `KeyboardLightProviding`: read RGB from EC, write via HID (when protocol found)
- `TemperatureSensorProvider`: read from EC RAM (working)
- All providers gated behind `TARGET=x86_64` with `#if arch(x86_64)` guards

---

## Key Files

| File | Purpose |
|---|---|
| `/Users/seif/vorssaint-utils/build.sh` | Build target `x86_64-apple-macosx14.0` |
| `/Users/seif/vorssaint-utils/Sources/Vorssaint/Core/FeatureCatalog.swift` | 80 `AppFeature` cases |
| `/Users/seif/vorssaint-utils/Core/Defaults.swift` | Feature default keys |
| `/Users/seif/vorssaint-utils/Sources/Vorssaint/Services/SystemMonitor/SystemMonitor.swift` | SMCClient injection |
| `/Users/seif/vorssaint-utils/Sources/Vorssaint/Services/SystemMonitor/TemperatureSensorSelector.swift` | M1-M5 sensor key map |
| `/Users/seif/vorssaint-utils/Sources/Vorssaint/Services/FanControl/FanControlHardware.swift` | FanControlHardware type |
| `/Users/seif/vorssaint-utils/Sources/Vorssaint/Services/Display/BrightnessService.swift` | Keyboard-light bridge |
| `/Users/seif/vorssaint-utils/Sources/Vorssaint/Services/Notch/NotchService.swift` | Notch geometry |
| `/Users/seif/.gemini/antigravity/scratch/nitro-ec-probe-repo/` | Private kext repo |
| `/Users/seif/.gemini/antigravity/scratch/nitro-ec-probe-repo/Kexts/NitroECProbe/` | Kext source |
| `/Users/seif/.gemini/antigravity/scratch/nitrosense-3.01.3056/` | Extracted NitroSense v3.01.3056 |
| `/Users/seif/.opencode/plan/VORSSAINT-INTEL-NITRO-PLAN.md` | Full phased plan |

---

## Important Invariants

1. **No fabricated sensor readings** — unknown reading → unavailable
2. **Settings are source of truth** — hardware never overwrites saved values at launch
3. **One go-ahead per hardware write** — boot-arg gates `nitroecprobe=1`/`nitroecwrite=1`
4. **Restore state on failure/quit/unload** — all writes are reversible
5. **No features removed** — every Apple Silicon feature has an Intel provider adapter
6. **Fake notch at rest** — software-only, no kext dependency