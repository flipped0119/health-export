import Foundation

public struct SerializedExport: Sendable, Equatable {
    public var data: Data
    public var contentType: String
    public var fileExtension: String

    public init(data: Data, contentType: String, fileExtension: String) {
        self.data = data
        self.contentType = contentType
        self.fileExtension = fileExtension
    }
}

public enum ExportSerializationError: Error, Sendable, Equatable {
    case encodingFailed
    case noWorkoutRoutesForGPX
}

public enum HealthExportSerializer {
    public static func serialize(
        _ payload: HealthExportPayload,
        format: ExportFormat
    ) throws -> SerializedExport {
        switch format {
        case .jsonV2:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(payload)
            return SerializedExport(
                data: data,
                contentType: "application/json",
                fileExtension: "json"
            )
        case .csv:
            let csv = renderCSV(payload)
            guard let data = csv.data(using: .utf8) else {
                throw ExportSerializationError.encodingFailed
            }
            return SerializedExport(
                data: data,
                contentType: "text/csv; charset=utf-8",
                fileExtension: "csv"
            )
        case .gpx:
            let gpx = try renderGPX(payload)
            guard let data = gpx.data(using: .utf8) else {
                throw ExportSerializationError.encodingFailed
            }
            return SerializedExport(
                data: data,
                contentType: "application/gpx+xml",
                fileExtension: "gpx"
            )
        }
    }

    private static func renderCSV(_ payload: HealthExportPayload) -> String {
        let formatter = ISO8601DateFormatter()
        var lines: [String] = ["metric,units,date,qty,min,avg,max,source"]
        for series in payload.data.metrics {
            for point in series.data {
                let fields: [String] = [
                    escapeCSV(series.name),
                    escapeCSV(series.units),
                    formatter.string(from: point.date),
                    formatOptionalDouble(point.qty),
                    formatOptionalDouble(point.min),
                    formatOptionalDouble(point.avg),
                    formatOptionalDouble(point.max),
                    escapeCSV(point.source ?? ""),
                ]
                lines.append(fields.joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func renderGPX(_ payload: HealthExportPayload) throws -> String {
        let workoutsWithRoutes = payload.data.workouts.filter { !$0.route.isEmpty }
        guard !workoutsWithRoutes.isEmpty else {
            throw ExportSerializationError.noWorkoutRoutesForGPX
        }
        let formatter = ISO8601DateFormatter()
        var lines: [String] = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
            "<gpx version=\"1.1\" creator=\"HealthExport\" xmlns=\"http://www.topografix.com/GPX/1/1\">",
        ]
        for workout in workoutsWithRoutes {
            lines.append("  <trk>")
            lines.append("    <name>\(escapeXML(workout.name))</name>")
            lines.append("    <trkseg>")
            for point in workout.route {
                lines.append("      <trkpt lat=\"\(point.latitude)\" lon=\"\(point.longitude)\">")
                if let altitude = point.altitude {
                    lines.append("        <ele>\(altitude)</ele>")
                }
                lines.append("        <time>\(formatter.string(from: point.timestamp))</time>")
                lines.append("      </trkpt>")
            }
            lines.append("    </trkseg>")
            lines.append("  </trk>")
        }
        lines.append("</gpx>")
        return lines.joined(separator: "\n") + "\n"
    }

    private static func formatOptionalDouble(_ value: Double?) -> String {
        guard let value else { return "" }
        return String(value)
    }

    private static func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private static func escapeXML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
