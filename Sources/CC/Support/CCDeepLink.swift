import Foundation

enum CCDeepLink: Equatable {
    case folder
    case settings

    init?(url: URL) {
        guard url.scheme == "cc", url.user == nil, url.password == nil, url.port == nil,
              url.path.isEmpty || url.path == "/", url.query == nil, url.fragment == nil else { return nil }
        switch url.host {
        case "folder": self = .folder
        case "settings": self = .settings
        default: return nil
        }
    }
}
