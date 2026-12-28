import Foundation

enum TunnelStatus: Equatable {
    case disconnected
    case connecting
    case connected
    case disconnecting
    case invalid
    case reasserting
    case unknown

    var title: String {
        switch self {
        case .disconnected: return "未连接"
        case .connecting: return "连接中"
        case .connected: return "已连接"
        case .disconnecting: return "断开中"
        case .invalid: return "配置无效"
        case .reasserting: return "重连中"
        case .unknown: return "未知"
        }
    }

    var isActive: Bool {
        switch self {
        case .connected, .connecting, .reasserting:
            return true
        case .disconnected, .disconnecting, .invalid, .unknown:
            return false
        }
    }
}
