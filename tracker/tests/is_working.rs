//! `tracker report --is-working` answers through its exit code, so these run
//! the program itself.

use std::fs;
use std::path::Path;
use std::process::Command;

use chrono::Local;
use temp_dir::TempDir;

/// The exit code with this config file, if any, and this week file.
fn is_working(home: &Path, config: Option<&str>, weekfile: &Path) -> Option<i32> {
    let config_dir = home.join("config/skagedal-tools/tracker");
    fs::create_dir_all(&config_dir).unwrap();
    if let Some(config) = config {
        fs::write(config_dir.join("config.toml"), config).unwrap();
    }
    Command::new(env!("CARGO_BIN_EXE_tracker"))
        .env("HOME", home)
        .env("XDG_CONFIG_HOME", home.join("config"))
        .env("XDG_DATA_HOME", home.join("data"))
        .arg("-f")
        .arg(weekfile)
        .args(["report", "--is-working"])
        .status()
        .unwrap()
        .code()
}

fn ongoing_shift() -> String {
    let today = Local::now()
        .format("%A %Y-%m-%d")
        .to_string()
        .to_lowercase();
    format!("[{today}]\n* 00:00-\n")
}

#[test]
fn zero_when_working_even_without_a_config_file() {
    let home = TempDir::new().unwrap();
    let weekfile = home.path().join("week.txt");
    fs::write(&weekfile, ongoing_shift()).unwrap();
    assert_eq!(is_working(home.path(), None, &weekfile), Some(0));
}

#[test]
fn one_when_not_working() {
    let home = TempDir::new().unwrap();
    let weekfile = home.path().join("week.txt");
    fs::write(&weekfile, "").unwrap();
    assert_eq!(is_working(home.path(), None, &weekfile), Some(1));
}

#[test]
fn two_when_the_config_file_is_invalid() {
    let home = TempDir::new().unwrap();
    let weekfile = home.path().join("week.txt");
    fs::write(&weekfile, ongoing_shift()).unwrap();
    assert_eq!(
        is_working(home.path(), Some("workweek = 3"), &weekfile),
        Some(2)
    );
}

#[test]
fn two_when_the_week_file_cannot_be_read() {
    let home = TempDir::new().unwrap();
    let directory = home.path().join("a-directory");
    fs::create_dir(&directory).unwrap();
    assert_eq!(is_working(home.path(), None, &directory), Some(2));
}
