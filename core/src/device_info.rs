//! The device details shown in Settings and copied into bug reports.
//!
//! Only what helps to reproduce a bug is read. Nothing that identifies the
//! owner belongs here: no host name, user name, serial number or hardware id.

use sysinfo::{CpuRefreshKind, MemoryRefreshKind, System};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceInfoDto {
    /// OS name with its exact version, e.g. "Windows 11 Pro (build 26100)".
    pub os: String,
    /// Model of a phone or tablet. Empty on computers.
    pub model: String,
    /// Processor name, or empty when the system does not tell.
    pub cpu: String,
    /// 0 when unknown.
    pub physical_cores: u32,
    pub logical_cores: u32,
    pub arch: String,
    /// Memory the system can use. 0 when unknown.
    pub memory_mb: u32,
}

pub fn read() -> DeviceInfoDto {
    let system = System::new().ok().map(|mut system| {
        system.refresh_cpu_list(CpuRefreshKind::nothing());
        system.refresh_memory_specifics(MemoryRefreshKind::nothing().with_ram());
        system
    });
    let cpus = system.as_ref().map_or(&[][..], |system| system.cpus());
    let memory = system.as_ref().map_or(0, |system| system.total_memory());

    DeviceInfoDto {
        os: os_label(),
        model: model(),
        cpu: cpu_label(cpus.iter().map(|cpu| cpu.brand())),
        physical_cores: System::physical_core_count().unwrap_or(0) as u32,
        logical_cores: cpus.len() as u32,
        arch: arch(),
        memory_mb: (memory / (1024 * 1024)) as u32,
    }
}

fn os_label() -> String {
    let label = if cfg!(target_os = "windows") {
        System::long_os_version().map(|name| match System::kernel_version() {
            Ok(build) => format!("{name} (build {build})"),
            Err(_) => name,
        })
    } else if cfg!(target_os = "android") {
        // `long_os_version` also holds the model, which has its own field.
        System::os_version().map(|version| format!("Android {version}"))
    } else if cfg!(target_os = "linux") {
        System::name().map(|name| match System::os_version() {
            Ok(version) => format!("{name} {version}"),
            Err(_) => name,
        })
    } else {
        System::long_os_version()
    };
    label.unwrap_or_else(|_| std::env::consts::OS.to_string())
}

fn model() -> String {
    if cfg!(target_os = "android") {
        System::name().unwrap_or_default()
    } else if cfg!(target_os = "ios") {
        // On iOS the machine name is the model code, e.g. "iPhone16,2".
        System::cpu_arch()
    } else {
        String::new()
    }
}

fn arch() -> String {
    if cfg!(target_os = "ios") {
        std::env::consts::ARCH.to_string()
    } else {
        System::cpu_arch()
    }
}

/// Phones mix several kinds of cores, so every distinct name is kept.
fn cpu_label<'a>(brands: impl Iterator<Item = &'a str>) -> String {
    let mut names: Vec<String> = Vec::new();
    for brand in brands {
        // Some processors pad their name with spaces.
        let name = brand.split_whitespace().collect::<Vec<_>>().join(" ");
        if !name.is_empty() && name != "unknown" && !names.contains(&name) {
            names.push(name);
        }
    }
    names.join(" + ")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_the_real_machine() {
        let info = read();
        assert!(!info.os.is_empty());
        assert!(!info.arch.is_empty());
        assert!(info.logical_cores > 0);
        assert!(info.memory_mb > 0);
    }

    #[test]
    fn cpu_label_cleans_and_merges_names() {
        let same = ["AMD Ryzen 7  5800H   ", "AMD Ryzen 7  5800H   "];
        assert_eq!(cpu_label(same.into_iter()), "AMD Ryzen 7 5800H");
        let mixed = ["Cortex-A55", "Cortex-A55", "Cortex-A78"];
        assert_eq!(cpu_label(mixed.into_iter()), "Cortex-A55 + Cortex-A78");
        assert_eq!(cpu_label(["unknown", ""].into_iter()), "");
    }
}
