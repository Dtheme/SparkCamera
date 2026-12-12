import Foundation

public enum SCError: LocalizedError {
    case captureDeviceNotFound
    case photoAccess
    case error(String)

    public var errorDescription: String? {
        switch self {
        case .captureDeviceNotFound: return "当前无法使用相机。"
        case .photoAccess: return "请在系统设置中允许 SparkCamera 添加照片。"
        case .error(let message): return message
        }
    }
}
