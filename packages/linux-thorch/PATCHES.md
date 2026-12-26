# linux-thorch Patch Inventory

Applied sequentially with zero fuzz (`git apply`) on top of upstream Linux
`7.3.5` and synced ROCKNIX SM8550 patches (`vendor/rocknix-sm8550`).

## Driver & Core Patches (`packages/linux-thorch/patches/`)

- **0001** `drm/msm/dpu: init cstate before clearing num_mixers`
  Fixes uninitialized `cstate` dereference in `dpu_crtc_assign_resources()`
  introduced by ROCKNIX `7.3/0010-msm-resource-cleanup.patch`.
- **0010** `firmware: qcom: scm: allow QSEECOM on OpenABL's platforms`
  Enables `qcom_qseecom_uefisecapp` EFI variable access on SM8550 under OpenABL.
- **1001, 1007, 1008, 1010, 1015, 1017, 1018, 1110, 1308** UFS storage & ICE fixes
  Host reset IRQ balance, hibern8 failure propagation, auto-hibern8 clk gating
  race, M-PHY power retention, post-startup RX LineCfg disable, fast query
  abort, dynamic timestamp disable, ICE clock unwind on resume failure, and
  SM8550 300 MHz UniPro HS-G5 gear mapping.
- **1004, 1009, 1055, 1063, 1064, 1065** RSInput gamepad MCU fixes
  System sleep quiesce + 3.3 V supply gating, MCU version handshake with
  retries, 6-count change threshold (report delay lowered in 1313),
  decoupled trigger reference, and UART frame reassembly.
- **1312** RSInput direct controller mode options (off by default, runtime
  writable): Xbox face codes and Steam's Quick Access chord for `BTN_BACK`,
  set by `thorch-direct-input` when InputPlumber is masked.
- **1313** RSInput: no wait after each report. The MCU sleeps the second
  `SET_PAR` value in milliseconds after every report, so 1063's 4 held the
  Thor at about 125 reports/s. 0 gives about 220.
- **1314** RSInput: power the MCU down when probe fails after enabling its
  supply, instead of leaving it on and warning in `_regulator_put`.
- **1316** `misc: fastrpc`: fix a use-after-free in the dma-buf ops when the
  FastRPC file closes before its buffer (Shawn Guo, on the list for stable).
- **1317** `sm8550.dtsi`, `qcs8550.dtsi`: add the remote heap the ADSP sensors
  process needs to start (Armada 0623, from justjoseorg's Odin 2 gyro work).
- **1318** RSInput: `motion_sensors` device attribute, off by default, that adds
  a Motion Sensors node with the gamepad's uniq for `thorch-gyro` (Armada 1321).
- **1019, 1023** Thermal (`qcom-tsens`)
  Skip spurious `uplow` wake IRQ on SM8550 and mask lower-threshold IRQs
  across suspend.
- **1021** `wifi: ath12k`: fix frequency range indices (`NL80211_BAND_*`) and
  include 5 GHz on single-pdev WCN7850 chips even when `supports_6ghz` is true.
- **1029..1038** Video decode (`qcom-iris`)
  Low-latency stage-1 top-OPP decode, CABAC VSP costing, POC/AV1 tier fixes,
  and resolution-change last-buffer handling.
- **1045, 1046, 1047, 1048, 1052, 1053, 1054, 1061, 1116** PCIe & Regulator s2idle
  Skip L23 Wait after PME on SM8550, RPMh sleep state opt-in for s2idle,
  suspend OPP fallback, endpoint-only D3cold veto, iommu-map cell devlinks,
  and full SM8550 PCIe GDSC collapse in suspend (complementing ROCKNIX `0123`).
- **1050, 1311** Bottom touchscreen (`edt-ft5x06`) retain power in suspend, drop
  unused MT slots via `INPUT_MT_DROP_UNUSED` + `input_mt_sync_frame()`, and
  short-read `no-regmap-bulk-read` frames from `TD_STATUS` to prevent stuck
  touches on 100 kHz `i2c_hub_3`.
- **1051** `sm8550.dtsi` add lowest GPU OPP.
- **1056..1059, 1109** LEDs & AudioReach s2idle
  Release shared MCU rail from `htr3212` across sleep, suspend `sc8280xp`
  card/streams cleanly, release ADSP graphs across suspend, and skip SoundWire
  clock-stop handshake on PMIC haptics port.
- **1062, 1067** ARM64 FEX unaligned atomics emulation (`PR_ARM64_SET_UNALIGN_ATOMIC`)
  including 128-bit load fault-table fix.
- **1066, 1076, 1077, 1078** Command-mode DPU vblank pacing & Adreno GMU HFI fixes.
- **1080, 1306, 1307** `pm8941-pwrkey` drop wake press within 1 s of resume and ignore
  power button presses while the Thor Hall lid is closed (`gpio_keys_get_gpiod`).
- **1081, 1117, 1118** `qcom-hv-haptics` DT LRA resonance window, cancel `set_gain_work`
  on suspend, and PR #40 (@lurenjiamax) fixes for atomic `global_set_gain`,
  `haptics_erase` `stop_work` deadlock, remove cleanup, and Vmax log level
  (complementing ROCKNIX `1005` atomic playback deferral).
- **1082, 1083** `qcom-battmgr` mAh charge units and `CHARGE_NOW` reporting.
- **1095, 1096, 1099** Keep IPCC doorbells alive in s2idle (mask for s2ram only),
  clear UCSI USB role on non-data unplug, reset `smp2p` inbound state on restart only.
- **1100** `pwm-fan` `pwm1_sleep_charging` sysfs control for charging while asleep.
- **1115, 1121, 1122, 1123, 1124, 1127, 1130, 1131** Display stack
  `ch13726a` per-panel gamma curve, SM8550 LUTDMA DSPP 3D-LUT/DEGAMMA color
  management, CRTC DSPP retention to prevent Night Light modeset freezes,
  `icna35xx` recovery after failed display-off, SSPP plane stability, and
  opt-in 8bpc DPU dithering.

## Devicetree Patches (`packages/linux-thorch/dts-patches/`)

- **0001** `qcs8550-ayn-common.dtsi`: drop Volume Up wakeup, move gamepad MCU to
  switchable `vdd_mcu_3v3`, set `vreg_bob1`/`vreg_bob2`/`vreg_l15b_1p8` sleep
  constraints, add HBR3 DP `link-frequencies` (4K60), enable UHS-I SDR104.
- **0002** `qcs8550-ayn-thor.dts`: pull up open-drain Hall lid GPIO and gate
  power key wake on open lid, switch `pm8550b_hv_haptics` to LRA 1300 mV (PR #40),
  set `axis-range = <1024>`, remove kernel touch swap/invert (handled in Wayland),
  retain bottom touch power across sleep, set lower-panel gamma 2.7 + floor 1,
  and opt upper OLED into 8bpc DPU dithering.
