use std::collections::{HashMap, HashSet};
use std::env;
use std::ffi::c_char;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::fd::{AsRawFd, FromRawFd};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::thread;
use std::time::{Duration, Instant};

const EV_SYN: u16 = 0;
const EV_KEY: u16 = 1;
const EV_REL: u16 = 2;
const EV_ABS: u16 = 3;

const SYN_REPORT: u16 = 0;

const REL_X: u16 = 0;
const REL_Y: u16 = 1;
const REL_HWHEEL: u16 = 6;
const REL_WHEEL: u16 = 8;
const REL_WHEEL_HI_RES: u16 = 11;
const REL_HWHEEL_HI_RES: u16 = 12;

const KEY_F14: u16 = 184;
const KEY_F15: u16 = 185;
const KEY_F16: u16 = 186;
const KEY_F17: u16 = 187;
const KEY_F18: u16 = 188;
const KEY_F19: u16 = 189;
const KEY_F24: u16 = 194;
const KEY_VOLUMEDOWN: u16 = 114;
const KEY_VOLUMEUP: u16 = 115;

const BTN_LEFT: u16 = 0x110;
const BTN_RIGHT: u16 = 0x111;
const BTN_MIDDLE: u16 = 0x112;

const BTN_SOUTH: u16 = 0x130;
const BTN_EAST: u16 = 0x131;
const BTN_NORTH: u16 = 0x133;
const BTN_WEST: u16 = 0x134;
const BTN_TL: u16 = 0x136;
const BTN_TR: u16 = 0x137;
const BTN_SELECT: u16 = 0x13a;
const BTN_START: u16 = 0x13b;
const BTN_MODE: u16 = 0x13c;
const BTN_THUMBL: u16 = 0x13d;
const BTN_THUMBR: u16 = 0x13e;

const BTN_DPAD_UP: u16 = 544;
const BTN_DPAD_DOWN: u16 = 545;
const BTN_DPAD_LEFT: u16 = 546;
const BTN_DPAD_RIGHT: u16 = 547;

const ABS_X: u16 = 0;
const ABS_Y: u16 = 1;
const ABS_Z: u16 = 2;
const ABS_RX: u16 = 3;
const ABS_RY: u16 = 4;
const ABS_RZ: u16 = 5;
const ABS_HAT0X: u16 = 16;
const ABS_HAT0Y: u16 = 17;

const EVIOCGRAB: usize = 0x40044590;
const EVIOCGABS_BASE: usize = 0x80184540;

const UI_DEV_CREATE: usize = 0x5501;
const UI_DEV_DESTROY: usize = 0x5502;
const UI_DEV_SETUP: usize = 0x405c5503;
const UI_SET_EVBIT: usize = 0x40045564;
const UI_SET_KEYBIT: usize = 0x40045565;
const UI_SET_RELBIT: usize = 0x40045566;
const BUS_VIRTUAL: u16 = 0x06;

const POLLIN: i16 = 0x0001;
const POLLERR: i16 = 0x0008;
const POLLHUP: i16 = 0x0010;
const POLLNVAL: i16 = 0x0020;

const IN_NONBLOCK: i32 = 0x00000800;
const IN_CLOEXEC: i32 = 0x00080000;
const IN_CREATE: u32 = 0x00000100;
const IN_DELETE: u32 = 0x00000200;
const IN_MOVED_FROM: u32 = 0x00000040;
const IN_MOVED_TO: u32 = 0x00000080;
const IN_ATTRIB: u32 = 0x00000004;

const STICK_MOVE_DEADZONE: f64 = 0.14;
const STICK_SCROLL_DEADZONE: f64 = 0.20;
const TRIGGER_PRESS_THRESHOLD: f64 = 0.48;
const TRIGGER_RELEASE_THRESHOLD: f64 = 0.35;

#[repr(C)]
struct PollFd {
    fd: i32,
    events: i16,
    revents: i16,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct InputAbsInfo {
    value: i32,
    minimum: i32,
    maximum: i32,
    fuzz: i32,
    flat: i32,
    resolution: i32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct InputId {
    bustype: u16,
    vendor: u16,
    product: u16,
    version: u16,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct UinputSetup {
    id: InputId,
    name: [u8; 80],
    ff_effects_max: u32,
}

#[link(name = "c")]
extern "C" {
    fn geteuid() -> u32;
    fn poll(fds: *mut PollFd, nfds: usize, timeout: i32) -> i32;
    fn ioctl(fd: i32, request: usize, ...) -> i32;
    fn inotify_init1(flags: i32) -> i32;
    fn inotify_add_watch(fd: i32, pathname: *const c_char, mask: u32) -> i32;
}

#[derive(Clone, Copy)]
struct AxisBounds {
    minimum: i32,
    maximum: i32,
}

impl AxisBounds {
    fn normalize_signed(self, value: i32) -> f64 {
        let span = (self.maximum as f64) - (self.minimum as f64);
        if span <= 1.0 {
            return 0.0;
        }
        let center = ((self.maximum as f64) + (self.minimum as f64)) * 0.5;
        let half = span * 0.5;
        ((value as f64 - center) / half).clamp(-1.0, 1.0)
    }

    fn normalize_trigger(self, value: i32) -> f64 {
        let span = (self.maximum as f64) - (self.minimum as f64);
        if span <= 1.0 {
            return 0.0;
        }
        (((value as f64) - (self.minimum as f64)) / span).clamp(0.0, 1.0)
    }
}

struct OpenedDevice {
    file: File,
    path: PathBuf,
    name: String,
    grab_allowed: bool,
    is_controller: bool,
    axis_bounds: HashMap<u16, AxisBounds>,
}

struct InputWatcher {
    file: File,
}

struct Config {
    input_root: PathBuf,
    event_root: PathBuf,
    hidden_event_root: PathBuf,
    device_names: HashSet<String>,
    brightness_modifiers: HashSet<u16>,
    led_modifiers: HashSet<u16>,
    window_modifiers: HashSet<u16>,
    repeat_delay: Duration,
    backlight: String,
    brightness_target: String,
    brightness_step: String,
    rgb: String,
    rfkill: String,
    nmcli: String,
    volume: String,
    windowctl: String,
    mousectl: String,
    bottom_shell_ctl: String,
    qdbus: String,
    dpad_events: bool,
    mouse_enable: bool,
    mouse_state_file: PathBuf,
    mouse_speed: f64,
    mouse_scroll_speed: f64,
}

struct UinputMouse {
    file: File,
    left_pressed: bool,
    right_pressed: bool,
    middle_pressed: bool,
}

impl UinputMouse {
    fn open() -> Option<Self> {
        let file = OpenOptions::new().write(true).open("/dev/uinput").ok()?;
        let fd = file.as_raw_fd();

        unsafe {
            if ioctl(fd, UI_SET_EVBIT, EV_SYN as i32) < 0
                || ioctl(fd, UI_SET_EVBIT, EV_KEY as i32) < 0
                || ioctl(fd, UI_SET_EVBIT, EV_REL as i32) < 0
            {
                return None;
            }
            for btn in [BTN_LEFT, BTN_RIGHT, BTN_MIDDLE] {
                if ioctl(fd, UI_SET_KEYBIT, btn as i32) < 0 {
                    return None;
                }
            }
            for rel in [
                REL_X,
                REL_Y,
                REL_WHEEL,
                REL_HWHEEL,
                REL_WHEEL_HI_RES,
                REL_HWHEEL_HI_RES,
            ] {
                if ioctl(fd, UI_SET_RELBIT, rel as i32) < 0 {
                    return None;
                }
            }
            let mut setup = UinputSetup {
                id: InputId {
                    bustype: BUS_VIRTUAL,
                    vendor: 0x1d6b,
                    product: 0x0104,
                    version: 1,
                },
                name: [0u8; 80],
                ff_effects_max: 0,
            };
            let label = b"Thorch Controller Mouse";
            setup.name[..label.len()].copy_from_slice(label);
            if ioctl(fd, UI_DEV_SETUP, &setup as *const UinputSetup) < 0 {
                return None;
            }
            if ioctl(fd, UI_DEV_CREATE) < 0 {
                return None;
            }
        }

        Some(Self {
            file,
            left_pressed: false,
            right_pressed: false,
            middle_pressed: false,
        })
    }

    fn write_event(&mut self, event_type: u16, code: u16, value: i32) {
        let mut buf = [0u8; 24];
        buf[16..18].copy_from_slice(&event_type.to_ne_bytes());
        buf[18..20].copy_from_slice(&code.to_ne_bytes());
        buf[20..24].copy_from_slice(&value.to_ne_bytes());
        let _ = self.file.write_all(&buf);
    }

    fn emit_motion(
        &mut self,
        dx: i32,
        dy: i32,
        vwheel: i32,
        vwheel_hi: i32,
        hwheel: i32,
        hwheel_hi: i32,
    ) {
        let mut any = false;
        if dx != 0 {
            self.write_event(EV_REL, REL_X, dx);
            any = true;
        }
        if dy != 0 {
            self.write_event(EV_REL, REL_Y, dy);
            any = true;
        }
        if vwheel_hi != 0 {
            self.write_event(EV_REL, REL_WHEEL_HI_RES, vwheel_hi);
            any = true;
        }
        if vwheel != 0 {
            self.write_event(EV_REL, REL_WHEEL, vwheel);
            any = true;
        }
        if hwheel_hi != 0 {
            self.write_event(EV_REL, REL_HWHEEL_HI_RES, hwheel_hi);
            any = true;
        }
        if hwheel != 0 {
            self.write_event(EV_REL, REL_HWHEEL, hwheel);
            any = true;
        }
        if any {
            self.write_event(EV_SYN, SYN_REPORT, 0);
        }
    }

    fn set_buttons(&mut self, left: bool, right: bool, middle: bool) {
        let mut any = false;
        if self.left_pressed != left {
            self.left_pressed = left;
            self.write_event(EV_KEY, BTN_LEFT, i32::from(left));
            any = true;
        }
        if self.right_pressed != right {
            self.right_pressed = right;
            self.write_event(EV_KEY, BTN_RIGHT, i32::from(right));
            any = true;
        }
        if self.middle_pressed != middle {
            self.middle_pressed = middle;
            self.write_event(EV_KEY, BTN_MIDDLE, i32::from(middle));
            any = true;
        }
        if any {
            self.write_event(EV_SYN, SYN_REPORT, 0);
        }
    }

    fn release_all(&mut self) {
        self.set_buttons(false, false, false);
    }
}

impl Drop for UinputMouse {
    fn drop(&mut self) {
        self.release_all();
        unsafe {
            ioctl(self.file.as_raw_fd(), UI_DEV_DESTROY);
        }
    }
}

#[derive(Default)]
struct MouseControllerState {
    lx: f64,
    ly: f64,
    rx: f64,
    ry: f64,
    l2: f64,
    r2: f64,
    l2_latched: bool,
    r2_latched: bool,
    accum_x: f64,
    accum_y: f64,
    accum_scroll_v: f64,
    accum_scroll_h: f64,
    accum_detent_v: i32,
    accum_detent_h: i32,
}

impl MouseControllerState {
    fn reset_motion(&mut self) {
        self.accum_x = 0.0;
        self.accum_y = 0.0;
        self.accum_scroll_v = 0.0;
        self.accum_scroll_h = 0.0;
        self.accum_detent_v = 0;
        self.accum_detent_h = 0;
        self.l2_latched = false;
        self.r2_latched = false;
    }

    fn has_active_stick(&self) -> bool {
        (self.lx * self.lx + self.ly * self.ly).sqrt() > STICK_MOVE_DEADZONE
            || (self.rx * self.rx + self.ry * self.ry).sqrt() > STICK_SCROLL_DEADZONE
    }
}

fn stick_curve_delta(x: f64, y: f64, deadzone: f64, max_step: f64, scale: f64) -> (f64, f64) {
    let mag = (x * x + y * y).sqrt();
    if mag <= deadzone || mag <= f64::EPSILON {
        return (0.0, 0.0);
    }
    let clamped = mag.min(1.0);
    let t = (clamped - deadzone) / (1.0 - deadzone);
    let gain = 0.25 * t + 0.75 * t.powf(2.3);
    let nx = x / mag;
    let ny = y / mag;
    (nx * gain * max_step * scale, ny * gain * max_step * scale)
}

fn key_code(name: &str) -> Option<u16> {
    if let Ok(code) = name.parse::<u16>() {
        return Some(code);
    }

    match name {
        "KEY_VOLUMEDOWN" => Some(KEY_VOLUMEDOWN),
        "KEY_VOLUMEUP" => Some(KEY_VOLUMEUP),
        "BTN_START" => Some(BTN_START),
        "BTN_SELECT" => Some(BTN_SELECT),
        "BTN_MODE" => Some(BTN_MODE),
        "BTN_SOUTH" => Some(BTN_SOUTH),
        "BTN_EAST" => Some(BTN_EAST),
        "BTN_NORTH" => Some(BTN_NORTH),
        "BTN_WEST" => Some(BTN_WEST),
        "BTN_TL" => Some(BTN_TL),
        "BTN_TR" => Some(BTN_TR),
        "BTN_THUMBL" => Some(BTN_THUMBL),
        "BTN_THUMBR" => Some(BTN_THUMBR),
        "BTN_DPAD_UP" => Some(BTN_DPAD_UP),
        "BTN_DPAD_DOWN" => Some(BTN_DPAD_DOWN),
        "BTN_DPAD_LEFT" => Some(BTN_DPAD_LEFT),
        "BTN_DPAD_RIGHT" => Some(BTN_DPAD_RIGHT),
        _ => None,
    }
}

fn env_value(names: &[&str]) -> Option<String> {
    names.iter().find_map(|name| env::var(name).ok())
}

fn env_or(names: &[&str], default: &str) -> String {
    env_value(names).unwrap_or_else(|| default.to_string())
}

fn env_bool(names: &[&str], default: bool) -> bool {
    match env_value(names).as_deref() {
        Some("1" | "true" | "yes" | "on") => true,
        Some("0" | "false" | "no" | "off") => false,
        _ => default,
    }
}

fn env_f64(names: &[&str], default: f64) -> f64 {
    env_value(names)
        .and_then(|value| value.parse::<f64>().ok())
        .filter(|value| value.is_finite() && *value > 0.0)
        .unwrap_or(default)
}

fn parse_key_set(env_names: &[&str], defaults: &[&str]) -> HashSet<u16> {
    let raw = env_value(env_names);
    let names: Vec<String> = raw
        .as_deref()
        .map(|value| value.split_whitespace().map(str::to_owned).collect())
        .unwrap_or_else(|| defaults.iter().map(|value| value.to_string()).collect());

    names.iter().filter_map(|name| key_code(name)).collect()
}

fn parse_name_set(env_names: &[&str], defaults: &[&str]) -> HashSet<String> {
    env_value(env_names)
        .map(|value| {
            value
                .split([',', ';', '\n'])
                .map(str::trim)
                .filter(|name| !name.is_empty())
                .map(str::to_owned)
                .collect()
        })
        .unwrap_or_else(|| defaults.iter().map(|value| value.to_string()).collect())
}

impl Config {
    fn load() -> Self {
        let repeat_seconds = env_f64(
            &[
                "THORCH_INPUTD_REPEAT_SECONDS",
                "THORCH_HWCONTROLD_REPEAT_SECONDS",
            ],
            0.08,
        );

        let event_root = PathBuf::from(env_or(
            &["THORCH_INPUTD_EVENT_ROOT", "THORCH_HWCONTROLD_EVENT_ROOT"],
            "/dev/input",
        ));
        let hidden_event_root = env_value(&["THORCH_INPUTD_HIDDEN_EVENT_ROOT"])
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                if event_root == Path::new("/dev/input") {
                    PathBuf::from("/dev/inputplumber/sources")
                } else {
                    event_root
                        .parent()
                        .unwrap_or_else(|| Path::new("/dev"))
                        .join("inputplumber/sources")
                }
            });

        Self {
            input_root: PathBuf::from(env_or(
                &["THORCH_INPUTD_INPUT_ROOT", "THORCH_HWCONTROLD_INPUT_ROOT"],
                "/sys/class/input",
            )),
            event_root,
            hidden_event_root,
            device_names: parse_name_set(
                &[
                    "THORCH_INPUTD_DEVICE_NAMES",
                    "THORCH_HWCONTROLD_DEVICE_NAMES",
                ],
                &[
                    "pmic_resin",
                    "gpio-keys",
                    "AYN Odin2 Gamepad",
                    "RSInput Gamepad",
                    "InputPlumber Keyboard",
                    "Microsoft Xbox Series S|X Controller",
                    "Steam Deck",
                    "Valve Steam Deck Controller",
                    "Valve Software Steam Deck Controller",
                ],
            ),
            brightness_modifiers: parse_key_set(
                &[
                    "THORCH_INPUTD_BRIGHTNESS_MODIFIERS",
                    "THORCH_HWCONTROLD_MODIFIERS",
                ],
                &["BTN_MODE"],
            ),
            led_modifiers: parse_key_set(
                &[
                    "THORCH_INPUTD_LED_MODIFIERS",
                    "THORCH_HWCONTROLD_LED_MODIFIERS",
                ],
                &["BTN_START"],
            ),
            window_modifiers: parse_key_set(&["THORCH_INPUTD_WINDOW_MODIFIERS"], &["BTN_SELECT"]),
            repeat_delay: Duration::from_secs_f64(repeat_seconds),
            backlight: env_or(
                &["THORCH_INPUTD_BACKLIGHT", "THORCH_HWCONTROLD_BACKLIGHT"],
                "/usr/bin/thorch-backlight",
            ),
            brightness_target: env_or(
                &[
                    "THORCH_INPUTD_BRIGHTNESS_TARGET",
                    "THORCH_HWCONTROLD_BRIGHTNESS_TARGET",
                ],
                "all",
            ),
            brightness_step: env_or(
                &[
                    "THORCH_INPUTD_BRIGHTNESS_STEP_PERCENT",
                    "THORCH_HWCONTROLD_BRIGHTNESS_STEP_PERCENT",
                ],
                "5",
            ),
            rgb: env_or(
                &["THORCH_INPUTD_RGB", "THORCH_HWCONTROLD_RGB"],
                "/usr/bin/thorch-rgb",
            ),
            rfkill: env_or(
                &["THORCH_INPUTD_RFKILL", "THORCH_HWCONTROLD_RFKILL"],
                "/usr/bin/rfkill",
            ),
            nmcli: env_or(
                &["THORCH_INPUTD_NMCLI", "THORCH_HWCONTROLD_NMCLI"],
                "/usr/bin/nmcli",
            ),
            volume: env_or(&["THORCH_INPUTD_VOLUME"], "/usr/bin/pactl"),
            windowctl: env_or(&["THORCH_INPUTD_WINDOWCTL"], "/usr/bin/thorch-windowctl"),
            mousectl: env_or(&["THORCH_INPUTD_MOUSECTL"], "/usr/bin/thorch-mousectl"),
            bottom_shell_ctl: env_or(
                &["THORCH_INPUTD_BOTTOM_SHELL"],
                "/usr/bin/thorch-bottom-shell-ctl",
            ),
            qdbus: env_or(&["THORCH_INPUTD_QDBUS"], "/usr/bin/qdbus6"),
            dpad_events: env_bool(&["THORCH_INPUTD_DPAD_EVENTS"], true),
            mouse_enable: env_bool(&["THORCH_INPUTD_MOUSE_ENABLE"], false),
            mouse_state_file: PathBuf::from(env_or(
                &["THORCH_MOUSE_STATE_FILE"],
                "/run/thorch/controller-mouse.state",
            )),
            mouse_speed: env_f64(&["THORCH_INPUTD_MOUSE_SPEED"], 14.0),
            mouse_scroll_speed: env_f64(&["THORCH_INPUTD_MOUSE_SCROLL_SPEED"], 8.0),
        }
    }
}

fn input_devices(config: &Config) -> Vec<PathBuf> {
    let mut devices = Vec::new();
    let entries = match fs::read_dir(&config.input_root) {
        Ok(entries) => entries,
        Err(_) => return devices,
    };

    let mut names: Vec<_> = entries.filter_map(Result::ok).collect();
    names.sort_by_key(|entry| entry.file_name());

    for entry in names {
        let file_name = entry.file_name();
        let event_name = file_name.to_string_lossy();
        if !event_name.starts_with("event") {
            continue;
        }

        let name_path = entry.path().join("device/name");
        let name = match fs::read_to_string(name_path) {
            Ok(name) => name.trim().to_string(),
            Err(_) => continue,
        };
        if config.device_names.contains(&name) {
            let primary = config.event_root.join(event_name.as_ref());
            let hidden = config.hidden_event_root.join(event_name.as_ref());
            if !primary.exists() && hidden.exists() {
                devices.push(hidden);
            } else {
                devices.push(primary);
            }
        }
    }

    devices
}

fn input_device_name(config: &Config, event_name: &str) -> String {
    fs::read_to_string(config.input_root.join(event_name).join("device/name"))
        .map(|name| name.trim().to_string())
        .unwrap_or_default()
}

fn log(message: &str) {
    eprintln!("thorch-inputd: {message}");
}

fn can_grab_device(name: &str) -> bool {
    matches!(name, "InputPlumber Keyboard" | "gpio-keys" | "pmic_resin")
}

fn is_controller_device(name: &str) -> bool {
    matches!(
        name,
        "AYN Odin2 Gamepad"
            | "RSInput Gamepad"
            | "Steam Deck"
            | "Valve Steam Deck Controller"
            | "Valve Software Steam Deck Controller"
            | "Microsoft Xbox Series S|X Controller"
    )
}

// InputPlumber owns rsinput-gamepad/input0 and gpio-keys-ayn; gpio-keys
// (KEY_VOLUMEUP) and pmic_resin (KEY_VOLUMEDOWN) stay ungrabbed during normal
// presses so KDE Plasma handles native volume/OSD symmetrically, and are
// temporarily grabbed only while modifier chords are held via can_grab_device.
// gpio-keys-lid must stay ungrabbed so systemd-logind sees SW_LID.
fn should_grab_on_open(_name: &str) -> bool {
    false
}

fn run_command(program: &str, args: &[&str]) {
    let _ = Command::new(program).args(args).status();
}

fn run_capture(program: &str, args: &[&str]) -> Option<String> {
    let output = Command::new(program).args(args).output().ok()?;
    Some(String::from_utf8_lossy(&output.stdout).trim().to_string())
}

fn sddm_autologin_user_in(path: &Path) -> Option<String> {
    let text = fs::read_to_string(path).ok()?;
    let mut autologin = false;
    let mut found = None;
    for line in text.lines() {
        let line = line.trim();
        if line.starts_with('[') {
            autologin = line == "[Autologin]";
            continue;
        }
        if autologin {
            if let Some((key, value)) = line.split_once('=') {
                if key.trim() == "User" {
                    let user = value.trim();
                    if !user.is_empty() {
                        found = Some(user.to_string());
                    }
                }
            }
        }
    }
    found
}

fn thorch_user() -> String {
    let mut dropins = Vec::new();
    if let Ok(entries) = fs::read_dir("/etc/sddm.conf.d") {
        for entry in entries.filter_map(Result::ok) {
            let path = entry.path();
            if path.extension().and_then(|ext| ext.to_str()) == Some("conf") {
                dropins.push(path);
            }
        }
    }
    dropins.sort();

    let mut candidates = vec![PathBuf::from("/etc/sddm.conf")];
    candidates.extend(dropins);

    let mut selected = None;
    for path in candidates {
        if let Some(user) = sddm_autologin_user_in(&path) {
            selected = Some(user);
        }
    }

    selected.unwrap_or_else(|| "thorch".to_string())
}

fn passwd_home(user: &str) -> Option<String> {
    let text = fs::read_to_string("/etc/passwd").ok()?;
    for line in text.lines() {
        let parts: Vec<_> = line.split(':').collect();
        if parts.len() >= 6 && parts[0] == user {
            return Some(parts[5].to_string());
        }
    }
    None
}

fn run_as_user(program: &str, args: &[&str]) -> bool {
    let user = thorch_user();
    let Some(home) = passwd_home(&user) else {
        return false;
    };
    let Some(uid) = run_capture("id", &["-u", &user]) else {
        return false;
    };
    Command::new("runuser")
        .arg("-u")
        .arg(&user)
        .arg("--")
        .arg("env")
        .arg(format!("HOME={home}"))
        .arg(format!("XDG_RUNTIME_DIR=/run/user/{uid}"))
        .arg(format!(
            "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{uid}/bus"
        ))
        .arg(program)
        .args(args)
        .status()
        .map(|status| status.success())
        .unwrap_or(false)
}

fn spawn_user_action(program: &str, args: &[&str]) {
    let prog = program.to_string();
    let arg_vec: Vec<String> = args.iter().map(|s| s.to_string()).collect();
    thread::spawn(move || {
        let refs: Vec<&str> = arg_vec.iter().map(String::as_str).collect();
        if !run_as_user(&prog, &refs) && unsafe { geteuid() != 0 } {
            run_command(&prog, &refs);
        }
    });
}

fn run_backlight(config: &Config, direction: &str) {
    run_command(
        &config.backlight,
        &[
            direction,
            &config.brightness_target,
            &config.brightness_step,
        ],
    );
}

fn run_rgb(config: &Config, enabled: bool) {
    run_command(&config.rgb, &[if enabled { "battery" } else { "off" }]);
}

fn run_wifi(config: &Config, enabled: bool) {
    if enabled {
        run_command(&config.rfkill, &["unblock", "wifi"]);
        run_command(&config.nmcli, &["radio", "wifi", "on"]);
    } else {
        run_command(&config.nmcli, &["radio", "wifi", "off"]);
        run_command(&config.rfkill, &["block", "wifi"]);
    }
}

fn run_volume(config: &Config, direction: &str) {
    let value = if direction == "up" { "+5%" } else { "-5%" };
    let allow_direct = unsafe { geteuid() != 0 };
    if direction == "up" {
        let mute_args = ["set-sink-mute", "@DEFAULT_SINK@", "false"];
        if !run_as_user(&config.volume, &mute_args) && allow_direct {
            run_command(&config.volume, &mute_args);
        }
    }
    let args = ["set-sink-volume", "@DEFAULT_SINK@", value];
    if !run_as_user(&config.volume, &args) && allow_direct {
        run_command(&config.volume, &args);
    }
}

fn set_grab(file: &File, enabled: bool) {
    let value: usize = if enabled { 1 } else { 0 };
    unsafe {
        ioctl(file.as_raw_fd(), EVIOCGRAB, value);
    }
}

fn query_axis_bounds(file: &File) -> HashMap<u16, AxisBounds> {
    let mut map = HashMap::new();
    for (axis, default_min, default_max) in [
        (ABS_X, -1024, 1024),
        (ABS_Y, -1024, 1024),
        (ABS_RX, -1024, 1024),
        (ABS_RY, -1024, 1024),
        (ABS_Z, 0, 255),
        (ABS_RZ, 0, 255),
    ] {
        let mut info = InputAbsInfo::default();
        let rc = unsafe {
            ioctl(
                file.as_raw_fd(),
                EVIOCGABS_BASE + usize::from(axis),
                &mut info as *mut InputAbsInfo,
            )
        };
        if rc >= 0 && info.maximum > info.minimum {
            map.insert(
                axis,
                AxisBounds {
                    minimum: info.minimum,
                    maximum: info.maximum,
                },
            );
        } else {
            map.insert(
                axis,
                AxisBounds {
                    minimum: default_min,
                    maximum: default_max,
                },
            );
        }
    }
    map
}

fn read_event(file: &mut File) -> io::Result<(u16, u16, i32)> {
    let mut buf = [0u8; 24];
    file.read_exact(&mut buf)?;

    let event_type = u16::from_ne_bytes([buf[16], buf[17]]);
    let code = u16::from_ne_bytes([buf[18], buf[19]]);
    let value = i32::from_ne_bytes([buf[20], buf[21], buf[22], buf[23]]);
    Ok((event_type, code, value))
}

fn mouse_state_enabled(path: &Path) -> bool {
    match fs::read_to_string(path) {
        Ok(raw) => !matches!(raw.trim(), "off" | "0" | "false" | "disabled"),
        Err(_) => true,
    }
}

fn is_gamepad_fd_target(target: &str) -> bool {
    if target.starts_with("/dev/input/js") || target.starts_with("/dev/hidraw") {
        return true;
    }
    if let Some(ev) = target.strip_prefix("/dev/input/") {
        if ev.starts_with("event") {
            if let Ok(name) = fs::read_to_string(format!("/sys/class/input/{ev}/device/name")) {
                let name = name.trim();
                return matches!(
                    name,
                    "AYN Odin2 Gamepad"
                        | "RSInput Gamepad"
                        | "Steam Deck"
                        | "Valve Steam Deck Controller"
                        | "Valve Software Steam Deck Controller"
                        | "Microsoft Xbox Series S|X Controller"
                );
            }
        }
    }
    false
}

fn is_external_gamepad_busy() -> bool {
    let self_pid = std::process::id().to_string();
    let Ok(proc_entries) = fs::read_dir("/proc") else {
        return false;
    };

    for entry in proc_entries.filter_map(Result::ok) {
        let file_name = entry.file_name();
        let pid_str = file_name.to_string_lossy();
        if pid_str.is_empty() || !pid_str.bytes().all(|b| b.is_ascii_digit()) || pid_str == self_pid
        {
            continue;
        }
        let comm = fs::read_to_string(entry.path().join("comm"))
            .map(|s| s.trim().to_string())
            .unwrap_or_default();
        if matches!(comm.as_str(), "gamescope" | "gamescope-wl" | "retroarch") {
            return true;
        }
        if matches!(
            comm.as_str(),
            "inputplumber"
                | "systemd"
                | "systemd-logind"
                | "systemd-udevd"
                | "kwin_wayland"
                | "upowerd"
                | "pipewire"
                | "wireplumber"
                | "dbus-daemon"
                | "dbus-broker"
        ) {
            continue;
        }

        let Ok(fds) = fs::read_dir(entry.path().join("fd")) else {
            continue;
        };
        for fd_ent in fds.filter_map(Result::ok) {
            if let Ok(target) = fs::read_link(fd_ent.path()) {
                let target_str = target.to_string_lossy();
                if is_gamepad_fd_target(&target_str) {
                    return true;
                }
            }
        }
    }

    false
}

fn create_input_watcher(config: &Config) -> Option<InputWatcher> {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;

    let fd = unsafe { inotify_init1(IN_NONBLOCK | IN_CLOEXEC) };
    if fd < 0 {
        log("failed to create inotify watcher; falling back to periodic retry");
        return None;
    }
    let file = unsafe { File::from_raw_fd(fd) };

    let mask = IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO | IN_ATTRIB;
    let mut watched = 0;
    let mut watched_event_root = false;
    for (path, is_event_root) in [
        (&config.input_root, false),
        (&config.event_root, true),
        (&config.hidden_event_root, false),
    ] {
        let Ok(path) = CString::new(path.as_os_str().as_bytes()) else {
            continue;
        };
        let watch = unsafe { inotify_add_watch(file.as_raw_fd(), path.as_ptr(), mask) };
        if watch >= 0 {
            watched += 1;
            watched_event_root |= is_event_root;
        }
    }
    if watched == 0 || !watched_event_root {
        log("failed to watch input roots; falling back to periodic retry");
        return None;
    }

    Some(InputWatcher { file })
}

fn drain_input_watcher(watcher: &mut InputWatcher) {
    let mut buf = [0u8; 4096];
    loop {
        match watcher.file.read(&mut buf) {
            Ok(0) => break,
            Ok(_) => continue,
            Err(error) if error.kind() == io::ErrorKind::WouldBlock => break,
            Err(_) => break,
        }
    }
}

fn open_new_devices(
    config: &Config,
    devices: &mut HashMap<i32, OpenedDevice>,
    opened_paths: &mut HashSet<PathBuf>,
) {
    for path in input_devices(config) {
        if opened_paths.contains(&path) {
            continue;
        }

        let event_name = path
            .file_name()
            .and_then(|name| name.to_str())
            .unwrap_or("");
        let device_name = input_device_name(config, event_name);
        let Ok(file) = File::open(&path) else {
            continue;
        };
        if should_grab_on_open(&device_name) {
            set_grab(&file, true);
        }

        let is_controller = is_controller_device(&device_name);
        let axis_bounds = if is_controller {
            query_axis_bounds(&file)
        } else {
            HashMap::new()
        };

        let fd = file.as_raw_fd();
        log(&format!("opened {} ({})", path.display(), device_name));
        opened_paths.insert(path.clone());
        devices.insert(
            fd,
            OpenedDevice {
                file,
                path,
                name: device_name.clone(),
                grab_allowed: can_grab_device(&device_name),
                is_controller,
                axis_bounds,
            },
        );
    }
}

fn remove_device(
    fd: i32,
    devices: &mut HashMap<i32, OpenedDevice>,
    opened_paths: &mut HashSet<PathBuf>,
    pressed: &mut HashSet<u16>,
    modifier_fds: &mut HashMap<i32, HashSet<u16>>,
    grabbed_fds: &mut HashSet<i32>,
    reason: &str,
) {
    if let Some(opened) = devices.remove(&fd) {
        if grabbed_fds.remove(&fd) {
            set_grab(&opened.file, false);
        }
        opened_paths.remove(&opened.path);
        modifier_fds.remove(&fd);
        pressed.clear();
        log(&format!(
            "removed {} ({}) after {reason}",
            opened.path.display(),
            opened.name
        ));
    }
}

fn prune_missing_devices(
    devices: &mut HashMap<i32, OpenedDevice>,
    opened_paths: &mut HashSet<PathBuf>,
    pressed: &mut HashSet<u16>,
    modifier_fds: &mut HashMap<i32, HashSet<u16>>,
    grabbed_fds: &mut HashSet<i32>,
) {
    let missing_fds: Vec<i32> = devices
        .iter()
        .filter_map(|(fd, opened)| (!opened.path.exists()).then_some(*fd))
        .collect();
    for fd in missing_fds {
        remove_device(
            fd,
            devices,
            opened_paths,
            pressed,
            modifier_fds,
            grabbed_fds,
            "path disappeared",
        );
    }
}

fn sync_grabs(
    devices: &HashMap<i32, OpenedDevice>,
    pressed: &HashSet<u16>,
    hotkey_modifiers: &HashSet<u16>,
    modifier_fds: &HashMap<i32, HashSet<u16>>,
    grabbed_fds: &mut HashSet<i32>,
) {
    let should_grab = pressed.iter().any(|code| hotkey_modifiers.contains(code));
    for (fd, opened) in devices {
        if !opened.grab_allowed {
            continue;
        }
        let wants_grab = should_grab && !modifier_fds.contains_key(fd);
        let is_grabbed = grabbed_fds.contains(fd);
        if wants_grab == is_grabbed {
            continue;
        }
        set_grab(&opened.file, wants_grab);
        if wants_grab {
            grabbed_fds.insert(*fd);
        } else {
            grabbed_fds.remove(fd);
        }
    }
}

fn run_window_dpad_chord(config: &Config, direction: &str) {
    let action = match direction {
        "up" => "move-active-top",
        "down" => "move-active-bottom",
        "left" => "snap-left",
        "right" => "snap-right",
        _ => return,
    };
    spawn_user_action(&config.windowctl, &[action]);
}

fn main() {
    let config = Config::load();
    let grab_modifiers: HashSet<u16> = config
        .brightness_modifiers
        .union(&config.led_modifiers)
        .copied()
        .collect();
    let all_chord_modifiers: HashSet<u16> = grab_modifiers
        .union(&config.window_modifiers)
        .copied()
        .collect();

    let mut uinput_mouse = if config.mouse_enable {
        UinputMouse::open()
    } else {
        None
    };
    if uinput_mouse.is_some() {
        log("created Thorch Controller Mouse (/dev/uinput)");
    }

    let mut mouse_state = MouseControllerState::default();
    let mut last_tick = Instant::now();
    let mut last_proc_scan = Instant::now() - Duration::from_secs(5);
    let mut cached_mouse_enabled = config.mouse_enable;
    let mut cached_external_busy = false;

    let mut pressed = HashSet::new();
    let mut modifier_fds: HashMap<i32, HashSet<u16>> = HashMap::new();
    let mut grabbed_fds = HashSet::new();
    let mut last_adjust: HashMap<u16, Instant> = HashMap::new();

    let mut devices: HashMap<i32, OpenedDevice> = HashMap::new();
    let mut opened_paths = HashSet::new();
    let mut watcher = create_input_watcher(&config);
    open_new_devices(&config, &mut devices, &mut opened_paths);

    loop {
        let now = Instant::now();
        if uinput_mouse.is_some()
            && now.duration_since(last_proc_scan) >= Duration::from_millis(800)
        {
            cached_mouse_enabled = mouse_state_enabled(&config.mouse_state_file);
            cached_external_busy = is_external_gamepad_busy();
            last_proc_scan = now;
        }

        let any_chord_held = pressed.iter().any(|c| all_chord_modifiers.contains(c));
        let mouse_active = uinput_mouse.is_some()
            && cached_mouse_enabled
            && !cached_external_busy
            && !any_chord_held;

        if !mouse_active {
            if let Some(ref mut mouse) = uinput_mouse {
                mouse.release_all();
            }
            mouse_state.reset_motion();
        } else if now.duration_since(last_tick) >= Duration::from_millis(8) {
            last_tick = now;
            if let Some(ref mut mouse) = uinput_mouse {
                let speed_scale = if pressed.contains(&BTN_TL) {
                    0.35
                } else if pressed.contains(&BTN_TR) {
                    1.85
                } else {
                    1.0
                };
                let (vx, vy) = stick_curve_delta(
                    mouse_state.lx,
                    mouse_state.ly,
                    STICK_MOVE_DEADZONE,
                    config.mouse_speed,
                    speed_scale,
                );
                mouse_state.accum_x += vx;
                mouse_state.accum_y += vy;
                let dx = mouse_state.accum_x.trunc() as i32;
                let dy = mouse_state.accum_y.trunc() as i32;
                mouse_state.accum_x -= dx as f64;
                mouse_state.accum_y -= dy as f64;

                let (sh, sv_raw) = stick_curve_delta(
                    mouse_state.rx,
                    mouse_state.ry,
                    STICK_SCROLL_DEADZONE,
                    config.mouse_scroll_speed,
                    1.0,
                );
                // Convert scroll magnitude into hi-res wheel steps (120 units = 1 notch).
                mouse_state.accum_scroll_v += -sv_raw * 15.0;
                mouse_state.accum_scroll_h += sh * 15.0;
                let vwheel_hi = mouse_state.accum_scroll_v.trunc() as i32;
                let hwheel_hi = mouse_state.accum_scroll_h.trunc() as i32;
                mouse_state.accum_scroll_v -= vwheel_hi as f64;
                mouse_state.accum_scroll_h -= hwheel_hi as f64;

                mouse_state.accum_detent_v += vwheel_hi;
                mouse_state.accum_detent_h += hwheel_hi;
                let vwheel = mouse_state.accum_detent_v / 120;
                let hwheel = mouse_state.accum_detent_h / 120;
                mouse_state.accum_detent_v %= 120;
                mouse_state.accum_detent_h %= 120;

                mouse.emit_motion(dx, dy, vwheel, vwheel_hi, hwheel, hwheel_hi);
            }
        }

        let watcher_fd = watcher.as_ref().map(|watcher| watcher.file.as_raw_fd());
        let mut poll_fds: Vec<PollFd> = devices
            .keys()
            .map(|fd| PollFd {
                fd: *fd,
                events: POLLIN,
                revents: 0,
            })
            .collect();
        if let Some(fd) = watcher_fd {
            poll_fds.push(PollFd {
                fd,
                events: POLLIN,
                revents: 0,
            });
        }

        if poll_fds.is_empty() {
            thread::sleep(Duration::from_secs(1));
            open_new_devices(&config, &mut devices, &mut opened_paths);
            continue;
        }

        let timeout = if mouse_active && mouse_state.has_active_stick() {
            8
        } else if watcher.is_some() {
            if uinput_mouse.is_some() {
                1000
            } else {
                -1
            }
        } else {
            1000
        };
        let poll_result = unsafe { poll(poll_fds.as_mut_ptr(), poll_fds.len(), timeout) };
        if poll_result < 0 {
            continue;
        }
        if poll_result == 0 {
            if watcher.is_none() {
                open_new_devices(&config, &mut devices, &mut opened_paths);
            }
            continue;
        }

        let mut rescan = false;
        let mut failed_fds = Vec::new();

        for poll_fd in poll_fds.iter().filter(|fd| fd.revents != 0) {
            if poll_fd.revents & POLLIN == 0 {
                if poll_fd.revents & (POLLERR | POLLHUP | POLLNVAL) != 0
                    && Some(poll_fd.fd) != watcher_fd
                {
                    failed_fds.push(poll_fd.fd);
                }
                continue;
            }
            if Some(poll_fd.fd) == watcher_fd {
                if let Some(input_watcher) = watcher.as_mut() {
                    drain_input_watcher(input_watcher);
                }
                rescan = true;
                continue;
            }

            let Some(opened) = devices.get_mut(&poll_fd.fd) else {
                continue;
            };
            let grab_allowed = opened.grab_allowed;
            let is_controller = opened.is_controller;
            let axis_bounds = if is_controller {
                Some(opened.axis_bounds.clone())
            } else {
                None
            };
            let (event_type, code, value) = match read_event(&mut opened.file) {
                Ok(event) => event,
                Err(_) => {
                    failed_fds.push(poll_fd.fd);
                    continue;
                }
            };

            if event_type == EV_ABS {
                if let Some(ref bounds_map) = axis_bounds {
                    match code {
                        ABS_X | ABS_Y | ABS_RX | ABS_RY => {
                            let bounds = bounds_map.get(&code).copied().unwrap_or(AxisBounds {
                                minimum: -1024,
                                maximum: 1024,
                            });
                            let val = bounds.normalize_signed(value);
                            match code {
                                ABS_X => mouse_state.lx = val,
                                ABS_Y => mouse_state.ly = val,
                                ABS_RX => mouse_state.rx = val,
                                ABS_RY => mouse_state.ry = val,
                                _ => {}
                            }
                            continue;
                        }
                        ABS_Z | ABS_RZ => {
                            let bounds = bounds_map.get(&code).copied().unwrap_or(AxisBounds {
                                minimum: 0,
                                maximum: 255,
                            });
                            let val = bounds.normalize_trigger(value);
                            if code == ABS_Z {
                                mouse_state.l2 = val;
                                if val >= TRIGGER_PRESS_THRESHOLD {
                                    mouse_state.l2_latched = true;
                                } else if val <= TRIGGER_RELEASE_THRESHOLD {
                                    mouse_state.l2_latched = false;
                                }
                            } else {
                                mouse_state.r2 = val;
                                if val >= TRIGGER_PRESS_THRESHOLD {
                                    mouse_state.r2_latched = true;
                                } else if val <= TRIGGER_RELEASE_THRESHOLD {
                                    mouse_state.r2_latched = false;
                                }
                            }
                            if mouse_active {
                                if let Some(ref mut mouse) = uinput_mouse {
                                    mouse.set_buttons(
                                        pressed.contains(&BTN_SOUTH) || mouse_state.r2_latched,
                                        pressed.contains(&BTN_EAST) || mouse_state.l2_latched,
                                        pressed.contains(&BTN_NORTH),
                                    );
                                }
                            }
                            continue;
                        }
                        _ => {}
                    }
                }

                if config.dpad_events {
                    let direction = match (code, value) {
                        (ABS_HAT0Y, -1) => Some("up"),
                        (ABS_HAT0Y, 1) => Some("down"),
                        (ABS_HAT0X, 1) => Some("right"),
                        (ABS_HAT0X, -1) => Some("left"),
                        _ => None,
                    };
                    if let Some(direction) = direction {
                        let has_brightness_mod = pressed
                            .iter()
                            .any(|pressed_code| config.brightness_modifiers.contains(pressed_code));
                        let has_window_mod = is_controller
                            && pressed
                                .iter()
                                .any(|pressed_code| config.window_modifiers.contains(pressed_code));
                        if has_brightness_mod {
                            match direction {
                                "up" => run_volume(&config, "up"),
                                "down" => run_volume(&config, "down"),
                                "right" => run_backlight(&config, "up"),
                                "left" => run_backlight(&config, "down"),
                                _ => {}
                            }
                        } else if has_window_mod {
                            run_window_dpad_chord(&config, direction);
                        }
                    }
                }
                continue;
            }
            if event_type != EV_KEY {
                continue;
            }

            if value == 1 || value == 2 {
                pressed.insert(code);
            } else if value == 0 {
                pressed.remove(&code);
            }

            if grab_modifiers.contains(&code) {
                let fd_modifiers = modifier_fds.entry(poll_fd.fd).or_default();
                if value == 1 || value == 2 {
                    fd_modifiers.insert(code);
                } else if value == 0 {
                    fd_modifiers.remove(&code);
                    if fd_modifiers.is_empty() {
                        modifier_fds.remove(&poll_fd.fd);
                    }
                }
                sync_grabs(
                    &devices,
                    &pressed,
                    &grab_modifiers,
                    &modifier_fds,
                    &mut grabbed_fds,
                );
            }

            let has_brightness_modifier = pressed
                .iter()
                .any(|pressed_code| config.brightness_modifiers.contains(pressed_code));
            let has_led_modifier = pressed
                .iter()
                .any(|pressed_code| config.led_modifiers.contains(pressed_code));
            let has_window_modifier = pressed
                .iter()
                .any(|pressed_code| config.window_modifiers.contains(pressed_code));

            if value == 1 && !is_controller {
                let any_chord_modifier =
                    has_window_modifier || has_brightness_modifier || has_led_modifier;
                match code {
                    KEY_F14 if !any_chord_modifier => {
                        spawn_user_action(&config.windowctl, &["snap-left"]);
                        continue;
                    }
                    KEY_F15 if !any_chord_modifier => {
                        spawn_user_action(&config.windowctl, &["snap-right"]);
                        continue;
                    }
                    KEY_F16 if !any_chord_modifier => {
                        spawn_user_action(&config.windowctl, &["swap-screens"]);
                        continue;
                    }
                    KEY_F17 if !any_chord_modifier => {
                        spawn_user_action(&config.windowctl, &["toggle-maximize"]);
                        continue;
                    }
                    KEY_F18 if !has_brightness_modifier => {
                        cached_mouse_enabled = !cached_mouse_enabled;
                        spawn_user_action(&config.mousectl, &["toggle"]);
                        continue;
                    }
                    KEY_F19 => {
                        spawn_user_action(&config.bottom_shell_ctl, &["toggle-keyboard"]);
                        continue;
                    }
                    KEY_F24 => {
                        spawn_user_action(&config.bottom_shell_ctl, &["toggle"]);
                        continue;
                    }
                    _ => {}
                }
            }

            if value == 1 && has_brightness_modifier {
                if config.dpad_events {
                    match code {
                        BTN_DPAD_UP => run_volume(&config, "up"),
                        BTN_DPAD_DOWN => run_volume(&config, "down"),
                        BTN_DPAD_RIGHT => run_backlight(&config, "up"),
                        BTN_DPAD_LEFT => run_backlight(&config, "down"),
                        _ => {}
                    }
                }
                if is_controller && code == BTN_THUMBR {
                    cached_mouse_enabled = !cached_mouse_enabled;
                    spawn_user_action(&config.mousectl, &["toggle"]);
                }
            } else if value == 1 && has_window_modifier && is_controller {
                match code {
                    BTN_DPAD_UP => run_window_dpad_chord(&config, "up"),
                    BTN_DPAD_DOWN => run_window_dpad_chord(&config, "down"),
                    BTN_DPAD_LEFT => run_window_dpad_chord(&config, "left"),
                    BTN_DPAD_RIGHT => run_window_dpad_chord(&config, "right"),
                    BTN_WEST => spawn_user_action(&config.windowctl, &["swap-screens"]),
                    BTN_NORTH => spawn_user_action(&config.windowctl, &["toggle-maximize"]),
                    BTN_SOUTH => spawn_user_action(&config.bottom_shell_ctl, &["toggle"]),
                    BTN_EAST => spawn_user_action(&config.bottom_shell_ctl, &["toggle-keyboard"]),
                    BTN_TR => spawn_user_action(&config.windowctl, &["cycle-window"]),
                    BTN_TL => spawn_user_action(
                        &config.qdbus,
                        &[
                            "org.kde.kglobalaccel",
                            "/component/kwin",
                            "invokeShortcut",
                            "Overview",
                        ],
                    ),
                    _ => {}
                }
            } else if uinput_mouse.is_some()
                && cached_mouse_enabled
                && !cached_external_busy
                && !has_brightness_modifier
                && !has_led_modifier
                && !has_window_modifier
                && is_controller
                && matches!(code, BTN_SOUTH | BTN_EAST | BTN_NORTH)
            {
                if let Some(ref mut mouse) = uinput_mouse {
                    mouse.set_buttons(
                        pressed.contains(&BTN_SOUTH) || mouse_state.r2_latched,
                        pressed.contains(&BTN_EAST) || mouse_state.l2_latched,
                        pressed.contains(&BTN_NORTH),
                    );
                }
            }

            let direction = match code {
                KEY_VOLUMEUP if value == 1 || value == 2 => "up",
                KEY_VOLUMEDOWN if value == 1 || value == 2 => "down",
                _ => continue,
            };

            let event_time = Instant::now();
            if value == 2 {
                if let Some(last) = last_adjust.get(&code) {
                    if event_time.duration_since(*last) < config.repeat_delay {
                        continue;
                    }
                }
            }
            last_adjust.insert(code, event_time);

            if !has_brightness_modifier && !has_led_modifier {
                // InputPlumber Keyboard stays ungrabbed when no modifier is held so
                // Plasma/KWin receives KEY_VOLUMEUP directly without double-stepping.
                if !grab_allowed {
                    run_volume(&config, direction);
                }
                continue;
            }

            if has_brightness_modifier && has_led_modifier {
                run_wifi(&config, direction == "up");
            } else if has_led_modifier {
                run_rgb(&config, direction == "up");
            } else {
                run_backlight(&config, direction);
            }
        }

        for fd in failed_fds {
            remove_device(
                fd,
                &mut devices,
                &mut opened_paths,
                &mut pressed,
                &mut modifier_fds,
                &mut grabbed_fds,
                "read failure",
            );
            rescan = true;
        }

        if rescan {
            prune_missing_devices(
                &mut devices,
                &mut opened_paths,
                &mut pressed,
                &mut modifier_fds,
                &mut grabbed_fds,
            );
            sync_grabs(
                &devices,
                &pressed,
                &grab_modifiers,
                &modifier_fds,
                &mut grabbed_fds,
            );
            open_new_devices(&config, &mut devices, &mut opened_paths);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Mutex, OnceLock};

    fn env_lock() -> &'static Mutex<()> {
        static LOCK: OnceLock<Mutex<()>> = OnceLock::new();
        LOCK.get_or_init(|| Mutex::new(()))
    }

    fn test_root(name: &str) -> PathBuf {
        let mut path = env::temp_dir();
        path.push(format!(
            "thorch-inputd-test-{}-{}",
            std::process::id(),
            name
        ));
        let _ = fs::remove_dir_all(&path);
        fs::create_dir_all(&path).unwrap();
        path
    }

    fn write(path: &PathBuf, value: &str) {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).unwrap();
        }
        fs::write(path, value).unwrap();
    }

    fn clear_env(names: &[&str]) {
        for name in names {
            env::remove_var(name);
        }
    }

    #[test]
    fn key_code_accepts_named_and_numeric_codes() {
        assert_eq!(key_code("KEY_VOLUMEUP"), Some(KEY_VOLUMEUP));
        assert_eq!(key_code("BTN_DPAD_LEFT"), Some(BTN_DPAD_LEFT));
        assert_eq!(key_code("BTN_SELECT"), Some(BTN_SELECT));
        assert_eq!(key_code("330"), Some(330));
        assert_eq!(key_code("DOES_NOT_EXIST"), None);
    }

    #[test]
    fn parse_key_set_prefers_new_env_and_keeps_legacy_fallback() {
        let _guard = env_lock().lock().unwrap();
        clear_env(&["THORCH_INPUTD_TEST_KEYS", "THORCH_HWCONTROLD_TEST_KEYS"]);

        env::set_var("THORCH_HWCONTROLD_TEST_KEYS", "BTN_START");
        assert_eq!(
            parse_key_set(
                &["THORCH_INPUTD_TEST_KEYS", "THORCH_HWCONTROLD_TEST_KEYS"],
                &["BTN_MODE"]
            ),
            HashSet::from([BTN_START])
        );

        env::set_var("THORCH_INPUTD_TEST_KEYS", "BTN_MODE KEY_VOLUMEUP 999");
        assert_eq!(
            parse_key_set(
                &["THORCH_INPUTD_TEST_KEYS", "THORCH_HWCONTROLD_TEST_KEYS"],
                &[]
            ),
            HashSet::from([BTN_MODE, KEY_VOLUMEUP, 999])
        );

        clear_env(&["THORCH_INPUTD_TEST_KEYS", "THORCH_HWCONTROLD_TEST_KEYS"]);
    }

    #[test]
    fn env_bool_parses_common_values_and_defaults_unknown_values() {
        let _guard = env_lock().lock().unwrap();
        clear_env(&["THORCH_INPUTD_BOOL_TEST"]);

        assert!(env_bool(&["THORCH_INPUTD_BOOL_TEST"], true));
        env::set_var("THORCH_INPUTD_BOOL_TEST", "yes");
        assert!(env_bool(&["THORCH_INPUTD_BOOL_TEST"], false));
        env::set_var("THORCH_INPUTD_BOOL_TEST", "0");
        assert!(!env_bool(&["THORCH_INPUTD_BOOL_TEST"], true));
        env::set_var("THORCH_INPUTD_BOOL_TEST", "maybe");
        assert!(env_bool(&["THORCH_INPUTD_BOOL_TEST"], true));

        clear_env(&["THORCH_INPUTD_BOOL_TEST"]);
    }

    #[test]
    fn default_device_names_exclude_inputplumber_owned_and_power_devices() {
        let _guard = env_lock().lock().unwrap();
        clear_env(&[
            "THORCH_INPUTD_DEVICE_NAMES",
            "THORCH_HWCONTROLD_DEVICE_NAMES",
        ]);

        let config = Config::load();

        assert!(config.device_names.contains("InputPlumber Keyboard"));
        assert!(config.device_names.contains("Steam Deck"));
        assert!(config.device_names.contains("Valve Steam Deck Controller"));
        assert!(config
            .device_names
            .contains("Valve Software Steam Deck Controller"));
        assert!(config.device_names.contains("pmic_resin"));
        assert!(config.device_names.contains("gpio-keys"));
        assert!(!config.device_names.contains("gpio-keys-ayn"));
        assert!(!config.device_names.contains("gpio-keys-lid"));
        assert!(!config.device_names.contains("pmic_pwrkey"));
        assert!(!can_grab_device("pmic_pwrkey"));
        assert!(can_grab_device("gpio-keys"));
        assert!(!can_grab_device("gpio-keys-lid"));
        assert!(can_grab_device("pmic_resin"));
        assert!(can_grab_device("InputPlumber Keyboard"));
        assert!(!should_grab_on_open("gpio-keys"));
        assert!(!should_grab_on_open("gpio-keys-ayn"));
        assert!(!should_grab_on_open("pmic_resin"));
        assert!(!should_grab_on_open("pmic_pwrkey"));
    }

    #[test]
    fn input_devices_filters_matching_event_devices_in_order() {
        let root = test_root("devices");
        let sys_input = root.join("sys/class/input");
        let dev_input = root.join("dev/input");

        let hidden_event = root.join("dev/inputplumber/sources");
        write(&sys_input.join("event2/device/name"), "RSInput Gamepad\n");
        write(&sys_input.join("event0/device/name"), "keyboard\n");
        write(&sys_input.join("mouse0/device/name"), "RSInput Gamepad\n");
        write(&sys_input.join("event1/device/name"), "pmic_resin\n");
        fs::create_dir_all(&dev_input).unwrap();
        write(&hidden_event.join("event2"), "");

        let config = Config {
            input_root: sys_input,
            event_root: dev_input.clone(),
            hidden_event_root: hidden_event.clone(),
            device_names: HashSet::from(["pmic_resin".to_string(), "RSInput Gamepad".to_string()]),
            brightness_modifiers: HashSet::new(),
            led_modifiers: HashSet::new(),
            window_modifiers: HashSet::from([BTN_SELECT]),
            repeat_delay: Duration::from_millis(1),
            backlight: String::new(),
            brightness_target: String::new(),
            brightness_step: String::new(),
            rgb: String::new(),
            rfkill: String::new(),
            nmcli: String::new(),
            volume: String::new(),
            windowctl: String::new(),
            mousectl: String::new(),
            bottom_shell_ctl: String::new(),
            qdbus: String::new(),
            dpad_events: true,
            mouse_enable: false,
            mouse_state_file: root.join("mouse.state"),
            mouse_speed: 14.0,
            mouse_scroll_speed: 8.0,
        };

        assert_eq!(
            input_devices(&config),
            vec![dev_input.join("event1"), hidden_event.join("event2")]
        );

        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn parse_name_set_preserves_multi_word_device_names() {
        let _guard = env_lock().lock().unwrap();
        clear_env(&["THORCH_INPUTD_NAMES_TEST"]);
        env::set_var(
            "THORCH_INPUTD_NAMES_TEST",
            "pmic_resin, RSInput Gamepad ; InputPlumber Keyboard, ",
        );

        assert_eq!(
            parse_name_set(&["THORCH_INPUTD_NAMES_TEST"], &[]),
            HashSet::from([
                "pmic_resin".to_string(),
                "RSInput Gamepad".to_string(),
                "InputPlumber Keyboard".to_string(),
            ])
        );

        clear_env(&["THORCH_INPUTD_NAMES_TEST"]);
    }

    #[test]
    fn stick_curve_respects_radial_deadzone_and_monotonic_response() {
        assert_eq!(stick_curve_delta(0.10, 0.05, 0.14, 14.0, 1.0), (0.0, 0.0));
        let (dx_low, _) = stick_curve_delta(0.30, 0.0, 0.14, 14.0, 1.0);
        let (dx_high, _) = stick_curve_delta(1.0, 0.0, 0.14, 14.0, 1.0);
        assert!(dx_low > 0.0 && dx_low < dx_high);
        assert!((dx_high - 14.0).abs() < 1e-6);
    }

    #[test]
    fn lid_switch_and_inputplumber_devices_are_never_grabbed() {
        assert!(!should_grab_on_open("pmic_resin"));
        assert!(!should_grab_on_open("gpio-keys"));
        assert!(!should_grab_on_open("gpio-keys-ayn"));
        assert!(!should_grab_on_open("gpio-keys-lid"));
        assert!(!should_grab_on_open("pmic_pwrkey"));

        // Only InputPlumber's virtual keyboard, gpio-keys (KEY_VOLUMEUP), and
        // pmic_resin (KEY_VOLUMEDOWN) may be temporarily grabbed for hotkey
        // combos; gamepads and system/lid/power devices stay ungrabbed.
        assert!(can_grab_device("gpio-keys"));
        assert!(!can_grab_device("gpio-keys-ayn"));
        assert!(!can_grab_device("gpio-keys-lid"));
        assert!(!can_grab_device("pmic_pwrkey"));
        assert!(can_grab_device("pmic_resin"));
        assert!(!can_grab_device("RSInput Gamepad"));
        assert!(!can_grab_device("Microsoft Xbox Series S|X Controller"));
        assert!(can_grab_device("InputPlumber Keyboard"));
    }
}
