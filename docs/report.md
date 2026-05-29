# Personalised Predictive Upsampling for Apple Watch Recovery and Strain

## Feasibility and design constraints

Your hypothesis is technically plausible, but only if the prototype is framed as **personalised latent-state reconstruction** rather than “recreating a continuous raw sensor stream exactly”. Apple’s public APIs give you very good access to HealthKit samples, workouts, activity, and certain motion signals, but they do **not** expose arbitrary continuous raw PPG, nor do they give third-party apps a way to force the same system-level tachogram behaviour that Apple uses internally for features like AFib History. The most robust interpretation of the project is therefore: use a short dense-calibration period to learn each person’s mapping from sparse Apple Watch observations plus context to a denser **estimated HR / HRV state**, then derive your own downstream recovery/strain scores from that estimated state. 

The first major practical caveat is that **heart rate and HRV are not equally recoverable** from Apple Watch public data. Apple documents that workout sessions fine-tune sensors and generate high-frequency heart-rate samples, and Apple Support states that the optical sensor measures heart rate continuously during workouts and for three minutes afterwards. By contrast, the public HealthKit HRV quantity type is `heartRateVariabilitySDNN`, and recent literature describes Apple Watch HRV as an opportunistic, one-minute SDNN measurement rather than a continuously exposed beat-to-beat stream. Validation work has also found that Apple Watch HRV can underestimate a chest-strap reference and that missingness and motion affect HRV stability much more than simple heart rate. 

That means the strongest version of the prototype is:

- **HR target**: reconstruct a denser heart-rate trajectory.
- **HRV target**: reconstruct a denser **SDNN-like recovery trace** on a coarser grid such as 5–15 minutes, not second-by-second RMSSD.
- **Recovery/strain output**: compute your own wellness score from the reconstructed trace, sleep, and activity, rather than claiming equivalence to a proprietary commercial score. 

The second caveat is motion. Apple’s documented high-rate motion API on watchOS, `CMBatchedSensorManager`, can deliver up to 800 Hz accelerometer and 200 Hz device-motion batches, but Apple explicitly describes it as a **workout-centric API** that requires an active HealthKit workout session. That is excellent for calibration, but it means you should **not** design the production phase around continuous raw accelerometer/gyroscope streaming unless you are willing to keep an active workout session running, which defeats the sparse-sampling premise and will materially affect battery and UX. 

AFib History is useful mostly as a **contextual signal about Apple’s native cadence**, not as your primary data-acquisition mechanism. Apple Support says AFib History is intended for people aged 22+ with a physician diagnosis of AFib, that it generates weekly burden estimates, and that the watch must typically be worn at least 12 hours a day for 5 days a week to receive estimates. Apple’s public white paper snippet also indicates that tachogram cadence can increase versus baseline when irregular-rhythm notifications or AFib History are enabled, but AFib History remains a **retrospective estimate**, not an app-controlled continuous stream. In other words: AFib History can matter for native sample density in eligible users, but it is not a dependable calibration primitive for a general-market prototype. 

The bottom-line feasibility verdict is therefore straightforward. A strong prototype is feasible if you build it as:

1. **Watch-first calibration workouts** for dense HR and dense motion.
2. **Phone-first production ingestion** using HealthKit background delivery and sparse samples.
3. **Personalised imputation of latent recovery state** rather than literal continuous biometric reconstruction.
4. **Confidence-aware scoring**, so the model can abstain or widen uncertainty when sparse gaps get too large. 

## Swift and HealthKit architecture

### Runtime split between watch and iPhone

The cleanest architecture is a **watch-first sensor frontend** and an **iPhone-first data/backend frontend**.

During calibration, the Apple Watch should own the live workout session because that is where Apple exposes the densest public heart-rate and workout-time motion capabilities. Apple’s workout APIs also support mirrored sessions, and Apple shows that starting mirroring on Apple Watch can launch the companion iPhone app in the background and keep state in sync between the primary watch session and the mirrored phone session. This gives you a very practical pattern: let the watch collect; let the phone persist, feature-engineer, train, and score. 

During production, the watch should mostly return to native behaviour. The iPhone app becomes the durable ingestion engine, using HealthKit authorisation, background delivery, observer queries, and anchored queries to ingest heart rate, HRV SDNN, sleep samples, and active energy as they arrive. This lowers battery pressure on the watch and keeps the “sparse-native-sampling” premise intact. 

A practical module split is:

- `HealthAuthorizer`
- `CalibrationWorkoutManager` on watchOS
- `MotionCaptureService` on watchOS
- `WorkoutMirrorBridge` between watch and iPhone
- `HealthIngestionService` on iPhone
- `FeatureStore` backed by SwiftData/Core Data/SQLite
- `ModelTrainerService`
- `ModelInferenceService`
- `ScoreEngine` for your proprietary recovery/strain outputs

This split is not prescribed by Apple, but it aligns well with the documented separation between live workout collection, HealthKit queries, and mirrored workout sessions. 

### Calibration collection path

Calibration should use a workout category that honestly matches user behaviour but is broad enough to keep the workout session alive. `HKWorkoutSession` exists specifically to manage the workout lifecycle, and Apple documents that the session fine-tunes Apple Watch sensors and that all workout sessions generate high-frequency heart-rate samples. If you also need raw-ish movement signatures during calibration, start `CMBatchedSensorManager` only while the session is active. 

For live metrics during calibration, use `HKLiveWorkoutBuilder` and `HKLiveWorkoutDataSource`. Apple’s workout documentation and WWDC sessions show that the builder collects workout data live and saves the workout to HealthKit. For active energy in particular, Apple documents `activeEnergyBurned` as the energy burned due to physical activity, excluding resting energy, and notes that the system automatically records active-energy samples on Apple Watch. 

A representative watch-side skeleton looks like this:

```swift
import Foundation
import HealthKit
import CoreMotion

enum HKTypes {
    static let heartRate = HKObjectType.quantityType(forIdentifier: .heartRate)!
    static let hrvSDNN = HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!
    static let activeEnergy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)!
    static let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
    static let workout = HKObjectType.workoutType()
}

final class HealthAuthorizer {
    private let store = HKHealthStore()

    func requestAuthorisation(completion: @escaping (Result<Void, Error>) -> Void) {
        let read: Set<HKObjectType> = [
            HKTypes.heartRate,
            HKTypes.hrvSDNN,
            HKTypes.activeEnergy,
            HKTypes.sleep,
            HKTypes.workout
        ]

        let share: Set<HKSampleType> = [
            HKTypes.workout
        ]

        store.requestAuthorization(toShare: share, read: read) { ok, error in
            if let error { completion(.failure(error)); return }
            guard ok else {
                completion(.failure(NSError(domain: "HealthAuth", code: 1)))
                return
            }
            completion(.success(()))
        }
    }
}
```

```swift
import Foundation
import HealthKit
import CoreMotion

final class CalibrationWorkoutManager: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private let batchedSensors = CMBatchedSensorManager()

    func startCalibration() throws {
        var config = HKWorkoutConfiguration()
        config.activityType = .other
        config.locationType = .indoor

        let session = try HKWorkoutSession(healthStore: healthStore, configuration: config)
        let builder = session.associatedWorkoutBuilder()

        session.delegate = self
        builder.delegate = self
        builder.dataSource = HKLiveWorkoutDataSource(
            healthStore: healthStore,
            workoutConfiguration: config
        )

        self.session = session
        self.builder = builder

        let start = Date()
        session.startActivity(with: start)
        builder.beginCollection(withStart: start) { success, error in
            if !success { print("beginCollection error:", error as Any) }
        }

        startHighRateMotionIfAvailable()
    }

    private func startHighRateMotionIfAvailable() {
        guard #available(watchOS 10.0, *) else { return }

        // Illustrative only: Apple documents batched sensors as workout-centric.
        // Persist batches locally or forward compact summaries to the iPhone.
    }

    func stopCalibration() {
        let end = Date()
        session?.end()
        builder?.endCollection(withEnd: end) { [weak self] _, _ in
            self?.builder?.finishWorkout { workout, error in
                print("saved:", workout as Any, error as Any)
            }
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession,
                        didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState,
                        date: Date) {
        // Track running / paused / ended transitions for labelling.
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        print("Workout error:", error)
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder,
                        didCollectDataOf collectedTypes: Set<HKSampleType>) {
        for type in collectedTypes {
            guard let quantityType = type as? HKQuantityType else { continue }

            if quantityType == HKTypes.heartRate,
               let stats = workoutBuilder.statistics(for: quantityType),
               let value = stats.mostRecentQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute())) {
                // Append a dense HR point to your in-memory buffer.
                print("HR:", value)
            }

            if quantityType == HKTypes.activeEnergy,
               let stats = workoutBuilder.statistics(for: quantityType),
               let kcal = stats.sumQuantity()?.doubleValue(for: .kilocalorie()) {
                // Append cumulative or delta active energy.
                print("kcal:", kcal)
            }
        }
    }
}
```

Two implementation notes matter here. First, workout collection is the **dense HR path**; it is not guaranteed to be a dense HRV path. Second, if you need calibration-grade HRV labels beyond what Apple emits opportunistically, the safest fallback is to treat SDNN samples as sparse labels and train the model to infer a denser *recovery state* rather than a literal minute-by-minute HRV curve. That conclusion follows from Apple’s public HRV type being SDNN and from published evidence that HRV agreement and missing-data robustness degrade markedly during activity. 

### Production ingestion path

Production should be driven by **HealthKit background delivery** on iPhone. Apple documents a dedicated background-delivery entitlement for HealthKit, and the observer-query completion handler must be called after processing so HealthKit knows your app successfully received the update. The right pattern is: observer wakes the app, anchored query fetches the delta, anchor is persisted, features are updated, model inference runs on the newest windows, and only then is the observer completion handler called. 

A representative iPhone ingester looks like this:

```swift
import Foundation
import HealthKit

final class HealthIngestionService {

    private let healthStore = HKHealthStore()
    private let observedTypes: [HKSampleType] = [
        HKObjectType.quantityType(forIdentifier: .heartRate)!,
        HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!,
        HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)!,
        HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
    ]

    private var anchors: [String: HKQueryAnchor] = [:]

    func start() {
        for type in observedTypes {
            healthStore.enableBackgroundDelivery(for: type, frequency: .immediate) { success, error in
                if let error { print("Background delivery error:", error) }
                if !success { print("Background delivery not enabled for:", type.identifier) }
            }

            let observer = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
                guard let self else { completion(); return }
                if let error {
                    print("Observer error:", error)
                    completion()
                    return
                }

                self.fetchDelta(for: type) {
                    completion()
                }
            }

            healthStore.execute(observer)
        }
    }

    private func fetchDelta(for type: HKSampleType, done: @escaping () -> Void) {
        let key = type.identifier
        let anchor = anchors[key]

        let query = HKAnchoredObjectQuery(type: type,
                                          predicate: nil,
                                          anchor: anchor,
                                          limit: HKObjectQueryNoLimit) { [weak self] _, samples, deleted, newAnchor, error in
            guard let self else { done(); return }
            defer { done() }

            if let error {
                print("Anchor query error:", error)
                return
            }

            self.anchors[key] = newAnchor
            self.persist(samples: samples ?? [], deleted: deleted ?? [], type: type)
            self.updateFeatureWindows(type: type)
            self.runInferenceIfNeeded()
        }

        healthStore.execute(query)
    }

    private func persist(samples: [HKSample], deleted: [HKDeletedObject], type: HKSampleType) {
        // Store raw samples + UUIDs + source/device metadata.
    }

    private func updateFeatureWindows(type: HKSampleType) {
        // Recompute rolling features only for affected windows.
    }

    private func runInferenceIfNeeded() {
        // Predict HR / SDNN latent windows and refresh score tiles.
    }
}
```

For **sleep**, use `sleepAnalysis` category samples as lagged recovery features, not as live control signals. Apple’s HealthKit sleep-stage model writes category samples for REM, core, and deep stage periods, and the WWDC guidance is to represent one sample for each continuous period in a given stage. That is perfect for “previous night’s sleep architecture”, “deep sleep minutes”, “last sleep end”, and “sleep debt”, but it is not a real-time control stream for daytime inference. 

For **active energy**, use two paths: write-time or workout-time live builder statistics during calibration, and statistics/anchored queries on iPhone during production. Apple’s modern query-descriptor APIs support `result(for:)` for a snapshot and `results(for:)` as an `AsyncSequence` when you want ongoing statistics updates. 

### Recommended storage schema

Persist three layers of data:

1. **Raw sample layer**  
   Every `HKSample` with UUID, start/end date, quantity/category value, source revision, device metadata, and any useful metadata keys such as heart-rate motion context. Apple notes that heart-rate samples may include motion-context information through `HKMetadataKeyHeartRateMotionContext`, which is valuable as an explicit feature rather than forcing the model to infer whether a point was taken at rest or during movement. 

2. **Windowed feature layer**  
   Fixed windows such as 1 minute, 5 minutes, 15 minutes, 1 hour. Each row should contain forward-filled sparse observables, time-since-last-observation fields, rolling activity features, circadian fields, and sleep-derived lag features.

3. **Model artefact layer**  
   Versioned Core ML model package, scaler parameters, personal baseline stats, confidence calibration parameters, and model provenance.

The iPhone should own persistent storage and training artefacts. The watch should keep only a compact rolling cache for live workout UX and temporary offline buffering. That mirrors Apple’s multidevice workout guidance and keeps heavy lifting off the watch. 

## Feature engineering for sparse-to-dense inference

The most important design choice is to treat this as a **masked multivariate time-series problem**. The model should not only see “last heart rate” and “last HRV”; it should also see **how stale** each observation is. Modern imputation papers repeatedly show that missingness pattern itself carries useful signal, and wearable HRV work shows that missing data materially changes metric stability, especially during activity. 

A practical target grid is:

- **HR reconstruction**: 15-second or 1-minute windows.
- **HRV reconstruction**: 5-minute or 15-minute windows expressed as SDNN-like target values.
- **Downstream score cadence**: 15-minute readiness/recovery updates; daily recovery summary on wake; rolling strain score during waking hours.

That target design is more defensible than chasing a second-by-second HRV curve because Apple’s public HRV output is SDNN-based and opportunistic, and both validation and missing-data studies show that HRV is more brittle than raw heart rate under real-world wearable conditions. 

The feature set should have five groups.

### Sparse biometric state

This group should include:

- last observed HR
- time since last HR observation
- short-term HR slope estimated from the last two or three observations
- exponentially weighted moving averages of observed HR
- last observed SDNN
- time since last SDNN observation
- rolling personal z-scores for both HR and SDNN
- heart-rate motion context when available

The key idea is that the model learns “what one stale HR point means at this time of day for this person”, not just “what HR equals numerically”. Apple explicitly notes that heart-rate samples may carry motion context, and Apple’s public HRV type is SDNN. 

### Movement and activity context

During calibration, use richer movement features because the watch can legally and efficiently stream motion inside a workout session. Outside workouts, rely on lower-rate activity proxies rather than pretending you still have raw IMU access. The feature family should include:

- recent active energy deltas
- step count and step cadence if available
- motion variance, jerk, and spectral energy during calibration workouts
- activity-zone flags such as sedentary / light / moderate / vigorous
- workout active/inactive state
- recent heart-rate recovery after workout end

The reason to give movement such prominence is twofold: Apple’s documented motion API is workout-centric, and missing-data studies on Apple Watch-derived HRV identify motion artefacts and burst losses as a major source of HRV degradation. 

### Circadian and behavioural context

Circadian structure is essential because a sparse HR reading at 03:00 and the same sparse HR reading at 15:00 imply very different latent states. At minimum, include:

- hour-of-day sine/cosine
- weekday/weekend
- time since wake
- time since last meal/workout if you can capture those events
- local night/day indicator
- recent nap flag

This recommendation is reinforced by both wearable heart-rate modelling work, which benefits from personalised context, and Apple’s own sleep- and AFib-history design, both of which are fundamentally time-of-day dependent. 

### Sleep-derived recovery context

Use the previous night’s sleep architecture as a first-class input into daytime reconstruction. The most useful features are:

- total sleep duration
- sleep onset and wake time
- REM / core / deep duration
- wake-after-sleep-onset
- rolling sleep debt across 3–7 days
- whether the current inference window is inside the person’s habitual sleep window

Apple documents that sleep stages are saved as `sleepAnalysis` category samples with REM, core, and deep stage values, and that they are accessible via HealthKit. These become extremely strong priors for morning recovery estimation. 

### Personal baseline and reliability features

Because your entire thesis is personalisation, every window should also carry baseline features:

- 7-day resting HR median
- 7-day SDNN median or morning SDNN baseline
- 28-day baseline if available
- fitness/load proxy from recent active energy and workouts
- calibration coverage ratio
- sampling-density score for the last 6/12/24 hours

This is the set that allows the same nominal observation to mean different things for different users. Apple’s own personalised heart-rate-response research is highly relevant here: the central result is that individual heart-rate dynamics are learnable and clinically meaningful when modelled as personalised responses to activity and context. 

A compact window schema might look like this:

```text
x_t = [
  hr_last, hr_dt_minutes, hr_slope_30m,
  sdnn_last, sdnn_dt_minutes,
  active_energy_5m, active_energy_60m,
  step_count_5m, step_rate_5m,
  motion_var_10s, jerk_10s,               # calibration only, or when available
  sleep_total_prev_night, rem_prev_night,
  deep_prev_night, time_since_wake,
  circadian_sin, circadian_cos,
  weekday_onehot,
  baseline_rhr_7d, baseline_sdnn_7d,
  density_score_6h, density_score_24h
]
```

For the model output, prefer **multi-head prediction**:

- predicted dense HR window
- predicted SDNN window
- confidence / uncertainty
- optional latent “autonomic stress state”

That structure is much easier to carry into a future score engine than a single opaque number.

## Model selection and Core ML deployment

### Random forest

A localised random forest is the best **engineering baseline**. Scikit-learn documents that random forests fit many decision trees on subsamples and average predictions to improve predictive accuracy and control over-fitting, and Apple’s Core ML tooling supports tree ensembles and direct conversion from supported scikit-learn regressors/pipelines. For a short per-user calibration window, a forest handles non-linear interactions among “time since last HR”, “last SDNN”, “active energy”, and “circadian phase” extremely well without sequence-training complexity. That is partly a source-backed property of forests and partly an engineering inference for your specific data shape. 

Its main weaknesses are equally important. A forest has no native sequential memory beyond the lag features you hand-engineer, and Core ML’s documented **updatable** model categories are neural networks, pipelines, and nearest neighbours, not tree ensembles. So if you want “ship a base model, then tune it on-device with each user’s calibration data using `MLUpdateTask`”, a plain random forest is a weak fit. It is strongest when you train the user-specific forest on iPhone after calibration and then deploy that frozen personalised forest for inference. 

Use a random forest when:

- you want the fastest path to a reliable prototype
- your window features are mostly tabular summaries rather than long raw sequences
- you want strong interpretability via permutation importance / SHAP-style analysis
- you are happy to retrain on iPhone and redeploy a frozen personal model package

### LSTM

LSTM is the best candidate when you want the model itself to learn short- and medium-range temporal structure instead of hand-crafting all lags. The original LSTM paper introduced the architecture specifically to address decaying error flow and long-range dependency learning, and later surveys still describe LSTMs as a strong tool for non-linear sequential dynamics. In your case, that means an LSTM can learn relationships like “a rising HR plus fragmented sleep plus suppressed recent SDNN implies a different latent recovery trajectory than the same HR rise after deep sleep”. 

The trade-off is operational. Training is heavier, sequence batching is fussier, and small per-user datasets can overfit more easily than a forest unless you regularise hard or pretrain a population model and then personalise only a small head. Core ML can represent recurrent and sequence-style models, and Apple’s sequence/state docs make this class viable on device, but from a product standpoint the right place for LSTM inference is usually the **companion iPhone**, not the watch, unless the model is tiny and the window is short. 

Use an LSTM when:

- you want personalised sequential dynamics, not just local tabular regression
- you can train or at least fine-tune on iPhone
- you are willing to maintain a richer ML pipeline
- you want better robustness to irregular observation patterns than a forest usually gets from feature engineering alone

### Transformer-based time-series model

A Transformer becomes attractive only after you have already proved product value with a simpler model. The original Transformer work emphasised shorter paths for long-range dependencies and better parallelisability than recurrent models, and time-series surveys identify the ability to capture long-range temporal dependencies and cross-feature interactions as the main reason Transformers became attractive for time-series modelling. Apple’s current Core ML stack also explicitly highlights efficient transformer operations and stateful models, which makes phone-side deployment far more realistic than it used to be. 

However, this is also the model family with the heaviest practical cost. Time-series Transformer surveys discuss both strengths and limitations, and the operational limitations matter a great deal on Apple Watch-class hardware: bigger memory footprint, more tuning burden, and more care needed around state management and compression. For your use-case, a Transformer makes sense only if you later expand the feature space to include many parallel channels, long context windows, and possibly multimodal regimes such as sleep-history embeddings plus workout-history embeddings plus sparse vitals. It is far more compelling on iPhone than on watchOS. 

Use a Transformer when:

- you have moved beyond a prototype into a serious phone-first ML stack
- you need long-range context across many hours or days
- you can justify compression, profiling, and more expensive model maintenance

### Recommended model path

A practical build order is:

- **Phase one**: personalised random forest regressor on iPhone, frozen after calibration
- **Phase two**: small LSTM or GRU on iPhone, still watch-assisted for data collection
- **Phase three**: only consider a compact Transformer if population pretraining plus long context materially improves recovery ranking and not just RMSE

For this particular product, my recommendation is **random forest first, LSTM second, Transformer later if ever**. The forest will tell you whether the hypothesis itself is good; the LSTM will tell you whether there is enough temporal structure to justify sequence modelling; and the Transformer should be a scale-up step, not a starting point. 

## Python blueprint

The script below intentionally mirrors the architecture above:

- it creates a **dense calibration ground truth**
- it synthesises a **sparse Apple-Watch-like observation layer**
- it builds **windowed features from sparse observations**
- it trains a **RandomForestRegressor** to reconstruct a denser SDNN target
- it reports error on held-out days

It is a baseline, not a physiological model. In production, you would replace the synthetic columns with HealthKit exports or mirrored-session logs, and you would almost certainly train per user. Scikit-learn is chosen here because it matches the recommended prototype baseline and converts cleanly into Core ML tree ensembles. 

```python
# personalised_predictive_upsampling_baseline.py

from __future__ import annotations

from dataclasses import dataclass
from typing import Tuple, List

import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestRegressor
from sklearn.metrics import mean_absolute_error, mean_squared_error


@dataclass
class PersonParams:
    baseline_hr: float
    baseline_sdnn: float
    circadian_hr_amp: float
    circadian_sdnn_amp: float
    fitness: float
    seed: int = 42


def make_person(seed: int = 42) -> PersonParams:
    rng = np.random.default_rng(seed)
    return PersonParams(
        baseline_hr=float(rng.normal(60, 4)),
        baseline_sdnn=float(rng.normal(48, 8)),
        circadian_hr_amp=float(rng.uniform(5, 10)),
        circadian_sdnn_amp=float(rng.uniform(8, 16)),
        fitness=float(rng.uniform(0.8, 1.2)),
        seed=seed,
    )


def simulate_calibration_ground_truth(
    start: str = "2026-01-01",
    days: int = 14,
    freq: str = "1min",
    person: PersonParams | None = None,
) -> pd.DataFrame:
    """
    Simulate a dense per-minute ground-truth stream for:
      - heart rate (hr_true)
      - SDNN-like HRV (sdnn_true)
      - motion/activity proxies

    This is synthetic and only meant to prototype the pipeline.
    """
    if person is None:
        person = make_person()

    rng = np.random.default_rng(person.seed)
    idx = pd.date_range(start=start, periods=days * 24 * 60, freq=freq, inclusive="left")
    df = pd.DataFrame(index=idx)
    df.index.name = "timestamp"

    minute_of_day = df.index.hour * 60 + df.index.minute
    hour = df.index.hour

    # Circadian basis
    df["circ_sin"] = np.sin(2 * np.pi * minute_of_day / 1440.0)
    df["circ_cos"] = np.cos(2 * np.pi * minute_of_day / 1440.0)

    # Simple sleep schedule prior: asleep roughly 23:00-07:00
    df["is_sleep"] = ((hour >= 23) | (hour < 7)).astype(int)

    # Random workout bursts during the day
    df["is_workout"] = 0
    daily_dates = pd.date_range(df.index.min().normalize(), periods=days, freq="1D")
    for day in daily_dates:
        if rng.random() < 0.7:
            start_minute = int(rng.integers(7 * 60, 20 * 60))
            duration = int(rng.integers(25, 70))
            start_ts = day + pd.Timedelta(minutes=start_minute)
            end_ts = start_ts + pd.Timedelta(minutes=duration)
            df.loc[(df.index >= start_ts) & (df.index < end_ts), "is_workout"] = 1

    # Motion proxy: low during sleep, moderate by day, high during workouts
    noise_motion = rng.normal(0, 0.12, size=len(df))
    df["motion_mag"] = (
        0.08
        + 0.18 * (1 - df["is_sleep"])
        + 1.25 * df["is_workout"]
        + 0.10 * np.maximum(0, df["circ_sin"])
        + noise_motion
    ).clip(lower=0)

    # Active energy proxy (kcal/min), cumulative activity signal
    df["active_energy"] = (
        0.03
        + 0.8 * df["motion_mag"]
        + 0.05 * rng.normal(size=len(df))
    ).clip(lower=0)

    # Step-rate-like proxy
    df["step_rate"] = (
        2
        + 65 * df["motion_mag"]
        + 4 * rng.normal(size=len(df))
    ).clip(lower=0)

    # Heart rate ground truth
    df["hr_true"] = (
        person.baseline_hr
        + person.circadian_hr_amp * np.maximum(0, df["circ_sin"])
        - 4.5 * df["is_sleep"]
        + 18 * df["motion_mag"] * person.fitness
        + 2.0 * rng.normal(size=len(df))
    ).clip(lower=42, upper=190)

    # SDNN-like ground truth:
    # higher during sleep/recovery, lower during motion and high HR
    df["sdnn_true"] = (
        person.baseline_sdnn
        - 0.38 * (df["hr_true"] - person.baseline_hr)
        + person.circadian_sdnn_amp * (-df["circ_sin"])
        + 11 * df["is_sleep"]
        - 12 * df["motion_mag"]
        + 2.8 * rng.normal(size=len(df))
    ).clip(lower=8, upper=130)

    # Recover from heavy workouts with a mild suppressive tail
    workout_tail = (
        df["is_workout"]
        .rolling(240, min_periods=1)
        .max()
        .shift(1)
        .fillna(0)
    )
    df["sdnn_true"] = (df["sdnn_true"] - 4.0 * workout_tail).clip(lower=8, upper=130)

    return df


def sample_sparse_observations(
    df: pd.DataFrame,
    hr_interval_min: int = 10,
    hrv_interval_min: int = 60,
    seed: int = 123,
) -> pd.DataFrame:
    """
    Create a sparse observation layer to mimic production-like Apple Watch inputs:
      - HR observed periodically and a bit more often during movement/workouts
      - SDNN observed much less often and mostly when less active / sleeping
    """
    rng = np.random.default_rng(seed)
    out = df.copy()

    base_hr_mask = (np.arange(len(out)) % hr_interval_min == 0)
    hr_extra_mask = (
        (out["motion_mag"].values > 0.9) & (rng.random(len(out)) < 0.20)
    )
    hr_mask = base_hr_mask | hr_extra_mask

    base_hrv_mask = (np.arange(len(out)) % hrv_interval_min == 0)
    hrv_extra_sleep_mask = (
        (out["is_sleep"].values == 1) & (rng.random(len(out)) < 0.08)
    )
    hrv_rest_mask = (
        (out["motion_mag"].values < 0.2) & (rng.random(len(out)) < 0.02)
    )
    hrv_mask = base_hrv_mask | hrv_extra_sleep_mask | hrv_rest_mask

    out["hr_obs"] = np.where(hr_mask, out["hr_true"], np.nan)
    out["sdnn_obs"] = np.where(hrv_mask, out["sdnn_true"], np.nan)

    return out


def _minutes_since_last_observation(series: pd.Series) -> pd.Series:
    seen = series.notna()
    group_id = seen.cumsum()
    mins = series.groupby(group_id).cumcount()
    mins = mins.where(~seen, 0)
    return mins.astype(float)


def build_features_from_sparse(df_sparse: pd.DataFrame) -> Tuple[pd.DataFrame, List[str]]:
    """
    Feature engineering from sparse observations only.
    Ground truth columns remain attached for training / evaluation.
    """
    df = df_sparse.copy()

    # Forward-fill sparse inputs
    df["hr_last"] = df["hr_obs"].ffill()
    df["sdnn_last"] = df["sdnn_obs"].ffill()

    # Initial fill with personal medians from observed data
    df["hr_last"] = df["hr_last"].fillna(df["hr_obs"].median())
    df["sdnn_last"] = df["sdnn_last"].fillna(df["sdnn_obs"].median())

    # Time-since-last-observed features
    df["hr_dt_min"] = _minutes_since_last_observation(df["hr_obs"])
    df["sdnn_dt_min"] = _minutes_since_last_observation(df["sdnn_obs"])

    # Sparse-observation lag/slope proxies
    df["hr_last_5"] = df["hr_last"].shift(5).bfill()
    df["hr_slope_5m"] = (df["hr_last"] - df["hr_last_5"]) / 5.0

    df["sdnn_last_30"] = df["sdnn_last"].shift(30).bfill()
    df["sdnn_slope_30m"] = (df["sdnn_last"] - df["sdnn_last_30"]) / 30.0

    # Rolling context from activity streams
    df["motion_mean_5m"] = df["motion_mag"].rolling(5, min_periods=1).mean()
    df["motion_std_5m"] = df["motion_mag"].rolling(5, min_periods=1).std().fillna(0)

    df["energy_sum_5m"] = df["active_energy"].rolling(5, min_periods=1).sum()
    df["energy_sum_60m"] = df["active_energy"].rolling(60, min_periods=1).sum()

    df["steps_sum_5m"] = df["step_rate"].rolling(5, min_periods=1).sum()
    df["steps_sum_60m"] = df["step_rate"].rolling(60, min_periods=1).sum()

    # Sleep-derived rolling context
    df["sleep_minutes_12h"] = df["is_sleep"].rolling(12 * 60, min_periods=1).sum()
    df["time_since_wake"] = _time_since_wake(df["is_sleep"])

    # Per-user adaptive baselines
    df["baseline_hr_24h"] = df["hr_last"].rolling(24 * 60, min_periods=60).median().bfill()
    df["baseline_sdnn_24h"] = df["sdnn_last"].rolling(24 * 60, min_periods=60).median().bfill()

    df["hr_z"] = (df["hr_last"] - df["baseline_hr_24h"]) / (
        df["hr_last"].rolling(24 * 60, min_periods=60).std().replace(0, np.nan).bfill().fillna(1.0)
    )
    df["sdnn_z"] = (df["sdnn_last"] - df["baseline_sdnn_24h"]) / (
        df["sdnn_last"].rolling(24 * 60, min_periods=60).std().replace(0, np.nan).bfill().fillna(1.0)
    )

    feature_cols = [
        "circ_sin", "circ_cos",
        "is_sleep", "is_workout",
        "hr_last", "hr_dt_min", "hr_slope_5m", "hr_z",
        "sdnn_last", "sdnn_dt_min", "sdnn_slope_30m", "sdnn_z",
        "motion_mean_5m", "motion_std_5m",
        "energy_sum_5m", "energy_sum_60m",
        "steps_sum_5m", "steps_sum_60m",
        "sleep_minutes_12h", "time_since_wake",
        "baseline_hr_24h", "baseline_sdnn_24h",
    ]

    return df, feature_cols


def _time_since_wake(is_sleep: pd.Series) -> pd.Series:
    """
    Minutes since last transition from sleep -> wake.
    """
    awake = 1 - is_sleep.astype(int)
    wake_transition = ((awake == 1) & (awake.shift(1, fill_value=0) == 0)).astype(int)
    group = wake_transition.cumsum()
    mins = awake.groupby(group).cumcount()
    mins = mins.where(awake == 1, 0)
    return mins.astype(float)


def train_holdout_split(df: pd.DataFrame, holdout_days: int = 3) -> Tuple[pd.DataFrame, pd.DataFrame]:
    cutoff = df.index.max() - pd.Timedelta(days=holdout_days)
    train_df = df[df.index <= cutoff].copy()
    test_df = df[df.index > cutoff].copy()
    return train_df, test_df


def fit_random_forest(
    train_df: pd.DataFrame,
    test_df: pd.DataFrame,
    feature_cols: List[str],
    target_col: str = "sdnn_true",
) -> Tuple[RandomForestRegressor, pd.DataFrame]:
    X_train = train_df[feature_cols].values
    y_train = train_df[target_col].values

    X_test = test_df[feature_cols].values
    y_test = test_df[target_col].values

    model = RandomForestRegressor(
        n_estimators=300,
        max_depth=12,
        min_samples_leaf=4,
        random_state=7,
        n_jobs=-1,
    )
    model.fit(X_train, y_train)

    pred = model.predict(X_test)
    result = test_df.copy()
    result["pred_sdnn"] = pred

    rmse = mean_squared_error(y_test, pred, squared=False)
    mae = mean_absolute_error(y_test, pred)

    print(f"Holdout RMSE (SDNN): {rmse:.2f} ms")
    print(f"Holdout MAE  (SDNN): {mae:.2f} ms")

    # Optional: compare against naive carry-forward baseline
    naive = result["sdnn_last"].values
    naive_rmse = mean_squared_error(y_test, naive, squared=False)
    naive_mae = mean_absolute_error(y_test, naive)

    print(f"Naive carry-forward RMSE: {naive_rmse:.2f} ms")
    print(f"Naive carry-forward MAE : {naive_mae:.2f} ms")

    return model, result


def main() -> None:
    # 1) Dense calibration truth
    person = make_person(seed=11)
    dense = simulate_calibration_ground_truth(days=14, person=person)

    # 2) Create sparse production-like observations from the dense stream
    sparse = sample_sparse_observations(
        dense,
        hr_interval_min=10,
        hrv_interval_min=60,
        seed=101,
    )

    # 3) Build features from sparse observations only
    feat_df, feature_cols = build_features_from_sparse(sparse)

    # 4) Hold out the last few days to test generalisation across time
    train_df, test_df = train_holdout_split(feat_df, holdout_days=3)

    # 5) Train baseline imputer
    model, result = fit_random_forest(
        train_df=train_df,
        test_df=test_df,
        feature_cols=feature_cols,
        target_col="sdnn_true",
    )

    # 6) Show the most important features
    importance = pd.Series(model.feature_importances_, index=feature_cols).sort_values(ascending=False)
    print("\nTop feature importances:")
    print(importance.head(12).to_string())

    # 7) Example output for later plotting or Core ML export
    preview = result[["hr_obs", "sdnn_obs", "sdnn_true", "pred_sdnn", "is_sleep", "is_workout"]].head(20)
    print("\nPreview:")
    print(preview.to_string())


if __name__ == "__main__":
    main()
```

For a real training pipeline, replace the synthetic input channels as follows:

- `hr_obs` ← `HKQuantityTypeIdentifier.heartRate`
- `sdnn_obs` ← `HKQuantityTypeIdentifier.heartRateVariabilitySDNN`
- `active_energy` ← `HKQuantityTypeIdentifier.activeEnergyBurned`
- `is_sleep` and sleep-stage features ← `sleepAnalysis`
- `motion_mag` / `step_rate` ← workout-time batched motion during calibration, and lower-rate activity proxies during production

That mapping is directly aligned with Apple’s public HealthKit and motion APIs described earlier. 

If you want to move the trained scikit-learn regressor toward an iOS prototype, there are two practical next steps:

1. export it to Core ML as a tree ensemble for fast frozen inference; or  
2. use this script purely as a research baseline, then train a tiny PyTorch LSTM and convert that via `coremltools` once you know the problem is worth sequence modelling. Apple documents both scikit-learn conversion and direct PyTorch conversion paths. 

## Validation strategy and limitations

Your validation should be designed around **product utility**, not just imputation error. At the model level, track RMSE and MAE for HR and SDNN. At the product level, track:

- morning recovery-score rank correlation versus calibration truth
- agreement in day classification such as low / normal / high strain
- stability under sparse gaps
- calibration of the confidence score
- user-level drift after the first two weeks

This matters because wearable HRV literature shows that error tolerance is highly domain-specific: time-domain measures can remain fairly stable under some missingness regimes, but frequency-domain metrics break much earlier, and activity worsens robustness substantially. 

The most important product safeguard is an **abstention policy**. If the last HR point is too stale, if the last SDNN point is too stale, if the user removed the watch for a large part of the day, or if the recent pattern is far outside the calibration distribution, do not pretend the score is equally trustworthy. Emit a confidence band, degrade gracefully, or show “insufficient signal”. That is the correct response to both the missing-data literature and Apple Watch HRV validation results. 

A good development sequence is:

- start with **overnight / morning recovery only**
- then add **daytime rolling recovery**
- then add **strain accumulation**
- only after that attempt a continuously updating composite score

Recovery is easier because sleep-stage features, lower movement, and higher signal stability make the inference problem materially cleaner than mid-workout or daytime HRV estimation. Apple explicitly stores sleep-stage samples in HealthKit, and real-world smartwatch HRV evidence consistently shows better agreement at rest than during activity. 

## Open questions and limitations

The largest unresolved technical question is **how dense your Apple-Watch-only HRV label can realistically be during calibration**. Apple clearly exposes dense heart rate during workouts, but public evidence for equivalently dense public SDNN emission during workouts is much weaker. If your prototype absolutely requires higher-density HRV labels than HealthKit naturally emits, you may need to redefine the target as a latent recovery state, or use a reference sensor during calibration for research-only benchmarking. 

A second limitation is that **continuous high-rate motion in production is not a public watchOS background primitive** in the way many teams assume. Apple’s documented high-rate batched sensor access is workout-centric, so production mode should be designed around sparse HealthKit samples and lightweight activity proxies rather than a hidden continuous IMU recorder. 

A third limitation is cohort generality. AFib History is not a generic developer tool; it is a user-facing feature with eligibility and wear-time constraints, and its weekly burden estimate should be treated as contextual metadata rather than the backbone of the prototype. 

Taken together, those limitations do not invalidate the concept. They simply point to the right first version: **personalised, confidence-aware reconstruction of a denser recovery state from sparse Apple Watch biometrics, trained from workout-based HR calibration plus opportunistic HRV, sleep, and activity context**. That is both technically defensible and well aligned with the public Apple stack available today. 


