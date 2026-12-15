import Foundation
import HealthExportCore

/// 假数据：域名一律使用保留域 example.com / .home.arpa 风格的占位，不含任何真实地址。
enum PrototypeFixtures {
    struct Bundle {
        var destinations: [DestinationDisplay]
        var automations: [AutomationDisplay]
        var runs: [RunRecordDisplay]
    }

    static func make(scenario: PrototypeScenario, now: Date) -> Bundle {
        switch scenario {
        case .empty, .loading:
            Bundle(destinations: [], automations: [], runs: [])
        case .normal, .failing, .permissionDenied:
            populated(scenario: scenario, now: now)
        }
    }

    private static func populated(scenario: PrototypeScenario, now: Date) -> Bundle {
        let ha = DestinationDisplay(
            name: "家里的 Home Assistant", kind: .homeAssistant,
            endpoint: "https://ha.example.com", lastCheck: now.addingTimeInterval(-600), reachable: true
        )
        let influx = DestinationDisplay(
            name: "InfluxDB 接收端", kind: .restAPI,
            endpoint: "https://ingest.example.com/v1/health",
            lastCheck: now.addingTimeInterval(-3600), reachable: scenario != .failing
        )
        let drive = DestinationDisplay(name: "iCloud 云盘备份", kind: .iCloudDrive, endpoint: "Health Export/Daily")

        let failing = scenario == .failing
        let vitals = AutomationDisplay(
            name: "生命体征 → HA", destinationID: ha.id,
            metrics: ["心率", "静息心率", "HRV", "血氧"], aggregation: .hour,
            lastSuccess: now.addingTimeInterval(-18 * 60), lastTrigger: .backgroundDelivery
        )
        let activity = AutomationDisplay(
            name: "活动与睡眠 → InfluxDB", destinationID: influx.id,
            metrics: ["步数", "活动能量", "睡眠"], aggregation: .day,
            lastSuccess: now.addingTimeInterval(failing ? -26 * 3600 : -2 * 3600),
            lastTrigger: .bgTask, backlogCount: failing ? 1284 : 0,
            consecutiveFailures: failing ? 3 : 0, lastError: failing ? .authFailed : nil
        )
        let workouts = AutomationDisplay(
            name: "训练 GPX 归档", destinationID: drive.id, metrics: ["训练", "路线"],
            format: .gpx, aggregation: .raw,
            lastSuccess: now.addingTimeInterval(-9 * 3600), lastTrigger: .watchWorkoutEnded, backlogCount: 2
        )

        var runs: [RunRecordDisplay] = []
        for step in 0 ..< 6 {
            runs.append(RunRecordDisplay(
                automationID: vitals.id, startedAt: now.addingTimeInterval(Double(-18 - step * 45) * 60),
                duration: 0.8 + Double(step) * 0.1, trigger: step == 2 ? .bgTask : .backgroundDelivery,
                outcome: step == 4 ? .skippedEmpty : .succeeded,
                recordCount: step == 4 ? 0 : 40 + step * 7, bytes: step == 4 ? 0 : 9800 + step * 900,
                revisedBuckets: step == 1 ? 2 : 0
            ))
        }
        if failing {
            for step in 0 ..< 3 {
                runs.append(RunRecordDisplay(
                    automationID: activity.id, startedAt: now.addingTimeInterval(Double(-30 - step * 95) * 60),
                    duration: 0.6, trigger: .bgTask, outcome: .failed, error: .authFailed, httpStatus: 401
                ))
            }
            runs.append(RunRecordDisplay(
                automationID: activity.id, startedAt: now.addingTimeInterval(-6 * 3600), duration: 30,
                trigger: .bgTask, outcome: .failed, error: .timeout
            ))
        }
        runs.append(RunRecordDisplay(
            automationID: activity.id, startedAt: now.addingTimeInterval(failing ? -26 * 3600 : -2 * 3600),
            duration: 3.2, trigger: .bgTask, outcome: .succeeded, recordCount: 1032, bytes: 214_000, revisedBuckets: 3
        ))
        runs.append(RunRecordDisplay(
            automationID: workouts.id, startedAt: now.addingTimeInterval(-9 * 3600), duration: 2.1,
            trigger: .watchWorkoutEnded, outcome: .succeeded, recordCount: 1, bytes: 412_000
        ))
        runs.append(RunRecordDisplay(
            automationID: workouts.id, startedAt: now.addingTimeInterval(-3 * 86400), duration: 48,
            trigger: .backfill, outcome: .succeeded, recordCount: 214, bytes: 61_000_000
        ))
        return Bundle(destinations: [ha, influx, drive], automations: [vitals, activity, workouts], runs: runs)
    }
}
