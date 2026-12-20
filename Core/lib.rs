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
