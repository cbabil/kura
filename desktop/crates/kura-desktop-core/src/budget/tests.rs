use std::time::Duration;

use super::*;

use crate::stats::fixture::Fixture;

const GROUP: &str = "sys/fs/cgroup/system.slice/kura-desktopd.service";

/// A tree whose process sits in `kura-desktopd.service` with this limit and
/// this much anonymous memory.
fn tree(max: &str, anon: u64) -> Fixture {
    let f = Fixture { dir: tempfile::tempdir().unwrap() };
    f.write("proc/self/cgroup", "0::/system.slice/kura-desktopd.service\n");
    f.write(&format!("{GROUP}/memory.max"), &format!("{max}\n"));
    f.write(&format!("{GROUP}/memory.stat"), &format!("anon {anon}\nfile 249856\nanon_thp 0\n"));
    f
}

#[test]
fn reads_its_own_group() {
    let usage = read(&tree("100663296", 40 * MIB).root()).unwrap();
    assert_eq!(usage, Usage { anon: 40 * MIB, max: 96 * MIB });
    assert_eq!(usage.to_string(), "40 of 96 MiB");
}

#[test]
fn only_memory_that_cannot_be_dropped_counts() {
    assert!(!Usage { anon: 86 * MIB, max: 96 * MIB }.over());
    assert!(Usage { anon: 87 * MIB, max: 96 * MIB }.over());
    assert!(Usage { anon: 200 * MIB, max: 96 * MIB }.over());
}

#[test]
fn no_limit_or_no_group_is_no_budget() {
    assert_eq!(read(&tree("max", 40 * MIB).root()), None);
    let empty = tempfile::tempdir().unwrap();
    assert_eq!(read(&SysRoot::new(empty.path())), None, "a Mac has no /proc");
    assert_eq!(read(&tree("0", 40 * MIB).root()), None);
}

#[test]
fn a_group_path_cannot_leave_the_cgroup_tree() {
    let f = tree("100663296", 40 * MIB);
    f.write("proc/self/cgroup", "0::/../../etc\n");
    assert_eq!(read(&f.root()), None);
    f.write("proc/self/cgroup", "1:name=systemd:/x\n");
    assert_eq!(read(&f.root()), None, "cgroup v1 has no unified line");
}

#[tokio::test]
async fn exceeded_waits_until_the_budget_is_spent() {
    let f = tree("100663296", 40 * MIB);
    let watch = tokio::spawn(exceeded(f.root(), Duration::from_millis(5)));
    tokio::time::sleep(Duration::from_millis(40)).await;
    assert!(!watch.is_finished(), "40 of 96 MiB is within budget");
    f.write(&format!("{GROUP}/memory.stat"), &format!("anon {}\n", 95 * MIB));
    let usage = tokio::time::timeout(Duration::from_secs(5), watch).await.unwrap().unwrap();
    assert_eq!(usage, Usage { anon: 95 * MIB, max: 96 * MIB });
}
