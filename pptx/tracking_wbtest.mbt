///|
/// What `most_shared` replaced: a scan of all changes for each of them.
fn most_shared_by_scan(changes : Array[Double]) -> (Double, Int32) {
  let mut best = (0.0, 0)
  for change in changes {
    let count = changes.iter().filter(c => (c - change).abs() <= 1.0e-3).count()
    if count > best.1 {
      best = (change, count)
    }
  }
  best
}

///|
test "most_shared: as a scan of all changes for each" {
  // Changes from a few clusters, some exactly 1e-3 apart (the tolerance
  // is inclusive, and not transitive), in a fixed pseudo-random order.
  let base = [0.0, 0.25, -0.5, 1.0e-3, -1.0e-3, 2.0e-3, 0.2505, 0.2495]
  let mut seed = 12345
  for round in 0..<200 {
    let n = 2 + round % 40
    let changes = []
    for _ in 0..<n {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff
      let jitter = ((seed >> 8) % 5).to_double() * 1.0e-4 - 2.0e-4
      seed = (seed * 1103515245 + 12345) & 0x7fffffff
      changes.push(base[(seed >> 16) % base.length()] + jitter)
    }
    assert_eq(most_shared(changes), most_shared_by_scan(changes))
  }
  assert_eq(most_shared([0.1, 0.1]), (0.1, 2))
  assert_eq(most_shared([0.0, 1.0e-3, 2.0e-3]), (1.0e-3, 3))
}
