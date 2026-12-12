# fanctl

fanctl reads temperatures and fan speeds on one motherboard, the **MSI PRO Z690-A WIFI (MS-7D25)**. It also lets you set the duty cycle for each fan header. The command talks to the board's Nuvoton NCT6687D controller through a Rust kernel driver at `/dev/nct6687`.

## Hardware safety

The installer and the driver both check the board model. Incorrect settings can overheat the CPU, voltage regulators or other components. Check sensor labels against your BIOS before using them. Labels other than CPU follow the MSI mapping used by the reference drivers.

Manual control belongs to the process that requested it. When that process exits, crashes or is killed, the driver restores each affected fan's saved BIOS settings. An open device file also prevents the driver from unloading.

The driver enforces a 30% minimum on CPU_FAN1 and PUMP_FAN1. When it reads a CPU temperature of 85 °C or higher, it raises requests for either header to 100%. The `hold` and `curve` commands repeat their requests every one to two seconds and ignore Ctrl-Z so an accidental suspend cannot interrupt those checks.

## Requirements

- Fedora on x86_64, with Rust support in the kernel and the matching `kernel-devel` package.
- Rust 1.85 or newer to build the command.
- `curl`, `rpm`, `rpmkeys`, `rpm2cpio`, `cpio` and the release keys from `fedora-gpg-keys`. Older compiler builds may also need `python3-koji`.
- An akmods machine-owner key enrolled in the firmware for Secure Boot. The installer expects the files that Fedora's `akmods` package creates at `/etc/pki/akmods/private/private_key.priv` and `/etc/pki/akmods/certs/public_key.der`.

## Install or update

Run both commands from the repository root. Repeat them after changing the source.

```sh
(cd cli && cargo build --release --locked)
sudo ./install.sh
```

The installer signs the module, unloads the read-only `nct6683` driver and installs the command in `/usr/local/bin`. It adds the `nct6687-rs.service` and `fanctl.service` units and a udev rule that lets members of `wheel` use fanctl without sudo. It creates a commented `/etc/fanctl.conf` only if the file is missing.

## Read sensors and control fans

Run `fanctl` to see CPU temperature, clock speed, any thermal cap, board sensors and the readings for every fan header. Run `fanctl watch 2` to refresh every two seconds.

The names `cpu` and `pump` select CPU_FAN1 and PUMP_FAN1. The names `sys1` through `sys6` select the corresponding SYS_FAN headers. Press Ctrl-C to end a manual hold and restore the saved settings.

```sh
fanctl hold sys2=60
fanctl hold cpu=100 pump=100
```

### Use a temperature curve

Each line in `/etc/fanctl.conf` names one fan, followed by pairs of CPU temperature in degrees Celsius and duty in percent. The first line below sets CPU_FAN1 to 30% at 40 °C and 45% at 60 °C. Between points the duty changes linearly. Beyond the endpoints it stays at the nearest endpoint value, subject to the driver's safety limits. Unlisted fans keep their BIOS curves.

```text
cpu   40:30  60:45  75:70  85:100
pump  40:60  70:100
sys2  40:35  70:60  85:100
```

Run `fanctl curve /etc/fanctl.conf` to apply the file in the foreground. To start the service now and at each boot, run `sudo systemctl enable --now fanctl`.

### Uninstall

Run `sudo ./install.sh --uninstall` from the repository root. The BIOS resumes fan control and the configuration file stays in place.

## Kernel updates

At boot, `nct6687-rs.service` builds and signs a module when the running kernel has none. A Rust kernel module needs the exact compiler used for that kernel. [The build script](kmod/build.sh) reads the compiler version from the kernel configuration and downloads the matching Fedora package.

The script verifies the package signature with the key for that Fedora release, checks the package name, version and architecture, then extracts the compiler in a temporary directory. It checks cached RPMs again on each build. For older builds, Koji may keep the package and signature separately. The script uses `python3-koji` to combine them and performs the same checks.

If verification or compilation fails, the service stops. After a kernel update that leaves the driver unavailable, the BIOS retains control and fanctl cannot read the fans. Check `journalctl -u nct6687-rs` for the cause.

## Development

Run the command-line tests from `cli/`.

```sh
cd cli
cargo fmt --check
cargo clippy --locked --all-targets -- -D warnings
cargo test --locked
```

From the repository root, run [`kmod/test-build.sh`](kmod/test-build.sh) to compile the module and check that a damaged package is rejected before extraction. This test needs the build requirements and `modinfo`. It uses temporary directories and never installs or loads the module.

## License

The [license](LICENSE) is GPL-2.0-or-later.

The driver's EC access and fan-configuration handshake translate the `nct6687d` driver, which derives from the upstream `nct6683` driver. Both are GPL-2.0-or-later.

- Copyright (C) 2020 Frederic Boltz: [nct6687.c](https://github.com/Fred78290/nct6687d/blob/main/nct6687.c)
- Derived from nct6683 driver, Copyright (C) 2013 Guenter Roeck: [nct6683.c](https://github.com/torvalds/linux/blob/master/drivers/hwmon/nct6683.c)
- Rewritten in Rust as a misc-device driver by Flintglade, 2026.
