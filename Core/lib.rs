// The C interface is intentionally limited to values and caller-owned buffers.
#[repr(C)]
pub struct Grid {
    columns: u32,
    rows: u32,
}

fn pack(spans: &[u8], offsets: &mut [u32]) -> Grid {
    let total: usize = spans.iter().map(|n| (*n).clamp(1, 2) as usize).sum();
    let columns = total.clamp(1, if spans.iter().any(|&n| n <= 1) { 3 } else { 2 });
    let mut rows = Vec::<u8>::new();
    for (&width, offset) in spans.iter().zip(offsets) {
        let span = width.clamp(1, 2) as usize;
        let mask = (1 << span) - 1;
        let slot = rows.iter().enumerate().find_map(|(r, used)| {
            (0..=columns - span)
                .find(|c| used & (mask << c) == 0)
                .map(|c| (r, c))
        });
        let (r, c) = slot.unwrap_or_else(|| {
            rows.push(0);
            (rows.len() - 1, 0)
        });
        rows[r] |= mask << c;
        *offset = (r * columns + c) as u32;
    }
    Grid {
        columns: columns as u32,
        rows: rows.len() as u32,
    }
}

/// # Safety
/// For nonempty input both pointers address count elements in separate live buffers.
#[no_mangle]
pub unsafe extern "C" fn bmc_pack(spans: *const u8, offsets: *mut u32, count: usize) -> Grid {
    if count == 0 || count > 1024 || spans.is_null() || offsets.is_null() {
        return Grid {
            columns: 1,
            rows: 0,
        };
    }
    pack(
        std::slice::from_raw_parts(spans, count),
        std::slice::from_raw_parts_mut(offsets, count),
    )
}

#[no_mangle]
pub extern "C" fn bmc_mbps(current: u64, previous: u64, seconds: f64) -> f64 {
    if !(0.001..=35.0).contains(&seconds) || current < previous {
        return f64::NAN;
    }
    (current - previous) as f64 * 8.0 / seconds / 1_000_000.0
}

#[no_mangle]
pub extern "C" fn bmc_fan_target(temp: f64, low: f64, high: f64, min: i32, max: i32) -> f64 {
    if ![temp, low, high].iter().all(|x| x.is_finite()) || high <= low || min < 0 || max <= min {
        return f64::NAN;
    }
    let ratio = ((temp - low) / (high - low)).clamp(0.0, 1.0);
    min as f64 + ratio * (max - min) as f64
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn packing_preserves_order_and_fills_holes() {
        let mut offsets = [0; 5];
        let grid = pack(&[2, 2, 1, 1, 2], &mut offsets);
        assert_eq!((grid.columns, grid.rows, offsets), (3, 3, [0, 3, 2, 5, 6]));
    }
    #[test]
    fn rejects_counter_resets_and_stale_samples() {
        assert_eq!(bmc_mbps(1_000_025, 25, 2.0), 4.0);
        assert!(bmc_mbps(0, 1, 1.0).is_nan());
        assert!(bmc_mbps(2, 1, 36.0).is_nan());
    }
    #[test]
    fn curve_is_bounded_and_invalid_samples_do_not_drive_a_fan() {
        for (temp, rpm) in [(10., 1000.), (60., 3000.), (100., 5000.)] {
            assert_eq!(bmc_fan_target(temp, 40., 80., 1000, 5000), rpm);
        }
        assert!(bmc_fan_target(f64::NAN, 40., 80., 1000, 5000).is_nan());
        assert!(bmc_fan_target(50., 60., 60., 1000, 5000).is_nan());
    }
}
