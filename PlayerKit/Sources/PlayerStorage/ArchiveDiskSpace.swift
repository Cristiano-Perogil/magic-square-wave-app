import Foundation

package enum ArchiveDiskSpace {
    package enum Failure: LocalizedError {
        case unavailable, insufficient

        package var errorDescription: String? {
            switch self {
            case .unavailable: "Não foi possível verificar o armazenamento do dispositivo."
            case .insufficient: "Espaço insuficiente no dispositivo para baixar ou importar este álbum."
            }
        }
    }

    package static func available(at directory: URL) throws -> Int64 {
        let values = try? directory.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
        ])
        guard let bytes = values?.volumeAvailableCapacityForImportantUsage
            ?? values?.volumeAvailableCapacity.map(Int64.init), bytes >= 0 else {
            throw Failure.unavailable
        }
        return bytes
    }

    package static func require(_ bytes: Int64, available: Int64) throws {
        guard bytes <= available else { throw Failure.insufficient }
    }

    static func require(_ bytes: Int64, at directory: URL) throws {
        guard bytes > 0 else { return }
        try require(bytes, available: available(at: directory))
    }
}
