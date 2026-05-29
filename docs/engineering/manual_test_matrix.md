# Manual Test Matrix

Use one row per device/OS/build combination. A promotion to `develop` is blocked until every required row is pass or explicitly waived in the PR.

| Area | Scenario | Device/OS | Build | Tester | Date | Pass/Fail | Evidence | Blocking Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| iPhone | Fresh install opens without HealthKit permission. |  |  |  |  |  |  |  |
| iPhone | HealthKit permission granted. |  |  |  |  |  |  |  |
| iPhone | HealthKit permission denied, partially denied, then revoked. |  |  |  |  |  |  |  |
| iPhone | Notification permission granted, denied, then revoked. |  |  |  |  |  |  |  |
| iPhone | Morning label saves readiness, timestamp, wake time, timezone, and tags. |  |  |  |  |  |  |  |
| iPhone | End-of-day label saves stress, soreness, sleep quality, notes, and flags. |  |  |  |  |  |  |  |
| iPhone | Export creates manifest and all required CSV files with no post-label leakage. |  |  |  |  |  |  |  |
| iPhone | Export works without notifications. |  |  |  |  |  |  |  |
| iPhone | Export works when some HealthKit types have no samples. |  |  |  |  |  |  |  |
| Watch | Watch app opens without active workout. |  |  |  |  |  |  |  |
| Watch | Morning rest calibration starts only after user action. |  |  |  |  |  |  |  |
| Watch | Daytime calibration starts only after user action. |  |  |  |  |  |  |  |
| Watch | Evening rest calibration starts only after user action. |  |  |  |  |  |  |  |
| Watch | Active session shows timer and heart rate when available. |  |  |  |  |  |  |  |
| Watch | Manual stop saves session metadata, `workout_uuid`, and watch timestamp. |  |  |  |  |  |  |  |
| Watch | Planned-duration auto-stop occurs only after user-started session. |  |  |  |  |  |  |  |
| Watch | Another active workout failure is handled. |  |  |  |  |  |  |  |
| Watch | Watch transfers block events to iPhone when reachable and after reconnect. |  |  |  |  |  |  |  |
| Privacy | No screen claims diagnosis, illness detection, AFib analysis, continuous HRV, or WHOOP equivalence. |  |  |  |  |  |  |  |
| Privacy | Notifications are reminders only. |  |  |  |  |  |  |  |
| Privacy | Missing required data never defaults to `Push`. |  |  |  |  |  |  |  |
| Privacy | No raw health exports are committed to git. |  |  |  |  |  |  |  |
